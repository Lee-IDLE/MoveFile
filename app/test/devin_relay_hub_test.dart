import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/windows/relay_hub.dart';

/// Minimal §18.3.3 room: one socket per role, ready/peer_joined, forwarding.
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
          other.close(4104, 'peer gone');
        }
      },
    );
  }

  Future<void> close() => server.close(force: true);
}

Future<void> _wait(bool Function() ready, String reason) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) fail('timeout: $reason');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  // flutter_test stubs HttpClient; build real ones before the binding override.
  final clients = List<HttpClient>.generate(8, (_) => HttpClient());
  var next = 0;
  HttpClient take() => clients[next++];
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§18.5.1 a trusted link waits, starts a session and reconnects', () async {
    final dir = await Directory.systemTemp.createTemp('fd-relay-hub');
    addTearDown(() => dir.delete(recursive: true));
    final relay = await _FakeRelay.start();
    addTearDown(relay.close);

    final host = Identity.generate();
    final phone = Identity.generate();
    final phonePub = await phone.publicKey();
    final trusted = TrustedDeviceStore(JsonStore(File('${dir.path}/t.json')));
    await trusted.upsert(
      TrustedDevice(
        deviceId: Identity.deviceIdOf(phonePub),
        name: 'Phone',
        publicKey: b64urlEncode(phonePub),
        pairedAt: 'now',
        lastSeenAt: 'now',
      ),
    );

    final sessions = <RoomKind>[];
    final gate = Completer<void>();
    final http = take();
    final hub = RelayHub(
      identity: host,
      baseUrl: Uri.parse(relay.url),
      trusted: trusted,
      onSession: (link, transport, kind) async {
        sessions.add(kind);
        await gate.future;
      },
      connect: ({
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
    addTearDown(hub.dispose);
    await hub.start();

    final link = hub.trustedLinks.single;
    await _wait(() => link.state == RoomLinkState.waiting, 'host waiting');

    final roomId = await trustedRoomIdOf(host, phonePub);
    final guestHttp = take();
    final guest = await connectRelay(
      baseUrl: Uri.parse(relay.url),
      roomId: roomId,
      role: RelayRole.guest,
      httpClientFactory: () => guestHttp,
    );
    addTearDown(guest.close);

    await _wait(() => sessions.length == 1, 'session start');
    expect(sessions.single, RoomKind.trusted);
    expect(link.state, RoomLinkState.inSession);

    gate.complete();
    await _wait(() => link.state == RoomLinkState.waiting, 'reconnect');
  });

  test('§18.5.1 a new pair token replaces an idle pair link', () async {
    final dir = await Directory.systemTemp.createTemp('fd-relay-pair');
    addTearDown(() => dir.delete(recursive: true));
    final relay = await _FakeRelay.start();
    addTearDown(relay.close);

    final http = take();
    final hub = RelayHub(
      identity: Identity.generate(),
      baseUrl: Uri.parse(relay.url),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/t.json'))),
      onSession: (link, transport, kind) async {},
      connect: ({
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
    addTearDown(hub.dispose);

    final first = randomBytes(16);
    await hub.setPairToken(first);
    final oldLink = hub.pairLink!;
    await _wait(() => oldLink.state == RoomLinkState.waiting, 'first pair');

    await hub.setPairToken(randomBytes(16));
    await _wait(() => oldLink.removed, 'old pair removed');
    expect(hub.pairLink, isNotNull);
    expect(hub.pairLink, isNot(oldLink));
  });
}
