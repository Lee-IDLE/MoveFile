import 'dart:async';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/connector.dart';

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

  test('TC-60 a different /24 is NET_DIFFERENT_NETWORK', () async {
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

  test('TC-61 same /24 is NET_UNREACHABLE; null phone IP is NET_NO_WIFI', () async {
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

  test('TC-62 closed 127.0.0.1 and unroutable 192.0.2.1 fail on real sockets', () async {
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

  test('TC-62 a hanging host fails after the injected per-host timeout', () async {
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

  test('TC-62 a live host is used without waiting for the dead one', () async {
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
}
