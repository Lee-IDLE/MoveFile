// Self-check for the 2차 3회차 fixes (㉖ W2 close, ㉚ revoke room close). New file.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/screens/result_screen.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/windows/main_screen.dart';
import 'package:folder_download/windows/pair_approval_dialog.dart';
import 'package:folder_download/windows/relay_hub.dart';
import 'package:folder_download/windows/server_controller.dart';
import 'package:material_ui/material_ui.dart';

class _FakeRelay {
  _FakeRelay(this.server) {
    server.listen(_handle);
  }

  final HttpServer server;
  final Map<String, Map<String, WebSocket>> rooms = {};

  static Future<_FakeRelay> start() async =>
      _FakeRelay(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  String get url => 'ws://127.0.0.1:${server.port}';

  Future<void> _handle(HttpRequest request) async {
    final role = request.uri.queryParameters['role'] ?? 'host';
    final peerRole = role == 'host' ? 'guest' : 'host';
    final room = request.uri.pathSegments.last;
    final sockets = rooms.putIfAbsent(room, () => {});
    final socket = await WebSocketTransformer.upgrade(request);
    sockets[role] = socket;
    final peer = sockets[peerRole];
    final live = peer != null && peer.readyState == WebSocket.open;
    socket.add(jsonEncode({'relay': 'ready', 'peer': live}));
    if (live) peer.add(jsonEncode({'relay': 'peer_joined'}));
    socket.listen(
      (event) {
        final other = sockets[peerRole];
        if (other != null && other.readyState == WebSocket.open) {
          other.add(event);
        }
      },
      onDone: () {
        final other = sockets[peerRole];
        if (other != null && other.readyState == WebSocket.open) {
          final code = socket.closeCode;
          if (code == 1000 || (code != null && code >= 4000 && code <= 4005)) {
            other.close(code, socket.closeReason);
          } else {
            other.close(4104, 'peer gone');
          }
        }
      },
    );
  }

  Future<void> close() => server.close(force: true);
}

Future<void> _wait(bool Function() ready, String reason) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) fail('timeout: $reason');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _deleteTemp(Directory dir) async {
  for (var i = 0; i < 20; i++) {
    try {
      await dir.delete(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

void main() {
  final clients = List<HttpClient>.generate(24, (_) => HttpClient());
  var next = 0;
  HttpClient take() => clients[next++];
  TestWidgetsFlutterBinding.ensureInitialized();

  ServerController build(
    Directory dir,
    _FakeRelay relay,
    TrustedDeviceStore trusted, {
    Duration approvalTimeout = const Duration(seconds: 30),
  }) {
    final http = take();
    return ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: trusted,
      hostCandidates: () async => const [],
      pairApprovalTimeout: approvalTimeout,
      relayBaseUrl: relay.url,
      relayConnect: ({
        required Uri baseUrl,
        required String roomId,
        required RelayRole role,
        Duration timeout = const Duration(seconds: 10),
      }) =>
          connectRelay(
            baseUrl: baseUrl,
            roomId: roomId,
            role: role,
            timeout: timeout,
            httpClientFactory: () => http,
          ),
    );
  }

  /// Opens a pair-room guest and waits for the W2 request to appear.
  Future<(RelayTransport, SecureSession, List<Message>)> requestApproval(
    ServerController controller,
    _FakeRelay relay,
    Identity phone,
    Uint8List hostPub,
  ) async {
    final room = await pairRoomId(controller.token!);
    final transport = await connectRelay(
      baseUrl: Uri.parse(relay.url),
      roomId: room,
      role: RelayRole.guest,
      httpClientFactory: take,
    );
    final session = await SecureSession.connect(
      transport: transport,
      identity: phone,
      serverStaticPub: hostPub,
    );
    final messages = <Message>[];
    session.messages.listen(messages.add);
    await session.send(
      AuthMsg(mode: 'pair', token: controller.token, deviceName: 'Phone'),
    );
    await _wait(
      () => controller.pendingApproval != null,
      'pair_pending window',
    );
    return (transport, session, messages);
  }

  test('§18.5.4-4 reject reaches the phone and clears W2', () async {
    final dir = await Directory.systemTemp.createTemp('fd-reject');
    addTearDown(() => _deleteTemp(dir));
    final relay = await _FakeRelay.start();
    addTearDown(relay.close);

    final trusted = TrustedDeviceStore(
      JsonStore(File('${dir.path}/trusted.json')),
    );
    final controller = build(dir, relay, trusted);
    addTearDown(controller.dispose);
    await controller.start();

    final phone = Identity.generate();
    final (transport, session, messages) =
        await requestApproval(controller, relay, phone, await controller.identity.publicKey());
    addTearDown(transport.close);

    controller.rejectPairing();
    final error = await session.closed.timeout(const Duration(seconds: 5));
    expect(error?.code, FdErrorCode.PAIR_REJECTED);
    expect(transport.closeCode, 4001);
    expect(messages.whereType<ErrorMsg>().map((m) => m.code), [FdErrorCode.PAIR_REJECTED]);
    expect(controller.pendingApproval, isNull);
    expect(controller.approvalSeconds, 0);
  });

  test('§18.5.4-5 timeout at 0 s rejects and clears W2', () async {
    final dir = await Directory.systemTemp.createTemp('fd-timeout');
    addTearDown(() => _deleteTemp(dir));
    final relay = await _FakeRelay.start();
    addTearDown(relay.close);

    final trusted = TrustedDeviceStore(
      JsonStore(File('${dir.path}/trusted.json')),
    );
    final controller = build(
      dir,
      relay,
      trusted,
      approvalTimeout: const Duration(seconds: 1),
    );
    addTearDown(controller.dispose);
    await controller.start();

    final phone = Identity.generate();
    final (transport, session, messages) =
        await requestApproval(controller, relay, phone, await controller.identity.publicKey());
    addTearDown(transport.close);
    expect(controller.approvalSeconds, 1);

    final error = await session.closed.timeout(const Duration(seconds: 5));
    expect(error?.code, FdErrorCode.PAIR_TIMEOUT);
    expect(transport.closeCode, 4001);
    expect(messages.whereType<ErrorMsg>().map((m) => m.code), [FdErrorCode.PAIR_TIMEOUT]);
    expect(controller.pendingApproval, isNull);
    expect(controller.approvalSeconds, 0);
  });

  test('§18.5.5 ㉚ revoke of an idle link closes the room socket', () async {
    final dir = await Directory.systemTemp.createTemp('fd-revoke-idle');
    addTearDown(() => _deleteTemp(dir));
    final relay = await _FakeRelay.start();
    addTearDown(relay.close);

    final host = Identity.generate();
    final phone = Identity.generate();
    final phonePub = await phone.publicKey();
    final phoneId = Identity.deviceIdOf(phonePub);
    final trusted = TrustedDeviceStore(
      JsonStore(File('${dir.path}/trusted.json')),
    );
    await trusted.upsert(
      TrustedDevice(
        deviceId: phoneId,
        name: 'Phone',
        publicKey: b64urlEncode(phonePub),
        pairedAt: 'now',
        lastSeenAt: 'now',
      ),
    );
    final controller = ServerController(
      identity: host,
      settings: WindowsSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: trusted,
      hostCandidates: () async => const [],
      relayBaseUrl: relay.url,
      relayConnect: ({
        required Uri baseUrl,
        required String roomId,
        required RelayRole role,
        Duration timeout = const Duration(seconds: 10),
      }) =>
          connectRelay(
            baseUrl: baseUrl,
            roomId: roomId,
            role: role,
            timeout: timeout,
            httpClientFactory: take,
          ),
    );
    addTearDown(controller.dispose);
    await controller.start();

    final room = await trustedRoomIdOf(host, phonePub);
    await _wait(
      () => controller.roomLinkFor(phoneId)?.state == RoomLinkState.waiting,
      'trusted link waiting',
    );
    final hostSocket = relay.rooms[room]!['host']!;
    expect(hostSocket.readyState, WebSocket.open);

    await controller.revokeDevice(phoneId);
    await _wait(
      () => hostSocket.readyState != WebSocket.open,
      'revoked room socket closed',
    );
    expect(controller.roomLinkFor(phoneId), isNull);

    // No host left in the room: the phone waits for a peer (§18.5.5 → ㉚).
    final guest = await connectRelay(
      baseUrl: Uri.parse(relay.url),
      roomId: room,
      role: RelayRole.guest,
      httpClientFactory: take,
    );
    addTearDown(guest.close);
    expect(guest.peerPresent, isFalse);
  });

  testWidgets('㉗ A6 [다시 시도] on a dead session leaves A1 under A3', (tester) async {
    final dir = Directory.systemTemp.createTempSync('fd-retry-nav');
    addTearDown(() => dir.deleteSync(recursive: true));
    final client = ClientController(
      identity: Identity.generate(),
      settings: AndroidSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: TrustedHostStore(
        JsonStore(File('${dir.path}/trusted.json')),
      ),
      isOnMobileData: () async => false,
      relayBaseUrl: '',
    );
    addTearDown(client.dispose);
    client.state = ConnState.failed;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const Scaffold(body: Text('A1')),
      ),
    );
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('A4')),
    ));
    await tester.pumpAndSettle();
    nav.push(MaterialPageRoute<void>(
      builder: (_) => ResultScreen(
        controller: client,
        result: const TransferResult(
          outcome: TransferOutcome.failed,
          ok: 0,
          skipped: 0,
          failed: 0,
          totalBytes: 62914560,
          duration: Duration.zero,
          failures: [],
          code: FdErrorCode.CONN_LOST,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('A4'), findsNothing);
    expect(find.text('연결'), findsOneWidget);

    // §4.1: A3 뒤로 → A1 (not the dead A4).
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('A1'), findsOneWidget);
  });

  testWidgets('㉖ W2 closes after 허용 and after 거부', (tester) async {
    final dir = Directory.systemTemp.createTempSync('fd-w2-close');
    addTearDown(() => dir.deleteSync(recursive: true));
    final controller = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: TrustedDeviceStore(
        JsonStore(File('${dir.path}/trusted.json')),
      ),
      hostCandidates: () async => const [],
      relayBaseUrl: '',
    );
    addTearDown(controller.dispose);
    const request = PairRequest(
      deviceName: 'Phone',
      confirmCode: '1234',
      timeout: Duration(seconds: 30),
    );

    Future<void> open() async {
      controller.pendingApproval = request;
      controller.approvalSeconds = 30;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => PairApprovalDialog(
                    controller: controller,
                    request: request,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    }

    await open();
    await tester.tap(find.text('허용'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(controller.pendingApproval, isNull);

    await open();
    await tester.tap(find.text('거부'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(controller.pendingApproval, isNull);
  });

  testWidgets(
      '§18.5.4-5 the countdown running to 0 closes W2 and sends PAIR_TIMEOUT',
      (tester) async {
    late final Directory dir;
    late final _FakeRelay relay;
    late final ServerController controller;
    late final SecureSession session;
    late final List<Message> messages;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('fd-countdown');
      relay = await _FakeRelay.start();
      final trusted = TrustedDeviceStore(
        JsonStore(File('${dir.path}/trusted.json')),
      );
      controller = build(
        dir,
        relay,
        trusted,
        approvalTimeout: const Duration(seconds: 1),
      );
      await controller.start();
    });
    addTearDown(() => tester.runAsync(() async {
          controller.dispose();
          await relay.close();
          await _deleteTemp(dir);
        }));

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: WindowsMainScreen(controller: controller),
      ),
    );
    await tester.pump();

    await tester.runAsync(() async {
      final room = await pairRoomId(controller.token!);
      final transport = await connectRelay(
        baseUrl: Uri.parse(relay.url),
        roomId: room,
        role: RelayRole.guest,
        httpClientFactory: take,
      );
      session = await SecureSession.connect(
        transport: transport,
        identity: Identity.generate(),
        serverStaticPub: await controller.identity.publicKey(),
      );
      messages = <Message>[];
      session.messages.listen(messages.add);
      await session.send(
        AuthMsg(mode: 'pair', token: controller.token, deviceName: 'Phone'),
      );
      await _wait(
        () => controller.pendingApproval != null,
        'pair_pending window',
      );
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(PairApprovalDialog), findsOneWidget);
    expect(controller.pendingApproval, isNotNull);

    // No test hooks: the product's own 1 s countdown ticks on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1600)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PairApprovalDialog), findsNothing);
    expect(find.text('새 기기 연결 요청'), findsNothing);
    expect(controller.pendingApproval, isNull);
    expect(
      messages.whereType<ErrorMsg>().map((m) => m.code),
      [FdErrorCode.PAIR_TIMEOUT],
    );
  });
}
