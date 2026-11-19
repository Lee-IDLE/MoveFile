import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/screens/connecting_screen.dart';
import 'package:folder_download/android/screens/home_screen.dart';
import 'package:folder_download/android/screens/ready_screen.dart';
import 'package:folder_download/android/screens/result_screen.dart';
import 'package:folder_download/common/crash_capture.dart';
import 'package:folder_download/common/error_report.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/screens/error_screen.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/windows/main_screen.dart';
import 'package:folder_download/windows/server_controller.dart';
import 'package:material_ui/material_ui.dart';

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
    hostCandidates: () async => const ['127.0.0.1'],
  );
  controller.settings.firewallBannerDismissed = true;
  return controller;
}

ReportEnv _envAt(DateTime at) => ReportEnv(
      appVersion: '0.1.0+1',
      buildMode: 'release',
      os: 'Android 16',
      deviceModel: 'Xiaomi 2412DPC0AG',
      generatedAt: at,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    hadCrashLastRun = false;
  });

  tearDown(() {
    hadCrashLastRun = false;
  });

  testWidgets('TC-86 copy puts the on-screen report on the clipboard', (tester) async {
    final generated = DateTime.utc(2026, 11, 18, 12);
    const lines = ['{"ts":"2026-11-18T11:00:00.000Z","lvl":"INFO","ev":"hello"}'];
    final expected = buildErrorReport(
      env: _envAt(generated),
      logLines: lines,
    );
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments;
          if (args is Map) copied = args['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': copied};
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await _pump(
      tester,
      ErrorScreen(
        env: _envAt(generated),
        logLines: lines,
        redactContext: const RedactContext(),
        email: '',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('이메일'), findsWidgets);
    expect(find.textContaining('자동으로 전송되지 않습니다'), findsOneWidget);
    expect(find.text('메일 보내기'), findsNothing);
    expect(find.widgetWithText(FilledButton, '메일 보내기'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '메일 보내기'), findsNothing);
    expect(find.textContaining('받는 곳'), findsNothing);

    final button = tester.widget<TextButton>(find.widgetWithText(TextButton, '복사'));
    expect(button.onPressed, isNotNull);
    expect(find.byIcon(Icons.content_copy), findsOneWidget);
    final shown = tester.widget<SelectableText>(find.byType(SelectableText)).data;
    expect(shown, expected);

    await tester.tap(find.widgetWithText(TextButton, '복사'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(copied, shown);
    expect(copied, expected);
    expect(find.text('복사했습니다'), findsOneWidget);
  });

  testWidgets('TC-86 an injected address is text only, never a mail button', (tester) async {
    const injected = 'ops@example.com';
    await _pump(
      tester,
      ErrorScreen(
        env: _envAt(DateTime.utc(2026, 11, 18, 12)),
        logLines: const ['ok'],
        redactContext: const RedactContext(),
        email: injected,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('메일 보내기'), findsNothing);
    expect(find.widgetWithText(TextButton, '메일 보내기'), findsNothing);
    expect(find.widgetWithText(FilledButton, '메일 보내기'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '메일 보내기'), findsNothing);
    expect(find.text('받는 곳: $injected'), findsOneWidget);
    expect(find.byWidgetPredicate(
      (widget) => widget is SelectableText && widget.data == '받는 곳: $injected',
    ), findsOneWidget);
  });

  testWidgets('TC-87 error view replaces log sharing on A1, A3, A6, and W1', (tester) async {
    final dir = await _temp(tester, 'fd_tc87_');
    final android = _client(dir);
    await _pump(tester, HomeScreen(controller: android));
    expect(find.text('로그 공유'), findsNothing);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('오류 보기'), findsOneWidget);
    expect(find.text('로그 공유'), findsNothing);
    expect(find.text('설정'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    android.state = ConnState.failed;
    android.failure = FdErrorCode.NET_UNREACHABLE;
    await _pump(
      tester,
      ConnectingScreen(controller: android, autoStart: false),
    );
    expect(find.text('오류 보기'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
    expect(find.text('QR 다시 스캔'), findsOneWidget);
    expect(find.text('로그 공유'), findsNothing);

    TransferResult result(TransferOutcome outcome) {
      return TransferResult(
        outcome: outcome,
        ok: outcome == TransferOutcome.failed ? 0 : 1,
        skipped: 0,
        failed: outcome == TransferOutcome.completed ? 0 : 1,
        totalBytes: 10,
        duration: const Duration(seconds: 2),
        failures: const [],
        code: outcome == TransferOutcome.completed ? null : FdErrorCode.CONN_LOST,
      );
    }

    await _pump(
      tester,
      ResultScreen(controller: android, result: result(TransferOutcome.partial)),
    );
    expect(find.text('일부 파일 실패'), findsOneWidget);
    expect(find.text('오류 보기'), findsOneWidget);

    await _pump(
      tester,
      ResultScreen(controller: android, result: result(TransferOutcome.failed)),
    );
    expect(find.text('전송이 중단되었습니다'), findsOneWidget);
    expect(find.text('오류 보기'), findsOneWidget);

    await _pump(
      tester,
      ResultScreen(controller: android, result: result(TransferOutcome.completed)),
    );
    expect(find.text('가져오기 완료'), findsOneWidget);
    expect(find.text('오류 보기'), findsNothing);
    expect(find.text('로그 공유'), findsNothing);

    final windows = _server(dir);
    windows.state = ServerState.listening;
    await _pump(tester, WindowsMainScreen(controller: windows));
    expect(find.text('오류 보기'), findsOneWidget);
    expect(find.text('로그 공유'), findsNothing);
  });

  testWidgets('TC-92 the last-run crash banner dismisses from A1 and W1', (tester) async {
    final dir = await _temp(tester, 'fd_tc92_');
    hadCrashLastRun = true;
    final android = _client(dir);
    await _pump(tester, HomeScreen(controller: android));
    expect(find.textContaining('지난번에 앱이 비정상 종료되었습니다'), findsOneWidget);
    expect(find.text('오류 보기'), findsWidgets);
    expect(find.text('닫기'), findsOneWidget);
    await tester.tap(find.text('닫기'));
    await tester.pump();
    expect(find.textContaining('지난번에 앱이 비정상 종료되었습니다'), findsNothing);
    expect(android.crashBannerVisible, isFalse);

    hadCrashLastRun = true;
    final windows = _server(dir);
    windows.state = ServerState.listening;
    await _pump(tester, WindowsMainScreen(controller: windows));
    expect(find.textContaining('지난번에 앱이 비정상 종료되었습니다'), findsOneWidget);
    expect(find.text('오류 보기'), findsWidgets);
    await tester.tap(find.text('닫기'));
    await tester.pump();
    expect(find.textContaining('지난번에 앱이 비정상 종료되었습니다'), findsNothing);
    expect(windows.crashBannerVisible, isFalse);
    expect(find.text('오류 보기'), findsOneWidget);
  });

  testWidgets('TC-99 W1 follows the server within one pump', (tester) async {
    final dir = await _temp(tester, 'fd_tc99_');
    final server = _server(dir);
    addTearDown(server.dispose);
    await tester.runAsync(() async {
      server.settings.firewallBannerDismissed = true;
      await server.settings.save();
      await server.start();
    });
    expect(server.state, ServerState.listening, reason: '${server.bindError}');

    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.textContaining('연결됨:'), findsNothing);

    final phone = Identity.generate();
    late WebSocket socket;
    late SecureSession session;
    await tester.runAsync(() async {
      socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
      session = await SecureSession.connect(
        transport: WsTransport(socket),
        identity: phone,
        serverStaticPub: server.publicKey,
      );
      await session.send(AuthMsg(
        mode: 'pair',
        token: Uint8List.fromList(server.token!),
        deviceName: 'Pixel 8',
      ));
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      while (server.state != ServerState.connected) {
        if (DateTime.now().isAfter(deadline)) {
          fail('server did not reach connected');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pump();
    expect(find.text('연결됨: Pixel 8'), findsOneWidget);

    await tester.runAsync(() async {
      await session.send(const Bye());
      await session.close();
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      while (server.state != ServerState.listening) {
        if (DateTime.now().isAfter(deadline)) {
          fail('server did not return to listening after bye');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pump();
    expect(find.text('대기 중'), findsOneWidget);
    expect(find.textContaining('연결됨:'), findsNothing);
    await tester.runAsync(() => socket.close().catchError((Object _) {}));
  });

  testWidgets('TC-100 remembered storage shows free bytes, or 알 수 없음', (tester) async {
    final dir = await _temp(tester, 'fd_tc100_');
    const channel = MethodChannel('fd/saf');
    var free = 1 << 30;
    var freeCalls = 0;
    Object? failure;
    // Not async: testWidgets runs in FakeAsync, and an async handler never resumes.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) {
      switch (call.method) {
        case 'hasPermission':
          return Future<bool>.value(true);
        case 'freeBytes':
          freeCalls++;
          if (failure != null) throw failure;
          return Future<int>.value(free);
        default:
          return null;
      }
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    final controller = _client(dir);
    controller.settings.lastTreeUri = 'content://tree/pictures';
    controller.settings.lastTreeLabel = '내장 저장공간/Pictures';
    await tester.runAsync(() => controller.settings.save());
    await tester.runAsync(() => controller.init());
    controller.state = ConnState.connected;
    controller.hostName = 'DESKTOP-PC';
    expect(controller.storageOk, isTrue);
    expect(controller.treeUri, 'content://tree/pictures');

    await _pump(tester, ReadyScreen(controller: controller));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.textContaining('여유 공간 1.0 GB'), findsOneWidget);
    expect(find.textContaining('여유 공간 -'), findsNothing);
    expect(find.textContaining('알 수 없음'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    final callsBeforeEntry = freeCalls;
    final entry = _client(dir);
    entry.treeUri = 'content://tree/pictures';
    entry.treeLabel = '내장 저장공간/Pictures';
    entry.storageOk = true;
    entry.freeBytes = null;
    entry.state = ConnState.connected;
    entry.hostName = 'DESKTOP-PC';
    await _pump(tester, ReadyScreen(controller: entry));
    await tester.pump();
    expect(freeCalls, greaterThan(callsBeforeEntry));
    // The screen's own call starts in FakeAsync and does not resume. Finish the
    // same refresh on the real clock so the late value can repaint (§16.5).
    await tester.runAsync(() => entry.refreshFreeSpace());
    await tester.pump();
    expect(find.textContaining('여유 공간 1.0 GB'), findsOneWidget);
    expect(entry.freeBytes, 1 << 30);

    failure = PlatformException(code: 'DEST_NO_PERMISSION');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    final unknown = _client(dir);
    unknown.treeUri = 'content://tree/pictures';
    unknown.treeLabel = '내장 저장공간/Pictures';
    unknown.storageOk = true;
    unknown.freeBytes = 1 << 30;
    unknown.state = ConnState.connected;
    unknown.hostName = 'DESKTOP-PC';
    await _pump(tester, ReadyScreen(controller: unknown));
    await tester.pump();
    await tester.runAsync(() => unknown.refreshFreeSpace());
    await tester.pump();
    expect(find.textContaining('여유 공간 알 수 없음'), findsOneWidget);
    expect(find.textContaining('여유 공간 -'), findsNothing);
    expect(find.textContaining('여유 공간 1.0 GB'), findsNothing);
  });
}
