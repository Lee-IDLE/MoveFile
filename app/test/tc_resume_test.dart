import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/connector.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/windows/server_controller.dart';

class _Link {
  _Link(this.socket, this.session);

  final WebSocket socket;
  final SecureSession session;
  final List<Message> inbox = <Message>[];
}

Future<void> _wait(bool Function() ready, String why) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) fail(why);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<ServerController> _server(Directory dir, Identity identity) async {
  final controller = ServerController(
    identity: identity,
    settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win-settings.json'))),
    trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
    hostCandidates: () async => const ['127.0.0.1'],
  );
  await controller.start();
  expect(controller.state, ServerState.listening, reason: '${controller.bindError}');
  return controller;
}

Future<ConnectionResult> _loopback({
  required Identity identity,
  required List<String> hosts,
  required int port,
  required Uint8List serverPublicKey,
}) async {
  final socket = await WebSocket.connect('ws://127.0.0.1:$port/fd');
  final session = await SecureSession.connect(
    transport: WsTransport(socket),
    identity: identity,
    serverStaticPub: serverPublicKey,
  );
  return ConnectionResult(session: session, host: '127.0.0.1');
}

ClientController _client(
  Directory dir,
  Identity identity, {
  HostConnector? connector,
}) {
  return ClientController(
    identity: identity,
    settings: AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
    trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
    connector: connector ?? _loopback,
  );
}

TrustedHost _host(ServerController server) {
  final now = DateTime.now().toUtc().toIso8601String();
  return TrustedHost(
    deviceId: server.deviceId,
    name: 'PC',
    publicKey: b64urlEncode(server.publicKey),
    hosts: const ['127.0.0.1'],
    port: server.port,
    pairedAt: now,
    lastSeenAt: now,
  );
}

Future<_Link> _raw(
  ServerController server, {
  required Identity identity,
  required String mode,
  Uint8List? token,
}) async {
  final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
  final session = await SecureSession.connect(
    transport: WsTransport(socket),
    identity: identity,
    serverStaticPub: server.publicKey,
  );
  final link = _Link(socket, session);
  session.messages.listen(link.inbox.add);
  await session.send(AuthMsg(
    mode: mode,
    token: token,
    deviceName: 'Pixel 8',
  ));
  return link;
}

Future<void> _deleteTree(Directory dir) async {
  for (var attempt = 0; attempt < 8; attempt++) {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
      return;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('TC-95 bye then resume, restart, and a live session replaced with 4005', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc95_');
    addTearDown(() => _deleteTree(dir));
    final windows = Identity.generate();
    final phone = Identity.generate();
    ServerController? live = await _server(dir, windows);
    addTearDown(() => live?.dispose());
    var server = live;

    final client = _client(dir, phone);
    addTearDown(client.disconnect);
    final pair = server.pairUri;
    expect(pair, isNotNull, reason: 'loopback host candidate should publish a QR');
    await client.connectPair(pair!);
    expect(client.state, ConnState.connected, reason: '${client.failure}');
    expect(client.trusted.hosts, isNotEmpty);

    await client.disconnect();
    await _wait(() => server.state == ServerState.listening, 'server stayed connected after bye');
    await client.connectHost(client.trusted.hosts.single);
    expect(client.state, ConnState.connected, reason: '${client.failure}');
    await client.disconnect();
    await _wait(() => server.state == ServerState.listening, 'server stayed connected');

    final savedPort = server.port;
    server.dispose();
    live = null;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    ServerController? restarted;
    final restartDeadline = DateTime.now().add(const Duration(seconds: 12));
    while (DateTime.now().isBefore(restartDeadline)) {
      final next = ServerController(
        identity: windows,
        settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win-settings.json'))),
        trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
        hostCandidates: () async => const ['127.0.0.1'],
      );
      try {
        await next.start();
        if (next.state == ServerState.listening && next.port == savedPort) {
          restarted = next;
          break;
        }
      } catch (_) {
        // Bind can fail while another suite holds 47823–47829.
      }
      next.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    expect(restarted, isNotNull, reason: 'could not rebind port $savedPort');
    server = restarted!;
    live = server;
    await client.connectHost(client.trusted.hosts.single);
    expect(client.state, ConnState.connected, reason: '${client.failure}');
    await client.disconnect();
    await _wait(() => server.state == ServerState.listening, 'restarted server stayed connected');

    final held = await _raw(
      server,
      identity: phone,
      mode: 'resume',
    );
    addTearDown(() => held.socket.close().catchError((Object _) {}));
    await _wait(
      () => held.inbox.any((message) => message is AuthOk),
      'first resume did not authenticate',
    );
    expect(server.state, ServerState.connected);

    final replaced = await _raw(server, identity: phone, mode: 'resume');
    addTearDown(replaced.session.close);
    final old = await held.session.closed.timeout(const Duration(seconds: 5));
    expect(old, isNull);
    expect(held.socket.closeCode, 4005);
    await _wait(
      () => replaced.inbox.any((message) => message is AuthOk),
      'replacement resume was rejected',
    );
    expect(server.state, ServerState.connected);
    expect(server.connectedDeviceId, await phone.deviceId());
  }, timeout: const Timeout(Duration(seconds: 45)));

  test('TC-96 a failed resume socket is retried once after one second', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc96_');
    addTearDown(() => _deleteTree(dir));
    final server = await _server(dir, Identity.generate());
    addTearDown(server.dispose);
    final phone = Identity.generate();
    final paired = await _raw(
      server,
      identity: phone,
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
    );
    await _wait(() => server.state == ServerState.connected, 'pair did not connect');
    await paired.session.close();
    await _wait(() => server.state == ServerState.listening, 'pair session lingered');

    var calls = 0;
    final client = _client(
      dir,
      phone,
      connector: ({
        required Identity identity,
        required List<String> hosts,
        required int port,
        required Uint8List serverPublicKey,
      }) async {
        calls++;
        if (calls == 1) throw const FdError(FdErrorCode.NET_UNREACHABLE);
        return _loopback(
          identity: identity,
          hosts: hosts,
          port: port,
          serverPublicKey: serverPublicKey,
        );
      },
    );
    addTearDown(client.disconnect);
    final watch = Stopwatch()..start();
    final pending = client.connectHost(_host(server));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(client.state, ConnState.connecting);
    await pending;
    expect(client.state, ConnState.connected, reason: '${client.failure}');
    expect(calls, 2);
    expect(watch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 900)));
    expect(watch.elapsed, lessThan(const Duration(seconds: 8)));
  });

  test('TC-96 AUTH_UNKNOWN_DEVICE is not retried', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc96a_');
    addTearDown(() => _deleteTree(dir));
    final server = await _server(dir, Identity.generate());
    addTearDown(server.dispose);
    var calls = 0;
    final client = _client(
      dir,
      Identity.generate(),
      connector: ({
        required Identity identity,
        required List<String> hosts,
        required int port,
        required Uint8List serverPublicKey,
      }) async {
        calls++;
        return _loopback(
          identity: identity,
          hosts: hosts,
          port: port,
          serverPublicKey: serverPublicKey,
        );
      },
    );
    addTearDown(client.disconnect);
    final watch = Stopwatch()..start();
    await client.connectHost(_host(server));
    expect(client.state, ConnState.failed);
    expect(client.failure, FdErrorCode.AUTH_UNKNOWN_DEVICE);
    expect(client.failure, isNot(FdErrorCode.NET_UNREACHABLE));
    expect(calls, 1);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test(
    'TC-96 resume attempts share one 15 second budget',
    () async {
      final dir = await Directory.systemTemp.createTemp('fd_tc96b_');
      addTearDown(() => _deleteTree(dir));
      final server = await _server(dir, Identity.generate());
      addTearDown(server.dispose);
      var calls = 0;
      final client = _client(
        dir,
        Identity.generate(),
        connector: ({
          required Identity identity,
          required List<String> hosts,
          required int port,
          required Uint8List serverPublicKey,
        }) {
          calls++;
          if (calls == 1) {
            return Future<ConnectionResult>.error(
              const FdError(FdErrorCode.NET_UNREACHABLE),
            );
          }
          return Completer<ConnectionResult>().future;
        },
      );
      addTearDown(client.disconnect);
      final watch = Stopwatch()..start();
      await client.connectHost(_host(server));
      expect(watch.elapsed, lessThan(const Duration(milliseconds: 16500)));
      expect(watch.elapsed, greaterThanOrEqualTo(const Duration(seconds: 1)));
      expect(calls, 2);
      expect(client.state, ConnState.failed);
      expect(client.failure, FdErrorCode.NET_UNREACHABLE);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test('TC-97 SESSION_BUSY is preserved and logged as connect_fail', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc97_');
    addTearDown(() => _deleteTree(dir));
    await FdLog.init(dir, minLevel: FdLevel.debug);
    final server = await _server(dir, Identity.generate());
    addTearDown(server.dispose);

    final occupant = Identity.generate();
    final held = await _raw(
      server,
      identity: occupant,
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
    );
    addTearDown(() => held.socket.close().catchError((Object _) {}));
    await _wait(() => server.state == ServerState.connected, 'occupant did not connect');

    final phone = Identity.generate();
    final now = DateTime.now().toUtc().toIso8601String();
    await server.trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Pixel',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: now,
      lastSeenAt: now,
    ));

    final client = _client(dir, phone);
    addTearDown(client.disconnect);
    await client.connectHost(_host(server));
    expect(client.state, ConnState.failed);
    expect(client.failure, FdErrorCode.SESSION_BUSY);
    expect(client.failure, isNot(FdErrorCode.NET_UNREACHABLE));

    final rows = _rows(dir).where((row) => row['ev'] == 'connect_fail').toList();
    expect(rows, isNotEmpty);
    final data = rows.last['data'] as Map;
    expect(data['mode'], 'resume');
    expect(data['stage'], 'auth');
    expect(data['code'], 'SESSION_BUSY');
    expect(rows.last['lvl'], 'WARN');
  });

  test('TC-98 the server logs conn_open, hello, and session_replace', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc98_');
    addTearDown(() => _deleteTree(dir));
    await FdLog.init(dir, minLevel: FdLevel.debug);
    final server = await _server(dir, Identity.generate());
    addTearDown(server.dispose);
    final phone = Identity.generate();
    final first = await _raw(
      server,
      identity: phone,
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
    );
    addTearDown(() => first.socket.close().catchError((Object _) {}));
    await _wait(() => server.state == ServerState.connected, 'pair did not connect');

    final again = await _raw(server, identity: phone, mode: 'resume');
    addTearDown(again.session.close);
    await _wait(
      () => again.inbox.any((message) => message is AuthOk),
      'resume replace did not authenticate',
    );
    await first.session.closed.timeout(const Duration(seconds: 5));

    final rows = _rows(dir);
    expect(rows.where((row) => row['ev'] == 'conn_open').length, greaterThanOrEqualTo(2));
    expect(rows.where((row) => row['ev'] == 'hello').length, greaterThanOrEqualTo(2));
    final replaced = rows.where((row) => row['ev'] == 'session_replace').toList();
    expect(replaced, hasLength(1));
    expect((replaced.single['data'] as Map)['peer'], isNotNull);
    final opened = rows.firstWhere((row) => row['ev'] == 'conn_open');
    expect((opened['data'] as Map)['remote'], isNotNull);
  });
}

List<Map<String, dynamic>> _rows(Directory dir) {
  final file = File('${dir.path}/fd.log');
  expect(file.existsSync(), isTrue, reason: 'server and client wrote no log');
  return file
      .readAsLinesSync()
      .where((line) => line.trim().isNotEmpty)
      .map((line) => jsonDecode(line) as Map<String, dynamic>)
      .toList();
}
