import 'dart:async';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/screens/connecting_screen.dart';
import 'package:folder_download/android/screens/ready_screen.dart';
import 'package:folder_download/android/screens/result_screen.dart';
import 'package:folder_download/android/screens/settings_screen.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/ui/error_text.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/ui/widgets/transfer_progress_view.dart';
import 'package:folder_download/windows/main_screen.dart';
import 'package:folder_download/windows/server_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

Future<Directory> _temp(WidgetTester tester, String prefix) async {
  final created = await tester.runAsync(
    () => Directory.systemTemp.createTemp(prefix),
  );
  final dir = created!;
  addTearDown(() async {
    await tester.runAsync(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
  });
  return dir;
}

Future<void> _pump(WidgetTester tester, Widget home) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: home,
    ),
  );
}

ClientController _client(Directory dir) {
  return ClientController(
    identity: Identity.generate(),
    settings: AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
    trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
  );
}

ServerController _server(Directory dir) {
  final controller = ServerController(
    identity: Identity.generate(),
    settings: WindowsSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
    trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
  );
  controller.settings.firewallBannerDismissed = true;
  controller.deviceId = 'a' * 32;
  controller.publicKey = Uint8List(32);
  controller.port = 47823;
  controller.hosts = const ['192.168.0.12'];
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TC-03 listening shows QR, countdown and host; NET_NO_LAN hides QR', (tester) async {
    final dir = await _temp(tester, 'fd_tc03_');
    final controller = _server(dir);
    controller.state = ServerState.listening;
    controller.tokenExpiry = DateTime.now().add(const Duration(minutes: 4, seconds: 30));
    controller.pairUri = PairUri(
      deviceId: controller.deviceId,
      name: 'PC',
      publicKey: controller.publicKey,
      token: Uint8List(16),
      port: 47823,
      hosts: controller.hosts,
    );

    await _pump(tester, WindowsMainScreen(controller: controller));
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.textContaining('후 새로고침'), findsOneWidget);
    expect(find.text('192.168.0.12:47823'), findsOneWidget);

    controller.netNoLan = true;
    controller.pairUri = null;
    controller.notifyListeners();
    await tester.pump();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text(errorText(FdErrorCode.NET_NO_LAN)), findsOneWidget);
  });

  testWidgets('TC-19 connected labels on W1 and A4', (tester) async {
    final dir = await _temp(tester, 'fd_tc19_');
    final windows = _server(dir);
    windows.state = ServerState.connected;
    windows.connectedName = 'Pixel 8';
    await _pump(tester, WindowsMainScreen(controller: windows));
    expect(find.text('연결됨: Pixel 8'), findsOneWidget);

    final android = _client(dir);
    android.state = ConnState.connected;
    android.hostName = 'DESKTOP-PC';
    await _pump(tester, ReadyScreen(controller: android));
    expect(find.text('연결됨'), findsOneWidget);
    expect(find.text('DESKTOP-PC'), findsOneWidget);
  });

  testWidgets('TC-30 pickTree fills A4 and a denied permission clears the saved tree', (tester) async {
    final dir = await _temp(tester, 'fd_tc30_');
    const channel = MethodChannel('fd/saf');
    var permission = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'pickTree':
          return <String, String>{
            'uri': 'content://tree/pictures',
            'label': '내장 저장공간/Pictures',
          };
        case 'freeBytes':
          return 1536;
        case 'hasPermission':
          return permission;
        default:
          return null;
      }
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final controller = _client(dir);
    await _pump(tester, ReadyScreen(controller: controller));
    await tester.runAsync(() async {
      await tester.tap(find.text('저장 위치 선택'));
      // pickStorage awaits settings.save() (real file I/O) before it reads the
      // free space, so a fixed delay is too short on a slow runner.
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      while (controller.freeBytes == null && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('내장 저장공간/Pictures'), findsWidgets);
    expect(find.textContaining('저장 경로:'), findsOneWidget);
    expect(find.textContaining('여유 공간 1.5 KB'), findsOneWidget);

    permission = false;
    const deviceInfo = MethodChannel('dev.fluttercommunity.plus/device_info');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceInfo, (call) async {
      throw PlatformException(code: 'missing');
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(deviceInfo, null);
    });
    controller.settings.lastTreeUri = 'content://tree/old';
    controller.settings.lastTreeLabel = 'old';
    await tester.runAsync(() => controller.settings.save());
    final again = _client(dir);
    await tester.runAsync(() => again.init());
    expect(again.treeUri, isNull);
    expect(again.settings.lastTreeUri, isNull);
  });

  testWidgets('TC-56 W1 and the progress view show percent, counts, bytes and speed', (tester) async {
    final dir = await _temp(tester, 'fd_tc56_');
    const progress = TransferProgress(
      totalFiles: 4,
      totalBytes: 2048,
      doneFiles: 1,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 1024,
      currentPath: 'a.txt',
      currentReceived: 1024,
      bps: 1024,
    );
    final windows = _server(dir);
    windows.state = ServerState.transferring;
    windows.progress = progress;
    await _pump(tester, WindowsMainScreen(controller: windows));
    expect(find.textContaining('50%'), findsOneWidget);
    expect(find.textContaining('1/4 파일'), findsOneWidget);
    expect(find.textContaining('1.0 KB/2.0 KB'), findsOneWidget);
    // Design §5 / G1: 1024 B/s → `1.0 KB/s`, not a fixed MB/s scale.
    expect(find.textContaining('1.0 KB/s'), findsOneWidget);
    expect(find.textContaining('0.0 MB/s'), findsNothing);

    await _pump(tester, const Scaffold(body: TransferProgressView(progress: progress)));
    expect(find.textContaining('50%'), findsOneWidget);
    expect(find.textContaining('1/4 파일'), findsOneWidget);
    expect(find.textContaining('1.0 KB/2.0 KB'), findsOneWidget);
    expect(find.textContaining('1.0 KB/s'), findsOneWidget);
    expect(find.textContaining('0.0 MB/s'), findsNothing);

    const fast = TransferProgress(
      totalFiles: 1,
      totalBytes: 3 * 1024 * 1024,
      doneFiles: 0,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 1572864,
      currentPath: 'clip.mp4',
      currentReceived: 1572864,
      bps: 1572864,
    );
    await _pump(tester, const Scaffold(body: TransferProgressView(progress: fast)));
    expect(find.textContaining('1.5 MB/s'), findsOneWidget);

    // Design §5 examples, exact strings (1024 base, one decimal, same scale as sizes).
    expect(formatSpeed(512), '512 B/s');
    expect(formatSpeed(1024), '1.0 KB/s');
    expect(formatSpeed(5500000), '5.2 MB/s');
    expect(formatSpeed(1024 * 1024 * 1024), '1.0 GB/s');
    expect(formatSpeed(1572864), '1.5 MB/s');

    final android = _client(dir);
    await _pump(
      tester,
      ResultScreen(
        controller: android,
        result: const TransferResult(
          outcome: TransferOutcome.failed,
          ok: 0,
          skipped: 0,
          failed: 1,
          totalBytes: 10,
          duration: Duration(seconds: 3),
          failures: [],
          code: FdErrorCode.CONN_LOST,
        ),
      ),
    );
    expect(find.textContaining('연결이 끊어졌습니다'), findsOneWidget);

    // Design §5: automatic B/s, KB/s, MB/s, GB/s. Measured examples, not `0.0 MB/s`.
    const bytesPerSec = TransferProgress(
      totalFiles: 1,
      totalBytes: 2048,
      doneFiles: 0,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 512,
      currentPath: 'note.txt',
      currentReceived: 512,
      bps: 512,
    );
    windows.progress = bytesPerSec;
    await _pump(tester, WindowsMainScreen(controller: windows));
    expect(find.textContaining('512 B/s'), findsOneWidget);
    expect(find.textContaining('KB/s'), findsNothing);
    expect(find.textContaining('MB/s'), findsNothing);
    expect(find.textContaining('GB/s'), findsNothing);
    await _pump(tester, const Scaffold(body: TransferProgressView(progress: bytesPerSec)));
    expect(find.textContaining('512 B/s'), findsOneWidget);
    expect(find.textContaining('KB/s'), findsNothing);
    expect(find.textContaining('MB/s'), findsNothing);
    expect(find.textContaining('GB/s'), findsNothing);

    const designMb = TransferProgress(
      totalFiles: 1,
      totalBytes: 11000000,
      doneFiles: 0,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 5500000,
      currentPath: 'clip.mp4',
      currentReceived: 5500000,
      bps: 5500000,
    );
    windows.progress = designMb;
    await _pump(tester, WindowsMainScreen(controller: windows));
    expect(find.textContaining('5.2 MB/s'), findsOneWidget);
    expect(find.textContaining('5.2 KB/s'), findsNothing);
    await _pump(tester, const Scaffold(body: TransferProgressView(progress: designMb)));
    expect(find.textContaining('5.2 MB/s'), findsOneWidget);
    expect(find.textContaining('5.2 KB/s'), findsNothing);

    const designGb = TransferProgress(
      totalFiles: 1,
      totalBytes: 2 * 1024 * 1024 * 1024,
      doneFiles: 0,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 1024 * 1024 * 1024,
      currentPath: 'disk.img',
      currentReceived: 1024 * 1024 * 1024,
      bps: 1024 * 1024 * 1024,
    );
    windows.progress = designGb;
    await _pump(tester, WindowsMainScreen(controller: windows));
    expect(find.textContaining('1.0 GB/s'), findsOneWidget);
    await _pump(tester, const Scaffold(body: TransferProgressView(progress: designGb)));
    expect(find.textContaining('1.0 GB/s'), findsOneWidget);
  });

  testWidgets('TC-56 the first second shows 계산 중… and not an absurd ETA', (tester) async {
    const start = TransferProgress(
      totalFiles: 6,
      totalBytes: 20 * 1024 * 1024,
      doneFiles: 0,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 37,
      currentPath: 'a/b/c/note.txt',
      currentReceived: 37,
      bps: 0,
    );
    await _pump(tester, const Scaffold(body: TransferProgressView(progress: start)));
    expect(find.textContaining('계산 중…'), findsOneWidget);
    expect(find.textContaining('분 남음'), findsNothing);
    expect(find.textContaining('초 남음'), findsNothing);
    // Before a measurement there is no speed unit, including `B/s`.
    expect(find.textContaining('B/s'), findsNothing);
  });

  testWidgets('TC-56 A6 stays until 완료 or 다시 시도; back does not dismiss it', (tester) async {
    final dir = await _temp(tester, 'fd_tc56_a6_');
    final controller = _client(dir);
    controller.state = ConnState.connected;
    controller.hostName = 'DESKTOP-PC';
    const result = TransferResult(
      outcome: TransferOutcome.completed,
      ok: 6,
      skipped: 0,
      failed: 0,
      totalBytes: 21400000,
      duration: Duration(seconds: 5),
      failures: [],
    );

    await _pump(tester, ReadyScreen(controller: controller));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ResultScreen(controller: controller, result: result),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('가져오기 완료'), findsOneWidget);
    expect(find.text('결과'), findsOneWidget);
    expect(find.text('완료'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('가져오기 완료'), findsOneWidget);

    // Session drop after a successful transfer used to replace the top route
    // from A4 and wipe A6 (§4.1: A6 leaves only via the two buttons).
    controller.state = ConnState.failed;
    controller.failure = FdErrorCode.CONN_LOST;
    controller.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('가져오기 완료'), findsOneWidget);
    expect(find.text('결과'), findsOneWidget);
    expect(find.text('연결'), findsNothing);
    expect(find.text('PC와 연결을 끊을까요?'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('가져오기 완료'), findsOneWidget);
    expect(find.text('결과'), findsOneWidget);
    expect(find.text('PC와 연결을 끊을까요?'), findsNothing);

    await tester.tap(find.text('완료'));
    await tester.pumpAndSettle();
    expect(find.text('가져오기 완료'), findsNothing);
    expect(find.text('결과'), findsNothing);
  });

  testWidgets('TC-63 A3 shows each error text and the two actions', (tester) async {
    final dir = await _temp(tester, 'fd_tc63_');
    final controller = _client(dir);
    controller.state = ConnState.failed;
    await _pump(
      tester,
      ConnectingScreen(controller: controller, autoStart: false),
    );
    for (final code in FdErrorCode.values) {
      controller.failure = code;
      controller.notifyListeners();
      await tester.pump();
      expect(find.text(errorText(code)), findsOneWidget, reason: code.name);
      expect(find.text('다시 시도'), findsOneWidget, reason: code.name);
      expect(find.text('QR 다시 스캔'), findsOneWidget, reason: code.name);
    }
  });

  testWidgets('TC-72 overwrite needs confirmation; cancel keeps copy', (tester) async {
    final dir = await _temp(tester, 'fd_tc72_');
    final controller = _client(dir);
    expect(controller.conflictPolicy, ConflictPolicy.copy);
    await _pump(tester, SettingsScreen(controller: controller));
    expect(find.text('같은 이름 사본 저장'), findsOneWidget);
    expect(
      tester.widget<RadioGroup<ConflictPolicy>>(find.byType(RadioGroup<ConflictPolicy>)).groupValue,
      ConflictPolicy.copy,
    );

    await tester.tap(find.text('같은 이름 덮어쓰기'));
    await tester.pumpAndSettle();
    expect(find.text('덮어쓰기 사용'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(controller.conflictPolicy, ConflictPolicy.copy);

    await tester.tap(find.text('같은 이름 덮어쓰기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('사용'));
    await tester.pumpAndSettle();
    expect(controller.conflictPolicy, ConflictPolicy.overwrite);
    // settings.save() is real file I/O: let each await step finish outside the
    // fake clock, then pump the queued microtask.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.runAsync(() => controller.settings.load());
    expect(controller.settings.conflictPolicy, ConflictPolicy.overwrite);
  });
}
