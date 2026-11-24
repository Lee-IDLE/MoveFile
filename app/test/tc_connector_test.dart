import 'dart:async';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/connector.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/relay_config.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';

const _wifi = MethodChannel('dev.fluttercommunity.plus/network_info');

void _mockWifi(String? ip) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_wifi, (call) async {
    if (call.method == 'wifiIPAddress') return ip;
    return null;
  });
}

Future<WebSocket> _refused(String url) =>
    Future<WebSocket>.error(const SocketException('refused'));

Future<WebSocket> _hangs(String url) => Completer<WebSocket>().future;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_wifi, null);
  });

  test('TC-60 relay disabled: a different /24 is NET_DIFFERENT_NETWORK', () async {
    _mockWifi('192.168.1.5');
    final watch = Stopwatch()..start();
    await expectLater(
      connectToHost(
        identity: Identity.generate(),
        hosts: const ['192.168.0.12'],
        port: 1,
        serverPublicKey: randomBytes(32),
        openSocket: _refused,
        hostTimeout: const Duration(milliseconds: 200),
      ),
      throwsA(
        isA<FdError>().having(
          (e) => e.code,
          'code',
          FdErrorCode.NET_DIFFERENT_NETWORK,
        ),
      ),
    );
    expect(watch.elapsed.inMilliseconds, lessThan(2000));
  });

  test('TC-61 relay disabled: same /24 is NET_UNREACHABLE; null phone IP is NET_NO_WIFI', () async {
    _mockWifi('192.168.0.5');
    await expectLater(
      connectToHost(
        identity: Identity.generate(),
        hosts: const ['192.168.0.12'],
        port: 1,
        serverPublicKey: randomBytes(32),
        openSocket: _refused,
        hostTimeout: const Duration(milliseconds: 200),
      ),
      throwsA(
        isA<FdError>().having(
          (e) => e.code,
          'code',
          FdErrorCode.NET_UNREACHABLE,
        ),
      ),
    );

    _mockWifi(null);
    await expectLater(
      connectToHost(
        identity: Identity.generate(),
        hosts: const ['127.0.0.1'],
        port: 1,
        serverPublicKey: randomBytes(32),
        openSocket: _refused,
        hostTimeout: const Duration(milliseconds: 200),
      ),
      throwsA(
        isA<FdError>().having((e) => e.code, 'code', FdErrorCode.NET_NO_WIFI),
      ),
    );
  });

  test('TC-62 relay disabled: closed 127.0.0.1 and unroutable 192.0.2.1 fail on real sockets', () async {
    _mockWifi('127.0.0.1');
    final watch = Stopwatch()..start();
    await expectLater(
      connectToHost(
        identity: Identity.generate(),
        hosts: const ['127.0.0.1', '192.0.2.1'],
        port: 1,
        serverPublicKey: randomBytes(32),
      ),
      throwsA(
        isA<FdError>().having(
          (e) => e.code,
          'code',
          FdErrorCode.NET_UNREACHABLE,
        ),
      ),
    );
    expect(watch.elapsed.inMilliseconds, lessThan(8000));
  });

  test('TC-62 relay disabled: a hanging host fails after the injected per-host timeout', () async {
    _mockWifi('127.0.0.1');
    final watch = Stopwatch()..start();
    await expectLater(
      connectToHost(
        identity: Identity.generate(),
        hosts: const ['127.0.0.1', '192.0.2.1'],
        port: 1,
        serverPublicKey: randomBytes(32),
        openSocket: _hangs,
        hostTimeout: const Duration(milliseconds: 300),
      ),
      throwsA(
        isA<FdError>().having(
          (e) => e.code,
          'code',
          FdErrorCode.NET_UNREACHABLE,
        ),
      ),
    );
    expect(watch.elapsed.inMilliseconds, lessThan(2000));
  });

  test('TC-62 relay disabled: a live host is used without waiting for the dead one', () async {
    final identity = Identity.generate();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      if (request.uri.path != '/fd') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      try {
        await SecureSession.accept(
          transport: WsTransport(socket),
          identity: identity,
        );
      } catch (_) {}
    });

    final watch = Stopwatch()..start();
    final result = await connectToHost(
      identity: Identity.generate(),
      hosts: const ['192.0.2.1', '127.0.0.1'],
      port: http.port,
      serverPublicKey: await identity.publicKey(),
    ).timeout(const Duration(seconds: 8));
    addTearDown(result.session.close);
    expect(result.host, '127.0.0.1');
    expect(watch.elapsed.inMilliseconds, lessThan(3000));
  });

  test('TC-60 TC-61 relay disabled ClientController keeps the phase-1 codes', () async {
    expect(kRelayBaseUrl, isEmpty);
    final dir = await Directory.systemTemp.createTemp('fd_tc60_');
    addTearDown(() => dir.delete(recursive: true));
    Future<void> expectCode({
      required String? wifi,
      required List<String> hosts,
      required FdErrorCode code,
    }) async {
      _mockWifi(wifi);
      final tag = '${wifi ?? 'null'}_${hosts.join('_')}';
      final client = ClientController(
        identity: Identity.generate(),
        settings: AndroidSettingsStore(JsonStore(File('${dir.path}/s_$tag.json'))),
        trusted: TrustedHostStore(JsonStore(File('${dir.path}/h_$tag.json'))),
        relayBaseUrl: '',
        connectRelayFn: ({
          required Uri baseUrl,
          required String roomId,
          required RelayRole role,
          Duration timeout = const Duration(seconds: 10),
        }) async {
          fail('relay connect must not run when kRelayBaseUrl is empty');
        },
        connector: ({
          required Identity identity,
          required List<String> hosts,
          required int port,
          required Uint8List serverPublicKey,
        }) {
          return connectToHost(
            identity: identity,
            hosts: hosts,
            port: port,
            serverPublicKey: serverPublicKey,
            openSocket: _refused,
            hostTimeout: const Duration(milliseconds: 200),
          );
        },
      );
      addTearDown(client.dispose);
      await client.init();
      final pc = Identity.generate();
      await client.trusted.upsert(TrustedHost(
        deviceId: await pc.deviceId(),
        name: 'PC',
        publicKey: b64urlEncode(await pc.publicKey()),
        hosts: hosts,
        port: 9,
        pairedAt: trustedNow(),
        lastSeenAt: trustedNow(),
      ));
      await client.connectHost(client.trusted.hosts.single);
      expect(client.failure, code);
      expect(client.state, ConnState.failed);
    }

    await expectCode(
      wifi: '192.168.1.5',
      hosts: const ['192.168.0.12'],
      code: FdErrorCode.NET_DIFFERENT_NETWORK,
    );
    await expectCode(
      wifi: '192.168.0.5',
      hosts: const ['192.168.0.12'],
      code: FdErrorCode.NET_UNREACHABLE,
    );
    await expectCode(
      wifi: null,
      hosts: const ['127.0.0.1'],
      code: FdErrorCode.NET_NO_WIFI,
    );
  });
}
