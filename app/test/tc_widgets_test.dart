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
      await Future<void>.delayed(const Duration(milliseconds: 50));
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
    expect(find.textContaining('1.0 KB/s'), findsOneWidget);

    await _pump(tester, const Scaffold(body: TransferProgressView(progress: progress)));
    expect(find.textContaining('50%'), findsOneWidget);
    expect(find.textContaining('1/4 파일'), findsOneWidget);
    expect(find.textContaining('1.0 KB/s'), findsOneWidget);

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
