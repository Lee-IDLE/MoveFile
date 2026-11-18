import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

/// Drops inbound frames after the handshake, so only the injected watchdog can
/// end the session.
class _DropTransport implements Transport {
  _DropTransport(this.inner);

  final Transport inner;
  var dropIncoming = false;
  final StreamController<Object> _incoming = StreamController<Object>();

  void arm() {
    inner.incoming.listen(
      (event) {
        if (!dropIncoming && !_incoming.isClosed) _incoming.add(event);
      },
      onError: (Object error, StackTrace stack) {
        if (!dropIncoming && !_incoming.isClosed) {
          _incoming.addError(error, stack);
        }
      },
      onDone: () {
        if (!_incoming.isClosed) _incoming.close();
      },
    );
  }

  @override
  Stream<Object> get incoming => _incoming.stream;

  @override
  void sendText(String text) => inner.sendText(text);

  @override
  void sendBinary(Uint8List bytes) => inner.sendBinary(bytes);

  @override
  Future<void> close([int code = 1000, String? reason]) => inner.close(code, reason);

  @override
  Future<void> get done => inner.done;

  @override
  int? get closeCode => inner.closeCode;
}

void main() {
  test(
    'TC-52 silent peer becomes CONN_LOST after the injected watchdog timeout',
    () async {
      final identity = Identity.generate();
      final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => http.close(force: true));
      final accepted = Completer<WebSocket>();
      http.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        if (!accepted.isCompleted) accepted.complete(socket);
      });
      final clientSocket = await WebSocket.connect('ws://127.0.0.1:${http.port}/fd');
      final serverSocket = await accepted.future;
      addTearDown(() async {
        try {
          await clientSocket.close();
        } catch (_) {}
        try {
          await serverSocket.close();
        } catch (_) {}
      });

      final serverFuture = SecureSession.accept(
        transport: WsTransport(serverSocket),
        identity: identity,
      );
      final drop = _DropTransport(WsTransport(clientSocket))..arm();
      final client = await SecureSession.connect(
        transport: drop,
        identity: Identity.generate(),
        serverStaticPub: await identity.publicKey(),
        pingInterval: const Duration(milliseconds: 200),
        watchdogTimeout: const Duration(seconds: 1),
      );
      await serverFuture;
      drop.dropIncoming = true;
      final silentAt = DateTime.now();

      final error = await client.closed.timeout(const Duration(seconds: 8));
      final elapsed = DateTime.now().difference(silentAt);
      expect(error?.code, FdErrorCode.CONN_LOST);
      // Watchdog is checked on a 1s tick with a strict `>` compare, and the
      // tick starts at handshake end, a few milliseconds before silence.
      expect(elapsed.inMilliseconds, greaterThanOrEqualTo(700));
      expect(elapsed.inMilliseconds, lessThan(4000));
    },
    timeout: const Timeout(Duration(seconds: 20)),
  );
}
