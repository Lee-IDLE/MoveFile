import 'dart:convert';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/windows/relay_hub.dart';
import 'package:folder_download/windows/server_controller.dart';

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

/// Windows can still hold a handle for a moment (relay sockets, atomic JSON
/// writes), so the recursive delete may fail with errno 32. Retry briefly.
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
  final clients = List<HttpClient>.generate(8, (_) => HttpClient());
  var next = 0;
  HttpClient take() => clients[next++];
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§18.5.4 remote pairing needs approval, then resumes over the relay',
      () async {
    final dir = await Directory.systemTemp.createTemp('fd-relay-e2e');
    addTearDown(() => _deleteTemp(dir));
    final relay = await _FakeRelay.start();
    addTearDown(relay.close);

    final host = Identity.generate();
    final phone = Identity.generate();
    final hostPub = await host.publicKey();
    final phoneId = await phone.deviceId();

    final http = take();
    final controller = ServerController(
      identity: host,
      settings: WindowsSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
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
            httpClientFactory: () => http,
          ),
    );
    addTearDown(controller.dispose);
    await controller.start();
    expect(controller.token, isNotNull);

    final pairRoom = await pairRoomId(controller.token!);
    final guestHttp = take();
    final transport = await connectRelay(
      baseUrl: Uri.parse(relay.url),
      roomId: pairRoom,
      role: RelayRole.guest,
      httpClientFactory: () => guestHttp,
    );
    addTearDown(transport.close);
    final session = await SecureSession.connect(
      transport: transport,
      identity: phone,
      serverStaticPub: hostPub,
    );
    final messages = <Message>[];
    session.messages.listen(messages.add);
    await session.send(
      AuthMsg(
        mode: 'pair',
        token: controller.token,
        deviceName: 'Phone',
      ),
    );

    await _wait(
      () => controller.pendingApproval != null,
      'pair_pending window',
    );
    final request = controller.pendingApproval!;
    expect(request.deviceName, 'Phone');
    expect(request.confirmCode, confirmCode(session.transcriptHash));
    controller.approvePairing();

    await _wait(() => controller.state == ServerState.connected, 'auth_ok');
    await _wait(
      () => messages.whereType<AuthOk>().isNotEmpty,
      'auth_ok message',
    );
    expect(controller.sessionRoute, ConnRoute.relay);
    expect(controller.trusted.find(phoneId), isNotNull);
    expect(messages.whereType<PairPending>(), isNotEmpty);
    expect(messages.whereType<AuthOk>(), isNotEmpty);
    expect(controller.roomLinkFor(phoneId), isNotNull);

    await controller.revokeDevice(phoneId);
    final error = await session.closed.timeout(const Duration(seconds: 5));
    expect(error?.code, FdErrorCode.AUTH_REVOKED);
    expect(controller.trusted.find(phoneId), isNull);
    expect(controller.roomLinkFor(phoneId), isNull);
  });

  test('§18.5.2 a trusted room accepts only resume for its own device', () async {
    final dir = await Directory.systemTemp.createTemp('fd-relay-trusted');
    addTearDown(() => _deleteTemp(dir));
    final relay = await _FakeRelay.start();
    addTearDown(relay.close);

    final host = Identity.generate();
    final phone = Identity.generate();
    final hostPub = await host.publicKey();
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

    final http = take();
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
            httpClientFactory: () => http,
          ),
    );
    addTearDown(controller.dispose);
    await controller.start();
    await _wait(
      () => controller.roomLinkFor(phoneId)?.state == RoomLinkState.waiting,
      'trusted link waiting',
    );

    final room = await trustedRoomIdOf(host, phonePub);
    final guestHttp = take();
    final transport = await connectRelay(
      baseUrl: Uri.parse(relay.url),
      roomId: room,
      role: RelayRole.guest,
      httpClientFactory: () => guestHttp,
    );
    addTearDown(transport.close);
    final session = await SecureSession.connect(
      transport: transport,
      identity: phone,
      serverStaticPub: hostPub,
    );
    addTearDown(session.close);
    await session.send(const AuthMsg(mode: 'resume', deviceName: 'Phone'));

    await _wait(() => controller.state == ServerState.connected, 'resume ok');
    expect(controller.sessionRoute, ConnRoute.relay);

  });
}
