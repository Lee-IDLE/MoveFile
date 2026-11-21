import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/connector.dart';
import 'package:folder_download/android/screens/connecting_screen.dart';
import 'package:folder_download/android/screens/home_screen.dart';
import 'package:folder_download/android/screens/ready_screen.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/ui/error_text.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/windows/main_screen.dart';
import 'package:folder_download/windows/server_controller.dart';
import 'package:material_ui/material_ui.dart';

const _saf = MethodChannel('fd/saf');
const _wifi = MethodChannel('dev.fluttercommunity.plus/network_info');
const _deviceInfo = MethodChannel('dev.fluttercommunity.plus/device_info');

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

Future<void> _lifecycle(WidgetTester tester, String state) {
  return tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/lifecycle',
    const StringCodec().encodeMessage('AppLifecycleState.$state'),
    (_) {},
  );
}

Future<void> _wait(bool Function() ready, String why) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) fail(why);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// A real phone sends nothing but its auth until the PC answers AuthOk and the
/// first ShareInfo; sending earlier races the server's post-auth emitShareInfo,
/// whose _syncState can undo a transferring state set by an early TransferBegin.
Future<void> _authenticated(SecureSession session, AuthMsg auth) async {
  final inbox = <Message>[];
  session.messages.listen(inbox.add);
  await session.send(auth);
  await _wait(() => inbox.any((m) => m is ShareInfoMsg), 'PC did not finish auth (AuthOk + ShareInfo)');
}

Future<ServerController> _listening(Directory dir) async {
  ServerController? last;
  for (var attempt = 0; attempt < 8; attempt++) {
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win-settings.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted-devices.json'))),
      hostCandidates: () async => const ['127.0.0.1'],
    );
    server.settings.firewallBannerDismissed = true;
    await server.settings.save();
    try {
      await server.start();
    } catch (_) {
      server.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      continue;
    }
    if (server.state == ServerState.listening) return server;
    last = server;
    server.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  fail('could not bind a server port (${last?.bindError})');
}

ClientController _client(
  Directory dir, {
  HostConnector? connector,
  String? hostsName,
}) {
  return ClientController(
    identity: Identity.generate(),
    settings: AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
    trusted: TrustedHostStore(
      JsonStore(File('${dir.path}/${hostsName ?? 'trusted_hosts.json'}')),
    ),
    connector: connector ?? connectToHost,
  );
}

String _formatCountdown(Duration remaining) {
  return '${remaining.inMinutes}:${(remaining.inSeconds % 60).toString().padLeft(2, '0')} 후 새로고침';
}

String _countdown(WidgetTester tester) {
  final finder = find.textContaining('후 새로고침');
  expect(finder, findsOneWidget);
  return tester.widget<Text>(finder).data!;
}

Future<void> _logTo(Directory dir) => FdLog.init(
      Directory('${dir.path}/logs'),
      minLevel: FdLevel.debug,
    );

String _logText(Directory dir) {
  final file = File('${dir.path}/logs/fd.log');
  if (!file.existsSync()) return '';
  return file.readAsStringSync();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_deviceInfo, (call) async {
      throw PlatformException(code: 'missing');
    });
  });

  tearDown(() async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_saf, null);
    messenger.setMockMethodCallHandler(_wifi, null);
    messenger.setMockMethodCallHandler(_deviceInfo, null);
    final binding = TestWidgetsFlutterBinding.instance;
    if (binding.lifecycleState != AppLifecycleState.resumed &&
        binding.lifecycleState != null) {
      await binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec().encodeMessage('AppLifecycleState.resumed'),
        (_) {},
      );
    }
  });

  testWidgets('TC-102 hidden then resumed repaints folder, state, progress, countdown', (tester) async {
    final dir = await _temp(tester, 'fd_tc102_');
    await tester.runAsync(() => _logTo(dir));
    final server = await tester.runAsync(() => _listening(dir));
    expect(server, isNotNull);
    final live = server!;
    addTearDown(live.dispose);

    await _pump(tester, WindowsMainScreen(controller: live));
    expect(find.text('대기 중'), findsOneWidget);
    final before = _countdown(tester);

    await _lifecycle(tester, 'hidden');
    expect(tester.binding.lifecycleState, AppLifecycleState.hidden);
    expect(tester.binding.framesEnabled, isFalse, reason: 'hidden must disable frames');
    expect(_logText(dir), contains('"state":"hidden"'));
    expect(_logText(dir), contains('ui_lifecycle'));

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2200)));
    await tester.pump();
    final afterTick = _countdown(tester);
    expect(afterTick, isNot(before), reason: 'countdown tick while hidden');
    expect(afterTick, contains('후 새로고침'));

    final folder = Directory('${dir.path}/photos');
    await tester.runAsync(() async {
      await folder.create();
      await live.selectFolder(folder.path);
    });
    await tester.pump();
    expect(find.text(folder.path), findsOneWidget);
    expect(tester.binding.framesEnabled, isFalse);

    final phone = Identity.generate();
    late WebSocket socket;
    late SecureSession session;
    await tester.runAsync(() async {
      socket = await WebSocket.connect('ws://127.0.0.1:${live.port}/fd');
      session = await SecureSession.connect(
        transport: WsTransport(socket),
        identity: phone,
        serverStaticPub: live.publicKey,
      );
      await _authenticated(
        session,
        AuthMsg(
          mode: 'pair',
          token: Uint8List.fromList(live.token!),
          deviceName: 'Pixel 8',
        ),
      );
      await _wait(() => live.state == ServerState.connected, 'server did not connect while hidden');
    });
    await tester.pump();
    expect(find.text('연결됨: Pixel 8'), findsOneWidget);
    expect(find.text(folder.path), findsOneWidget);

    await tester.runAsync(() async {
      await session.send(const TransferBegin(shareId: 'none', files: 2, bytes: 100));
      await session.send(const ProgressMsg(
        doneFiles: 1,
        doneBytes: 58,
        skippedFiles: 0,
        failedFiles: 0,
        totalFiles: 2,
        totalBytes: 100,
        current: 'IMG_0412.jpg',
        bps: 1024,
      ));
      await _wait(
        () => live.state == ServerState.transferring && live.progress != null,
        'progress was not applied while hidden',
      );
    });
    await tester.pump();
    expect(find.text('전송 중'), findsOneWidget);
    expect(find.textContaining('58%'), findsWidgets);
    expect(find.textContaining('IMG_0412.jpg'), findsOneWidget);
    expect(find.text(folder.path), findsOneWidget);

    await _lifecycle(tester, 'resumed');
    expect(tester.binding.lifecycleState, AppLifecycleState.resumed);
    expect(_logText(dir), contains('"state":"resumed"'));
    final lines = _logText(dir).split('\n').where((line) => line.contains('ui_lifecycle'));
    expect(lines.any((line) => line.contains('"lvl":"INFO"') && line.contains('hidden')), isTrue);
    expect(lines.any((line) => line.contains('"lvl":"INFO"') && line.contains('resumed')), isTrue);

    live.tokenExpiry = DateTime.now().add(const Duration(minutes: 1, seconds: 5));
    live.notifyListeners();
    await tester.pump();
    final shown = _countdown(tester);
    final remaining = live.tokenRemaining;
    expect(
      shown == _formatCountdown(remaining) ||
          shown == _formatCountdown(remaining - const Duration(seconds: 1)) ||
          shown == _formatCountdown(remaining + const Duration(seconds: 1)),
      isTrue,
      reason: 'countdown $shown did not follow ${live.tokenRemaining}',
    );
    expect(shown, isNot(afterTick));
    expect(find.text('전송 중'), findsOneWidget);
    await tester.runAsync(() => socket.close().catchError((Object _) {}));
  });

  testWidgets('TC-103 A1 lists the stored PC with no network info and with WiFi off', (tester) async {
    final dir = await _temp(tester, 'fd_tc103_');
    await tester.runAsync(() => _logTo(dir));
    final file = File('${dir.path}/trusted_hosts.json');
    const host = {
      'deviceId': 'abc123',
      'name': 'DESKTOP-VERIFY4',
      'publicKey': 'cHVibGljLWtleS0zMmJ5dGVzLWZha2U',
      'hosts': ['192.168.0.10'],
      'port': 47823,
      'pairedAt': '2026-11-18T00:00:00.000Z',
      'lastSeenAt': '2026-11-18T00:00:00.000Z',
    };
    await tester.runAsync(() => file.writeAsString(jsonEncode({
          'version': 1,
          'hosts': [host],
        })));

    Future<void> show(String label, Future<dynamic> Function(MethodCall call) wifi) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_wifi, wifi);
      final controller = _client(dir);
      addTearDown(controller.disconnect);
      await tester.runAsync(
        () => controller.init().timeout(const Duration(seconds: 2)),
      );
      expect(controller.trusted.hosts.map((item) => item.name), ['DESKTOP-VERIFY4'], reason: label);
      await _pump(tester, HomeScreen(controller: controller));
      expect(find.text('DESKTOP-VERIFY4'), findsOneWidget, reason: label);
      expect(find.text('PC와 연결하세요'), findsNothing, reason: label);
      await tester.pumpWidget(const SizedBox.shrink());
    }

    await show('no network info', (call) async => null);
    await show('wifi off', (call) async {
      throw PlatformException(code: 'wifi_off');
    });
  });

  testWidgets('TC-103 a corrupt trusted file warns and A1 stays empty', (tester) async {
    final dir = await _temp(tester, 'fd_tc103b_');
    await tester.runAsync(() => _logTo(dir));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_wifi, (call) async {
      throw PlatformException(code: 'wifi_off');
    });
    final file = File('${dir.path}/trusted_hosts.json');
    await tester.runAsync(() => file.writeAsString('{'));
    final broken = _client(dir);
    addTearDown(broken.disconnect);
    await tester.runAsync(() => broken.init().timeout(const Duration(seconds: 2)));
    expect(broken.trusted.hosts, isEmpty);
    final failed = _logText(dir)
        .split('\n')
        .where((line) => line.contains('trusted_load_failed'))
        .toList();
    expect(failed, isNotEmpty);
    expect(failed.single, contains('"lvl":"WARN"'));
    await _pump(tester, HomeScreen(controller: broken));
    expect(find.text('PC와 연결하세요'), findsOneWidget);
    expect(find.text('DESKTOP-VERIFY4'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    final mixed = File('${dir.path}/mixed.json');
    await tester.runAsync(() => mixed.writeAsString(jsonEncode({
          'version': 1,
          'hosts': [
            {'name': 1},
            {
              'deviceId': 'keep1',
              'name': 'DESKTOP-KEEP',
              'publicKey': 'a2V5',
              'hosts': ['10.0.0.2'],
              'port': 47823,
              'pairedAt': '2026-11-18T00:00:00.000Z',
              'lastSeenAt': '2026-11-18T00:00:00.000Z',
            },
          ],
        })));
    final partial = _client(dir, hostsName: 'mixed.json');
    addTearDown(partial.disconnect);
    await tester.runAsync(() => partial.init().timeout(const Duration(seconds: 2)));
    expect(partial.trusted.hosts.map((item) => item.name), ['DESKTOP-KEEP']);
    final skipped = _logText(dir)
        .split('\n')
        .where((line) => line.contains('trusted_entry_skipped'))
        .toList();
    expect(skipped, isNotEmpty);
    expect(skipped.single, contains('"lvl":"WARN"'));
    await _pump(tester, HomeScreen(controller: partial));
    expect(find.text('DESKTOP-KEEP'), findsOneWidget);
    expect(find.text('PC와 연결하세요'), findsNothing);
  });

  testWidgets('TC-105 a drop during transfer shows 대기 중 and 전송 실패', (tester) async {
    final dir = await _temp(tester, 'fd_tc105_');
    final server = await tester.runAsync(() => _listening(dir));
    expect(server, isNotNull);
    final live = server!;
    addTearDown(live.dispose);
    await _pump(tester, WindowsMainScreen(controller: live));

    final phone = Identity.generate();
    late WebSocket socket;
    late SecureSession session;
    await tester.runAsync(() async {
      socket = await WebSocket.connect('ws://127.0.0.1:${live.port}/fd');
      session = await SecureSession.connect(
        transport: WsTransport(socket),
        identity: phone,
        serverStaticPub: live.publicKey,
      );
      await _authenticated(
        session,
        AuthMsg(
          mode: 'pair',
          token: Uint8List.fromList(live.token!),
          deviceName: 'Pixel 8',
        ),
      );
      await _wait(() => live.state == ServerState.connected, 'pair did not connect');
      await session.send(const TransferBegin(shareId: 'none', files: 2, bytes: 100));
      await _wait(() => live.state == ServerState.transferring, 'transfer did not start');
    });
    await tester.pump();
    expect(find.text('전송 중'), findsOneWidget);

    await tester.runAsync(() async {
      await socket.close();
      await _wait(
        () => live.state == ServerState.listening && live.lastResult != null,
        'drop did not finish on the server',
      );
    });
    await tester.pump();
    expect(live.lastResult!.outcome, TransferOutcome.failed);
    expect(live.lastResult!.code, FdErrorCode.CONN_LOST);
    expect(find.text('대기 중'), findsOneWidget);
    expect(find.text('연결 끊김'), findsNothing);
    expect(find.text('전송 중'), findsNothing);
    expect(find.textContaining('연결됨:'), findsNothing);
    expect(find.text('전송 실패'), findsOneWidget);
    expect(find.text(errorText(FdErrorCode.CONN_LOST)), findsWidgets);
    expect(find.text("휴대폰에서 '가져오기'를 누르면 전송이 시작됩니다"), findsNothing);
  });

  testWidgets('TC-104 a drop during SAF pick stays on A4 and resumes', (tester) async {
    await _safDrop(tester, resume: true);
  });

  testWidgets('TC-104 a failed resume after SAF pick lands on A3', (tester) async {
    await _safDrop(tester, resume: false);
  });
}

Future<void> _safDrop(WidgetTester tester, {required bool resume}) async {
  final dir = await _temp(tester, 'fd_tc104_');
  await tester.runAsync(() => _logTo(dir));
  WebSocket? liveSocket;
  var connects = 0;
  Future<ConnectionResult> connector({
    required Identity identity,
    required List<String> hosts,
    required int port,
    required Uint8List serverPublicKey,
  }) async {
    connects++;
    if (!resume && connects > 1) {
      throw const SocketException('picker resume failed');
    }
    final socket = await WebSocket.connect('ws://127.0.0.1:$port/fd');
    liveSocket = socket;
    final session = await SecureSession.connect(
      transport: WsTransport(socket),
      identity: identity,
      serverStaticPub: serverPublicKey,
    );
    return ConnectionResult(session: session, host: '127.0.0.1');
  }

  final server = await tester.runAsync(() => _listening(dir));
  expect(server, isNotNull);
  final live = server!;
  addTearDown(live.dispose);
  final client = _client(dir, connector: connector);
  addTearDown(client.disconnect);
  final pair = live.pairUri;
  expect(pair, isNotNull, reason: 'loopback host should publish a QR');
  await tester.runAsync(() => client.connectPair(pair!));
  expect(client.state, ConnState.connected, reason: '${client.failure}');
  expect(client.hostDeviceId, isNotNull);
  expect(client.trusted.find(client.hostDeviceId!), isNotNull);

  final opened = Completer<void>();
  final release = Completer<Map<String, String>?>();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_saf, (call) {
    switch (call.method) {
      case 'pickTree':
        if (!opened.isCompleted) opened.complete();
        return release.future;
      case 'freeBytes':
        return Future<int>.value(2048);
      case 'hasPermission':
        return Future<bool>.value(true);
      default:
        return null;
    }
  });

  await _pump(tester, ReadyScreen(controller: client));
  expect(find.text('연결됨'), findsOneWidget);
  Future<void>? pending;
  await tester.runAsync(() async {
    pending = client.pickStorage();
    await opened.future.timeout(const Duration(seconds: 3));
    await liveSocket!.close();
    await _wait(
      () => client.state == ConnState.connecting || client.state == ConnState.failed,
      'session close during pick did not change state (${client.state})',
    );
  });
  await tester.pump();
  expect(client.state, ConnState.connecting, reason: '${client.failure}');
  expect(find.byType(ReadyScreen), findsOneWidget);
  expect(find.byType(ConnectingScreen), findsNothing);
  expect(find.text('다시 시도'), findsNothing);
  expect(find.text('가져오기'), findsOneWidget);

  await tester.runAsync(() async {
    release.complete({
      'uri': 'content://tree/pictures',
      'label': '내장 저장공간/Pictures',
    });
    await pending!.timeout(const Duration(seconds: 12));
  });
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));

  final log = _logText(dir);
  expect(log, contains('picker_resume'));
  expect(log, contains('"mode":"resume"'));
  expect(
    log.split('\n').where((line) => line.contains('picker_resume') && line.contains('"mode":"pair"')),
    isEmpty,
  );
  expect(client.lastPair, isNull);
  expect(client.lastHost, isNotNull);

  if (resume) {
    expect(client.state, ConnState.connected, reason: '${client.failure}');
    expect(find.byType(ReadyScreen), findsOneWidget);
    expect(find.byType(ConnectingScreen), findsNothing);
    expect(find.text('연결됨'), findsOneWidget);
    expect(find.text('다시 시도'), findsNothing);
    expect(find.text('내장 저장공간/Pictures'), findsWidgets);
    expect(connects, greaterThan(1));
  } else {
    expect(client.state, ConnState.failed);
    expect(client.failure, isNotNull);
    expect(find.byType(ConnectingScreen), findsOneWidget);
    final failureRoute = ModalRoute.of(tester.element(find.byType(ConnectingScreen)));
    expect(failureRoute?.isCurrent, isTrue);
    final ready = find.byType(ReadyScreen);
    if (ready.evaluate().isNotEmpty) {
      expect(ModalRoute.of(tester.element(ready))?.isCurrent, isFalse);
    }
    expect(find.text('연결됨').hitTestable(), findsNothing);
    expect(find.text(errorText(client.failure!)), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
    expect(find.textContaining('PC에 연결하는 중'), findsNothing);
  }
}
