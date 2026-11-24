import 'dart:convert';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';

Future<Directory> _temp() => Directory.systemTemp.createTemp('fd-relay-flow');

/// flutter_test replaces HttpClient with a 400 stub; build the real one before
/// the binding installs its override.
Future<RelayTransport> _realConnectRelay(
  HttpClient http, {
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
    );

ClientController _client(
  Directory dir, {
  required String relayUrl,
  required HttpClient http,
  Duration lanTimeout = const Duration(milliseconds: 200),
  Duration relayTimeout = const Duration(seconds: 2),
  Duration peerWait = const Duration(milliseconds: 150),
  Duration authTimeout = const Duration(seconds: 1),
}) =>
    ClientController(
      identity: Identity.generate(),
      settings:
          AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
      relayBaseUrl: relayUrl,
      connectRelayFn: ({
        required Uri baseUrl,
        required String roomId,
        required RelayRole role,
        Duration timeout = const Duration(seconds: 10),
      }) =>
          _realConnectRelay(
            http,
            baseUrl: baseUrl,
            roomId: roomId,
            role: role,
            timeout: timeout,
          ),
      lanTimeout: lanTimeout,
      relayTimeout: relayTimeout,
      peerWait: peerWait,
      authTimeout: authTimeout,
      overallTimeout: const Duration(seconds: 6),
    );

Future<TrustedHost> _host(ClientController client) async {
  final pub = await client.identity.publicKey();
  return TrustedHost(
    deviceId: Identity.deviceIdOf(pub),
    name: 'PC',
    publicKey: b64urlEncode(pub),
    hosts: const ['127.0.0.1'],
    port: 1,
    pairedAt: 'now',
    lastSeenAt: 'now',
  );
}

Future<void> _waitFailed(ClientController client) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (client.state != ConnState.failed) {
    if (DateTime.now().isAfter(deadline)) {
      fail('connect did not fail (state=${client.state})');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  // flutter_test stubs HttpClient; build real ones before the binding override.
  final clients = List<HttpClient>.generate(8, (_) => HttpClient());
  var next = 0;
  HttpClient take() => clients[next++];
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§18.4.4 an offline relay maps to NET_NO_INTERNET', () async {
    final dir = await _temp();
    addTearDown(() => dir.delete(recursive: true));
    final client = ClientController(
      identity: Identity.generate(),
      settings:
          AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
      relayBaseUrl: 'ws://127.0.0.1:1',
      connectRelayFn: ({
        required Uri baseUrl,
        required String roomId,
        required RelayRole role,
        Duration timeout = const Duration(seconds: 10),
      }) async =>
          throw const FdError(FdErrorCode.NET_NO_INTERNET),
      lanTimeout: const Duration(milliseconds: 200),
      relayTimeout: const Duration(seconds: 2),
      peerWait: const Duration(milliseconds: 150),
      authTimeout: const Duration(seconds: 1),
      overallTimeout: const Duration(seconds: 6),
    );
    await client.connectHost(await _host(client));
    expect(client.state, ConnState.failed);
    expect(client.failure, FdErrorCode.NET_NO_INTERNET);
  });

  test('§18.4.4 a quota response maps to RELAY_QUOTA', () async {
    final dir = await _temp();
    addTearDown(() => dir.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = 503;
      request.response.headers.set('x-fd-error', 'quota');
      await request.response.close();
    });

    final client = _client(
      dir,
      relayUrl: 'ws://127.0.0.1:${server.port}',
      http: take(),
    );
    await client.connectHost(await _host(client));
    expect(client.state, ConnState.failed);
    expect(client.failure, FdErrorCode.RELAY_QUOTA);
  });

  test('§18.6 an empty room ends as NET_PC_OFFLINE after the peer wait', () async {
    final dir = await _temp();
    addTearDown(() => dir.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'relay': 'ready', 'peer': false}));
    });

    final client = _client(
      dir,
      relayUrl: 'ws://127.0.0.1:${server.port}',
      http: take(),
    );
    final watch = Stopwatch()..start();
    await client.connectHost(await _host(client));
    await _waitFailed(client);
    expect(client.failure, FdErrorCode.NET_PC_OFFLINE);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('§18.6.1 mobile data is only asked on a relay session', () async {
    final dir = await _temp();
    addTearDown(() => dir.delete(recursive: true));
    var asked = 0;
    final client = ClientController(
      identity: Identity.generate(),
      settings:
          AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
      isOnMobileData: () async {
        asked++;
        return true;
      },
    );
    expect(await client.usingMobileData(), isFalse);
    expect(asked, 0);
    expect(client.route, isNull);
  });
}
