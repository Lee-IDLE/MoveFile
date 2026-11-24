import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../log/log.dart';
import '../protocol/error_codes.dart';
import 'transport.dart';

enum RelayRole { host, guest }

sealed class RelayEvent {
  const RelayEvent();
}

class RelayReady extends RelayEvent {
  const RelayReady(this.peer);

  final bool peer;
}

class RelayPeerJoined extends RelayEvent {
  const RelayPeerJoined();
}

/// §18.4: WebSocket transport on top of the relay. Frames pass through
/// unchanged; the relay's own control texts are filtered into [events].
class RelayTransport implements Transport {
  RelayTransport._(this._socket) {
    _subscription = _socket.listen(
      _onEvent,
      onError: (Object error, StackTrace stackTrace) {
        if (!_incoming.isClosed) _incoming.addError(error, stackTrace);
        _complete();
      },
      onDone: _complete,
      cancelOnError: false,
    );
    _socket.done.then((_) => _complete(), onError: (_) => _complete());
  }

  final WebSocket _socket;
  final StreamController<Object> _incoming = StreamController<Object>();
  final StreamController<RelayEvent> _events =
      StreamController<RelayEvent>.broadcast();
  final List<RelayEvent> _earlyEvents = [];
  bool _eventsClaimed = false;
  final Completer<void> _done = Completer<void>();
  final Completer<bool> _ready = Completer<bool>();
  late final StreamSubscription<dynamic> _subscription;

  /// §18.4.1: `ready.peer` at connect time.
  bool peerPresent = false;

  @override
  Stream<Object> get incoming => _incoming.stream;

  Stream<RelayEvent> get events {
    if (!_eventsClaimed) {
      _eventsClaimed = true;
      // `peer_joined` can arrive before the hub subscribes; keep it.
      scheduleMicrotask(() {
        for (final event in _earlyEvents) {
          if (!_events.isClosed) _events.add(event);
        }
        _earlyEvents.clear();
      });
    }
    return _events.stream;
  }

  void _onEvent(dynamic event) {
    if (event is String) {
      final control = _control(event);
      if (control != null) {
        _onControl(control);
        return;
      }
      _incoming.add(event);
      return;
    }
    if (event is List<int>) {
      _incoming.add(Uint8List.fromList(event));
    }
  }

  /// Handshake texts carry `type` only, so a `relay` key never collides.
  static Map<String, dynamic>? _control(String text) {
    if (!text.contains('"relay"')) return null;
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic> && decoded.containsKey('relay')) {
        return decoded;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  void _onControl(Map<String, dynamic> control) {
    switch (control['relay']) {
      case 'ready':
        final peer = control['peer'] == true;
        peerPresent = peer;
        if (!_ready.isCompleted) _ready.complete(peer);
      case 'peer_joined':
        if (_eventsClaimed) {
          if (!_events.isClosed) _events.add(const RelayPeerJoined());
        } else {
          _earlyEvents.add(const RelayPeerJoined());
        }
      default:
        FdLog.debug('relay', 'relay_control_unknown', {});
    }
  }

  void _complete() {
    if (!_ready.isCompleted) {
      _ready.completeError(const FdError(FdErrorCode.RELAY_UNAVAILABLE));
    }
    if (!_done.isCompleted) _done.complete();
    if (!_incoming.isClosed) _incoming.close();
    if (!_events.isClosed) _events.close();
  }

  @override
  void sendText(String text) => _socket.add(text);

  @override
  void sendBinary(Uint8List bytes) => _socket.add(bytes);

  @override
  Future<void> close([int code = 1000, String? reason]) async {
    // 1005/1006/1015 are reserved: the wire gets an empty close frame instead.
    final reserved = code == 1005 || code == 1006 || code == 1015;
    await _socket.close(reserved ? null : code, reserved ? null : reason);
    await _subscription.cancel();
    _complete();
  }

  @override
  Future<void> get done => _done.future;

  @override
  int? get closeCode => _socket.closeCode;
}

/// §18.4.1: upgrade by hand so the HTTP status and `x-fd-error` are readable.
Future<RelayTransport> connectRelay({
  required Uri baseUrl,
  required String roomId,
  required RelayRole role,
  Duration timeout = const Duration(seconds: 10),
  HttpClient Function()? httpClientFactory,
  Random? random,
}) async {
  final watch = Stopwatch()..start();
  final client = (httpClientFactory ?? HttpClient.new)();
  final secure = baseUrl.scheme != 'ws';
  final uri = baseUrl.replace(
    scheme: secure ? 'https' : 'http',
    path: '/v1/room/$roomId',
    queryParameters: {'role': role.name},
  );
  final rng = random ?? Random.secure();
  final keyBytes = Uint8List.fromList(
    List<int>.generate(16, (_) => rng.nextInt(256)),
  );
  final key = base64Encode(keyBytes);

  Duration remaining() {
    final left = timeout - watch.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  try {
    final request = await client.openUrl('GET', uri).timeout(remaining());
    request.headers.set('Connection', 'Upgrade');
    request.headers.set('Upgrade', 'websocket');
    request.headers.set('Sec-WebSocket-Version', '13');
    request.headers.set('Sec-WebSocket-Key', key);
    final response = await request.close().timeout(remaining());

    if (response.statusCode != 101) {
      final header = response.headers.value('x-fd-error');
      final code = _statusError(response.statusCode, header);
      FdLog.warn('relay', 'relay_fail', {
        'stage': 'http',
        'http': response.statusCode,
        'cls': header ?? '',
      });
      client.close(force: true);
      throw FdError(code, header == 'rate_limited' ? 'rate_limited' : null);
    }
    if (response.headers.value('sec-websocket-accept') != _acceptFor(key)) {
      FdLog.warn('relay', 'relay_fail', {'stage': 'upgrade'});
      client.close(force: true);
      throw const FdError(FdErrorCode.RELAY_UNAVAILABLE);
    }

    final socket = await response.detachSocket();
    final ws = WebSocket.fromUpgradedSocket(
      socket,
      serverSide: false,
      compression: CompressionOptions.compressionOff,
    );
    ws.pingInterval = const Duration(seconds: 30);
    final transport = RelayTransport._(ws);
    try {
      transport.peerPresent = await transport._ready.future.timeout(remaining());
    } on TimeoutException {
      await transport.close();
      FdLog.warn('relay', 'relay_fail', {'stage': 'timeout'});
      throw const FdError(FdErrorCode.RELAY_UNAVAILABLE);
    }
    return transport;
  } on FdError {
    rethrow;
  } on HandshakeException {
    FdLog.warn('relay', 'relay_fail', {'stage': 'tls'});
    throw const FdError(FdErrorCode.NET_NO_INTERNET);
  } on TlsException {
    FdLog.warn('relay', 'relay_fail', {'stage': 'tls'});
    throw const FdError(FdErrorCode.NET_NO_INTERNET);
  } on HttpException {
    // A reset connection surfaces as HttpException, not SocketException.
    FdLog.warn('relay', 'relay_fail', {'stage': 'socket'});
    throw const FdError(FdErrorCode.NET_NO_INTERNET);
  } on SocketException catch (error) {
    final message = '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();
    final dns = message.contains('lookup') || message.contains('name');
    FdLog.warn('relay', 'relay_fail', {'stage': dns ? 'dns' : 'socket'});
    throw const FdError(FdErrorCode.NET_NO_INTERNET);
  } on TimeoutException {
    FdLog.warn('relay', 'relay_fail', {'stage': 'timeout'});
    throw const FdError(FdErrorCode.RELAY_UNAVAILABLE);
  } catch (_) {
    FdLog.warn('relay', 'relay_fail', {'stage': 'socket'});
    throw const FdError(FdErrorCode.RELAY_UNAVAILABLE);
  }
}

/// §18.4.4 status table.
FdErrorCode _statusError(int status, String? header) {
  if (status == 503 && header == 'quota') return FdErrorCode.RELAY_QUOTA;
  if (status == 429 && header == 'rate_limited') {
    return FdErrorCode.RELAY_UNAVAILABLE;
  }
  if (status == 503 && header == 'unavailable') {
    return FdErrorCode.RELAY_UNAVAILABLE;
  }
  if ((status == 429 || status == 503) && header == null) {
    return FdErrorCode.RELAY_QUOTA;
  }
  return FdErrorCode.RELAY_UNAVAILABLE;
}

String _acceptFor(String key) => base64Encode(
      crypto.sha1
          .convert(utf8.encode('${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11'))
          .bytes,
    );
