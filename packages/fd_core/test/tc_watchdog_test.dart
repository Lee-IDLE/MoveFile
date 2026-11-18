import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

/// §6.6 / ⑥: 15 s of silence must become CONN_LOST by 16 s.
///
/// `watchdogTimeout` is injectable, so the suite uses 1.5 s (10×). The check
/// period is a fixed 1 s timer and is not injectable — the spec's +1 s is that
/// period, so it is not scaled below 1 s. A dead peer's socket close is capped
/// at 300 ms and can stack on the next tick when the injected timeout is not
/// aligned with it. 400 ms is runner slack under a parallel `dart test`.
const _scale = 10;
final _timeout = Duration(milliseconds: 15000 ~/ _scale);
final _allowance = const Duration(seconds: 1) +
    const Duration(milliseconds: 300) +
    const Duration(milliseconds: 400);

/// Drops inbound frames after the handshake and never completes [close] or
/// [done]. That is a peer whose Wi-Fi died: TCP close blocks, and only the
/// local watchdog may end the session.
class _DeadSilentTransport implements Transport {
  _DeadSilentTransport(this.inner);

  final Transport inner;
  var dropIncoming = false;
  final StreamController<Object> _incoming = StreamController<Object>();
  final Completer<void> _done = Completer<void>();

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
        // A dead peer does not deliver socket done. Ignore it so a live
        // counterpart closing later cannot stand in for the watchdog.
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
  Future<void> close([int code = 1000, String? reason]) => Completer<void>().future;

  @override
  Future<void> get done => _done.future;

  @override
  int? get closeCode => null;
}

Future<void> _expectSilence({required bool windowsSide}) async {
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

  final serverTransport = _DeadSilentTransport(WsTransport(serverSocket))..arm();
  final clientTransport = _DeadSilentTransport(WsTransport(clientSocket))..arm();
  final watched = windowsSide ? serverTransport : clientTransport;

  final serverFuture = SecureSession.accept(
    transport: serverTransport,
    identity: identity,
    pingInterval: const Duration(seconds: 30),
    watchdogTimeout: windowsSide ? _timeout : const Duration(seconds: 30),
  );
  final clientFuture = SecureSession.connect(
    transport: clientTransport,
    identity: Identity.generate(),
    serverStaticPub: await identity.publicKey(),
    pingInterval: const Duration(seconds: 30),
    watchdogTimeout: windowsSide ? const Duration(seconds: 30) : _timeout,
  );
  final server = await serverFuture;
  final client = await clientFuture;
  final session = windowsSide ? server : client;

  watched.dropIncoming = true;
  final silentAt = DateTime.now();
  final error = await session.closed.timeout(
    _timeout + _allowance + const Duration(seconds: 3),
    onTimeout: () => throw TestFailure(
      'silence of ${_timeout.inMilliseconds} ms (scaled 15 s) did not become '
      'CONN_LOST within ${_timeout.inMilliseconds + _allowance.inMilliseconds} ms '
      '(scaled 16 s) on the ${windowsSide ? 'Windows' : 'Android'} side',
    ),
  );
  final elapsed = DateTime.now().difference(silentAt);
  expect(error?.code, FdErrorCode.CONN_LOST);
  expect(
    elapsed.inMilliseconds,
    greaterThanOrEqualTo(_timeout.inMilliseconds - 50),
    reason: 'CONN_LOST before the 15 s silence (scaled)',
  );
  expect(
    elapsed.inMilliseconds,
    lessThanOrEqualTo(_timeout.inMilliseconds + _allowance.inMilliseconds),
    reason:
        'elapsed ${elapsed.inMilliseconds} ms, limit '
        '${_timeout.inMilliseconds + _allowance.inMilliseconds} ms '
        '(injected ${ _timeout.inMilliseconds} ms for 15 s, +1 s tick, '
        '${windowsSide ? 'Windows' : 'Android'})',
  );
  // Stop the other side so its 30 s timers do not hold the isolate.
  final other = windowsSide ? client : server;
  await other.close().timeout(const Duration(seconds: 2));
}

void main() {
  test(
    'TC-52 client silence of 15s scaled becomes CONN_LOST within 15s+1s',
    () => _expectSilence(windowsSide: false),
    timeout: const Timeout(Duration(seconds: 20)),
  );

  test(
    'TC-52 Windows detects a silent phone within 15s+1s scaled',
    () => _expectSilence(windowsSide: true),
    timeout: const Timeout(Duration(seconds: 20)),
  );
}
