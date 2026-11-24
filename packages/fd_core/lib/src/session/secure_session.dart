import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../crypto/frame_cipher.dart';
import '../crypto/handshake.dart';
import '../crypto/identity.dart';
import '../protocol/error_codes.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../transport/transport.dart';
import '../util/bytes.dart';

const int kProtocolVersion = 2;
const int _maxMessageBytes = 1024 * 1024;

/// Handshake + frame encryption + keep-alive (§6).
class SecureSession {
  SecureSession._(
    this._transport,
    this._identity,
    this._isClient,
    this._pingInterval,
    this._watchdogTimeout,
    this._watchdogTick,
  ) {
    // Handshake completers are only awaited on one side; keep the other side's
    // error from surfacing as an unhandled async error.
    _hello.future.ignore();
    _helloAck.future.ignore();
    _subscription = _transport.incoming.listen(
      _onRaw,
      onError: (Object _) => _onTransportDone(),
      onDone: _onTransportDone,
      cancelOnError: false,
    );
    _transport.done.then((_) => _onTransportDone(), onError: (_) => _onTransportDone());
  }

  static Future<SecureSession> connect({
    required Transport transport,
    required Identity identity,
    required Uint8List serverStaticPub,
    Duration pingInterval = const Duration(seconds: 5),
    Duration watchdogTimeout = const Duration(seconds: 13),
    Duration watchdogTick = const Duration(milliseconds: 500),
  }) async {
    final session = SecureSession._(
      transport,
      identity,
      true,
      pingInterval,
      watchdogTimeout,
      watchdogTick,
    );
    session._peerStaticPub = serverStaticPub;
    await session._clientHandshake(serverStaticPub);
    return session;
  }

  static Future<SecureSession> accept({
    required Transport transport,
    required Identity identity,
    Duration pingInterval = const Duration(seconds: 5),
    Duration watchdogTimeout = const Duration(seconds: 13),
    Duration watchdogTick = const Duration(milliseconds: 500),
  }) async {
    final session = SecureSession._(
      transport,
      identity,
      false,
      pingInterval,
      watchdogTimeout,
      watchdogTick,
    );
    await session._serverHandshake();
    return session;
  }

  final Transport _transport;
  final Identity _identity;
  final bool _isClient;
  final Duration _pingInterval;
  final Duration _watchdogTimeout;
  final Duration _watchdogTick;

  final StreamController<Message> _messages =
      StreamController<Message>.broadcast();
  final List<Message> _early = [];
  bool _messagesClaimed = false;
  final Completer<FdError?> _closed = Completer<FdError?>();
  final Completer<Hello> _hello = Completer<Hello>();
  final Completer<Object> _helloAck = Completer<Object>();
  final Queue<Uint8List> _pending = Queue<Uint8List>();

  late final StreamSubscription<Object> _subscription;
  FrameCipher? _outCipher;
  FrameCipher? _inCipher;
  Uint8List? _peerStaticPub;
  Uint8List? _transcriptHash;
  Timer? _pingTimer;
  Timer? _watchdog;
  Future<void> _sendChain = Future<void>.value();
  DateTime _lastFrameAt = DateTime.now();
  bool _handshakeDone = false;
  bool _draining = false;
  bool _finishing = false;
  bool _closing = false;
  Completer<void>? _drainDone;
  bool _initiated = false;
  bool _authenticated = false;
  FdError? _initiatedError;
  FdError? _closeError;
  FdErrorCode? _lastError;

  Stream<Message> get messages {
    if (!_messagesClaimed) {
      _messagesClaimed = true;
      // A frame can arrive between the handshake and the first listener;
      // a broadcast stream would drop it. Flush after `listen` is attached.
      scheduleMicrotask(() {
        for (final message in _early) {
          if (!_messages.isClosed) _messages.add(message);
        }
        _early.clear();
      });
    }
    return _messages.stream;
  }

  void _emit(Message message) {
    if (_messages.isClosed) return;
    if (_messagesClaimed) {
      _messages.add(message);
    } else {
      _early.add(message);
    }
  }

  Future<FdError?> get closed => _closed.future;

  FdError? get closeError => _closeError;

  bool get isClosed => _closed.isCompleted;

  Uint8List? get peerStaticPublicKey => _peerStaticPub;

  /// §18.5.4: both sides derive the same 4-digit approval code from this.
  Uint8List get transcriptHash => _transcriptHash ?? Uint8List(0);

  /// Call after the auth exchange so decrypt failures close with 4001.
  void markAuthenticated() => _authenticated = true;

  Future<void> _clientHandshake(Uint8List serverStaticPub) async {
    final ephemeral = await X25519().newKeyPair();
    final ephemeralPub = Uint8List.fromList(
      (await ephemeral.extractPublicKey()).bytes,
    );
    final staticPub = await _identity.publicKey();
    _transport.sendText(
      jsonEncode(Hello(v: kProtocolVersion, e: ephemeralPub, s: staticPub).toJson()),
    );

    final ack = await _helloAck.future;
    if (ack is HelloErr) throw FdError(ack.code);
    final helloAck = ack as HelloAck;
    if (helloAck.v != kProtocolVersion) {
      await _closeWith(4002, FdErrorCode.PROTO_VERSION);
      throw const FdError(FdErrorCode.PROTO_VERSION);
    }

    final keys = await deriveSessionKeys(
      isClient: true,
      localEphemeral: ephemeral,
      localStatic: await _identity.keyPair(),
      localStaticPub: staticPub,
      remoteEphemeralPub: helloAck.e,
      remoteStaticPub: serverStaticPub,
    );
    _transcriptHash = keys.th;
    _outCipher = FrameCipher(key: keys.a2w, direction: directionAndroidToWindows);
    _inCipher = FrameCipher(key: keys.w2a, direction: directionWindowsToAndroid);
    _start();
  }

  Future<void> _serverHandshake() async {
    final hello = await _hello.future;
    if (hello.v != kProtocolVersion) {
      _transport.sendText(jsonEncode(const HelloErr(code: FdErrorCode.PROTO_VERSION).toJson()));
      await _closeWith(4002, FdErrorCode.PROTO_VERSION);
      throw const FdError(FdErrorCode.PROTO_VERSION);
    }

    final ephemeral = await X25519().newKeyPair();
    final ephemeralPub = Uint8List.fromList(
      (await ephemeral.extractPublicKey()).bytes,
    );
    final staticPub = await _identity.publicKey();
    _peerStaticPub = hello.s;
    _transport.sendText(
      jsonEncode(HelloAck(v: kProtocolVersion, e: ephemeralPub).toJson()),
    );

    final keys = await deriveSessionKeys(
      isClient: false,
      localEphemeral: ephemeral,
      localStatic: await _identity.keyPair(),
      localStaticPub: staticPub,
      remoteEphemeralPub: hello.e,
      remoteStaticPub: hello.s,
    );
    _transcriptHash = keys.th;
    _outCipher = FrameCipher(key: keys.w2a, direction: directionWindowsToAndroid);
    _inCipher = FrameCipher(key: keys.a2w, direction: directionAndroidToWindows);
    _start();
  }

  void _start() {
    _handshakeDone = true;
    _lastFrameAt = DateTime.now();
    _pingTimer = Timer.periodic(_pingInterval, (_) {
      if (_closing || _closed.isCompleted) return;
      unawaited(send(Ping(ts: DateTime.now().millisecondsSinceEpoch)).catchError((_) {}));
    });
    _watchdog = Timer.periodic(_watchdogTick, (_) {
      if (_closing || _closed.isCompleted) return;
      if (DateTime.now().difference(_lastFrameAt) >= _watchdogTimeout) {
        unawaited(_closeWith(1001, FdErrorCode.CONN_LOST));
      }
    });
    unawaited(_drain());
  }

  void _onRaw(Object raw) {
    if (raw is String) {
      if (_handshakeDone) {
        unawaited(_fail(FdErrorCode.PROTO_BAD_FRAME));
        return;
      }
      _onHandshakeText(raw);
      return;
    }
    if (raw is Uint8List) {
      _pending.add(raw);
      if (_handshakeDone) unawaited(_drain());
      return;
    }
    unawaited(_fail(FdErrorCode.PROTO_BAD_FRAME));
  }

  void _onHandshakeText(String text) {
    final Map<String, dynamic> json;
    try {
      json = decodeJsonObject(text);
    } on FdError {
      unawaited(_fail(FdErrorCode.PROTO_BAD_FRAME));
      return;
    }
    final type = json['type'];
    try {
      if (type == 'hello' && !_isClient) {
        final hello = Hello(
          v: _readInt(json, 'v'),
          e: _readKey(json, 'e'),
          s: _readKey(json, 's'),
        );
        if (!_hello.isCompleted) _hello.complete(hello);
        return;
      }
      if (type == 'hello_ack' && _isClient) {
        final ack = HelloAck(v: _readInt(json, 'v'), e: _readKey(json, 'e'));
        if (!_helloAck.isCompleted) _helloAck.complete(ack);
        return;
      }
      if (type == 'hello_err' && _isClient) {
        final code = fdErrorCodeFromName(json['code'] as String?);
        if (!_helloAck.isCompleted) {
          _helloAck.complete(HelloErr(code: code ?? FdErrorCode.PROTO_BAD_FRAME));
        }
        return;
      }
    } on Object {
      unawaited(_fail(FdErrorCode.PROTO_BAD_FRAME));
      return;
    }
    unawaited(_fail(FdErrorCode.PROTO_BAD_FRAME));
  }

  static int _readInt(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! int) throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
    return value;
  }

  static Uint8List _readKey(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String) throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
    final bytes = b64urlDecodeSafe(value);
    if (bytes == null || bytes.length != 32) {
      throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
    }
    return bytes;
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    try {
      while (_pending.isNotEmpty && !_closing) {
        final frame = _pending.removeFirst();
        await _handleBinary(frame);
      }
    } finally {
      _draining = false;
      final waiter = _drainDone;
      _drainDone = null;
      if (waiter != null && !waiter.isCompleted) waiter.complete();
    }
  }

  /// §5.2: the `error` sent before a close decides the code, so let frames the
  /// transport already handed over finish decoding before the close is read.
  Future<void> _finishPendingFrames() async {
    // A transport may report done before its buffered frames reach us.
    await Future<void>.delayed(Duration.zero);
    while (_draining || (_pending.isNotEmpty && !_closing)) {
      if (_draining) {
        await (_drainDone ??= Completer<void>()).future;
      } else {
        await _drain();
      }
    }
  }

  Future<void> _handleBinary(Uint8List frame) async {
    if (frame.length > _maxMessageBytes) {
      await _fail(FdErrorCode.PROTO_BAD_FRAME);
      return;
    }
    final cipher = _inCipher;
    if (cipher == null) return;
    final plain = await cipher.open(frame);
    if (plain == null) {
      await _fail(
        _authenticated ? FdErrorCode.PROTO_BAD_FRAME : FdErrorCode.AUTH_KEY_MISMATCH,
      );
      return;
    }
    _lastFrameAt = DateTime.now();

    final Message message;
    try {
      message = decodeMessageFrame(plain);
    } on FdError {
      await _fail(FdErrorCode.PROTO_BAD_FRAME);
      return;
    }

    if (message is Ping) {
      unawaited(send(Pong(ts: message.ts)).catchError((_) {}));
      return;
    }
    if (message is Pong) return;
    if (message is ErrorMsg) _lastError = message.code;
    if (message is Bye) {
      _emit(message);
      await _closeWith(4000, null);
      return;
    }
    _emit(message);
  }

  Future<void> send(Message message) {
    final cipher = _outCipher;
    if (cipher == null || _closing || _closed.isCompleted) {
      return Future<void>.error(const FdError(FdErrorCode.CONN_LOST));
    }
    final result = _sendChain.then((_) async {
      final frame = encodeMessageFrame(message);
      final sealed = await cipher.seal(frame);
      _transport.sendBinary(sealed);
    });
    _sendChain = result.catchError((Object _) {});
    return result;
  }

  Future<void> close({int code = 4000, String? reason}) =>
      _closeWith(code, null);

  Future<void> _fail(FdErrorCode code) async {
    final closeCode = code == FdErrorCode.AUTH_KEY_MISMATCH ? 4001 : 4002;
    if (code == FdErrorCode.PROTO_BAD_FRAME && _handshakeDone) {
      try {
        await send(ErrorMsg(code: code));
      } catch (_) {}
    }
    await _closeWith(closeCode, code);
  }

  Future<void> _closeWith(int code, FdErrorCode? error) async {
    if (_closing) return;
    _closing = true;
    _initiated = true;
    _initiatedError = error == null ? null : FdError(error);
    try {
      // A dead peer blocks the socket close while it drains the send buffer;
      // cap it so CONN_LOST still lands on the 15 s watchdog (§6.6).
      await _transport.close(code).timeout(const Duration(milliseconds: 300));
    } catch (_) {}
    _onTransportDone();
  }

  void _onTransportDone() {
    if (_closed.isCompleted || _finishing) return;
    _finishing = true;
    unawaited(_finish());
  }

  Future<void> _finish() async {
    _stopTimers();
    if (!_initiated) await _finishPendingFrames();
    _subscription.cancel();
    final FdError? error;
    if (_initiated) {
      error = _initiatedError;
    } else {
      error = _mapCloseCode(_transport.closeCode);
    }
    _closeError = error;
    if (!_messages.isClosed) _messages.close();
    _closed.complete(error);
    if (!_helloAck.isCompleted) {
      _helloAck.completeError(error ?? const FdError(FdErrorCode.CONN_LOST));
    }
    if (!_hello.isCompleted) {
      _hello.completeError(error ?? const FdError(FdErrorCode.CONN_LOST));
    }
  }

  FdError? _mapCloseCode(int? code) {
    switch (code) {
      case 1000:
      case 4000:
        return null;
      case 4001:
        return FdError(_lastError ?? FdErrorCode.AUTH_KEY_MISMATCH);
      case 4002:
        return FdError(_lastError ?? FdErrorCode.PROTO_BAD_FRAME);
      case 4003:
        return const FdError(FdErrorCode.SESSION_BUSY);
      case 4004:
        return const FdError(FdErrorCode.AUTH_REVOKED);
      case 4005:
        return null;
      default:
        return const FdError(FdErrorCode.CONN_LOST);
    }
  }

  void _stopTimers() {
    _pingTimer?.cancel();
    _watchdog?.cancel();
    _pingTimer = null;
    _watchdog = null;
  }
}
