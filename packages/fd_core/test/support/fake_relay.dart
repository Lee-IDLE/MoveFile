// Fake relay for §18 tests. Implements §18.3.2 and §18.3.3 from the spec only.
// Not product code. Does not read relay/src.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const int kRelayMaxMessageBytes = 1048576;
final RegExp kRoomIdPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');
const String _wsMagic = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';

String relayAcceptFor(String key) =>
    base64Encode(sha1.convert(utf8.encode('$key$_wsMagic')).bytes);

class RelayUpgradeCapture {
  RelayUpgradeCapture(this.method, this.uri, this.headers);

  final String method;
  final Uri uri;
  final Map<String, String> headers;

  String? operator [](String name) {
    final want = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == want) return entry.value;
    }
    return null;
  }
}

class _Sock {
  _Sock(this.ws, this.raw, this.role);

  final WebSocket ws;
  final Socket raw;
  final String role;
  bool retired = false;
  bool closeHandled = false;
}

class _Room {
  _Sock? host;
  _Sock? guest;

  _Sock? of(String role) => role == 'host' ? host : guest;

  void set(String role, _Sock? sock) {
    if (role == 'host') {
      host = sock;
    } else {
      guest = sock;
    }
  }

  _Sock? peerOf(String role) {
    final other = role == 'host' ? guest : host;
    if (other == null || other.retired) return null;
    return other;
  }
}

/// Dart loopback stand-in for the Worker + Room (§18.3.2, §18.3.3).
class FakeRelay {
  FakeRelay._(this.server);

  final HttpServer server;

  /// When set, `/v1/room/...` upgrade attempts return this status instead.
  int? forcedStatus;

  /// `x-fd-error` value. Ignored when [omitErrorHeader] is true.
  String? forcedError;
  bool omitErrorHeader = false;

  /// 101, but never send `{"relay":"ready"}`.
  bool stallReady = false;

  /// 101 with a wrong `Sec-WebSocket-Accept`.
  bool corruptAccept = false;

  /// Do not forward messages that originate from these roles.
  final Set<String> dropFrom = <String>{};

  final List<RelayUpgradeCapture> upgrades = <RelayUpgradeCapture>[];
  final Map<String, _Room> _rooms = <String, _Room>{};

  /// Close code the relay side saw from `<roomId>:<role>`, for link tests.
  /// Observation only: it does not change how the fake relay routes or closes.
  final Map<String, int?> closeCodes = <String, int?>{};

  List<String> get roomIds => _rooms.keys.toList();
  int socketsIn(String roomId) {
    final room = _rooms[roomId];
    if (room == null) return -1;
    return (room.host == null ? 0 : 1) + (room.guest == null ? 0 : 1);
  }

  int get port => server.port;
  Uri get wsBase => Uri.parse('ws://127.0.0.1:$port');
  Uri get httpBase => Uri.parse('http://127.0.0.1:$port');

  static Future<FakeRelay> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final relay = FakeRelay._(server);
    server.listen(relay._onRequest);
    return relay;
  }

  _Room _room(String id) => _rooms.putIfAbsent(id, _Room.new);

  Future<void> _onRequest(HttpRequest request) async {
    final path = request.uri.path;
    if (request.method == 'GET' && path == '/v1/health') {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.text;
      request.response.write('ok');
      await request.response.close();
      return;
    }
    final roomMatch = RegExp(r'^/v1/room/([^/]+)$').firstMatch(path);
    if (request.method != 'GET' || roomMatch == null) {
      await _empty(request, 404);
      return;
    }
    final roomId = roomMatch.group(1)!;
    final role = request.uri.queryParameters['role'];
    if (!kRoomIdPattern.hasMatch(roomId) || (role != 'host' && role != 'guest')) {
      await _empty(request, 400);
      return;
    }
    final acceptedRole = role!;
    final upgrade = request.headers.value(HttpHeaders.upgradeHeader);
    if (upgrade == null || upgrade.toLowerCase() != 'websocket') {
      await _empty(request, 426);
      return;
    }
    upgrades.add(RelayUpgradeCapture(
      request.method,
      request.requestedUri,
      {
        for (final name in _headerNames)
          name: request.headers.value(name) ?? '',
      },
    ));
    if (forcedStatus != null) {
      if (!omitErrorHeader && forcedError != null) {
        request.response.headers.set('x-fd-error', forcedError!);
      }
      await _empty(request, forcedStatus!);
      return;
    }
    final key = request.headers.value('sec-websocket-key');
    if (key == null || key.isEmpty) {
      await _empty(request, 426);
      return;
    }
    final accept = corruptAccept ? 'not-the-accept-value' : relayAcceptFor(key);
    request.response.statusCode = 101;
    request.response.headers
      ..set(HttpHeaders.connectionHeader, 'Upgrade')
      ..set(HttpHeaders.upgradeHeader, 'websocket')
      ..set('Sec-WebSocket-Accept', accept);
    final raw = await request.response.detachSocket();
    if (corruptAccept) {
      raw.destroy();
      return;
    }
    final ws = WebSocket.fromUpgradedSocket(
      raw,
      serverSide: true,
      compression: CompressionOptions.compressionOff,
    );
    _adopt(roomId, acceptedRole, ws, raw);
  }

  static const _headerNames = [
    'connection',
    'upgrade',
    'sec-websocket-version',
    'sec-websocket-key',
    'sec-websocket-extensions',
    'sec-websocket-protocol',
  ];

  Future<void> _empty(HttpRequest request, int status) async {
    request.response.statusCode = status;
    request.response.contentLength = 0;
    await request.response.close();
  }

  void _adopt(String roomId, String role, WebSocket ws, Socket raw) {
    final room = _room(roomId);
    final previous = room.of(role);
    if (previous != null && !previous.retired) {
      _retire(previous, 4101, 'replaced');
      final otherRole = role == 'host' ? 'guest' : 'host';
      final other = room.of(otherRole);
      if (other != null && !other.retired) {
        _retire(other, 4102, 'peer replaced');
      }
    }
    final sock = _Sock(ws, raw, role);
    room.set(role, sock);
    final peerAlive = room.peerOf(role) != null;
    if (!stallReady) {
      ws.add(jsonEncode({'relay': 'ready', 'peer': peerAlive}));
      final peer = room.peerOf(role);
      if (peer != null) {
        peer.ws.add(jsonEncode({'relay': 'peer_joined'}));
      }
    }
    ws.listen(
      (event) => _onMessage(room, sock, event),
      onError: (_) => _onGone(room, sock, 4104, 'peer gone'),
      onDone: () {
        closeCodes['$roomId:${sock.role}'] = ws.closeCode;
        _onGone(
          room,
          sock,
          _propagateCode(ws.closeCode),
          _propagateReason(ws),
        );
      },
      cancelOnError: false,
    );
  }

  int _propagateCode(int? code) {
    if (code == 1000 || (code != null && code >= 4000 && code <= 4005)) {
      return code!;
    }
    return 4104;
  }

  String _propagateReason(WebSocket ws) {
    final code = ws.closeCode;
    if (code == 1000 || (code != null && code >= 4000 && code <= 4005)) {
      return ws.closeReason ?? '';
    }
    return 'peer gone';
  }

  void _retire(_Sock sock, int code, String reason) {
    sock.retired = true;
    sock.closeHandled = true;
    unawaited(_safeClose(sock.ws, code, reason));
  }

  void _onMessage(_Room room, _Sock sock, dynamic event) {
    if (sock.retired) return;
    final int size;
    final bool text;
    if (event is String) {
      text = true;
      size = utf8.encode(event).length;
    } else if (event is List<int>) {
      text = false;
      size = event.length;
    } else {
      return;
    }
    if (size > kRelayMaxMessageBytes) {
      _onGone(room, sock, 1009, 'message too big', self: true);
      return;
    }
    if (dropFrom.contains(sock.role)) return;
    final peer = room.peerOf(sock.role);
    if (peer == null) {
      _onGone(room, sock, 4103, 'no peer', self: true);
      return;
    }
    if (text) {
      peer.ws.add(event as String);
    } else {
      peer.ws.add(Uint8List.fromList(event as List<int>));
    }
  }

  void _onGone(
    _Room room,
    _Sock sock,
    int code,
    String reason, {
    bool self = false,
  }) {
    if (sock.closeHandled) return;
    sock.closeHandled = true;
    if (self) {
      unawaited(_safeClose(sock.ws, code, reason));
      return;
    }
    if (sock.retired) return;
    final peer = room.peerOf(sock.role);
    if (peer == null || peer.closeHandled || peer.retired) return;
    peer.closeHandled = true;
    unawaited(_safeClose(peer.ws, code, reason));
  }

  Future<void> _safeClose(WebSocket ws, int code, String reason) async {
    try {
      await ws.close(code, reason);
    } catch (_) {}
  }

  /// Close one live role from the relay side so that client observes [code].
  /// Marks the socket handled so the close is not propagated to the other role.
  void closeRole(String roomId, String role, int code, [String reason = 'injected']) {
    final sock = _rooms[roomId]?.of(role);
    if (sock == null || sock.retired || sock.closeHandled) return;
    sock.closeHandled = true;
    unawaited(_safeClose(sock.ws, code, reason));
  }

  /// Abort the TCP socket so the peer sees a code-less close (1006 → 4104).
  void abort(String roomId, String role) {
    final room = _rooms[roomId];
    final sock = room?.of(role);
    if (room == null || sock == null) return;
    _onGone(room, sock, 4104, 'peer gone');
  }

  Future<void> close() async {
    for (final room in _rooms.values) {
      for (final sock in [room.host, room.guest]) {
        if (sock == null) continue;
        try {
          await sock.ws.close(1000);
        } catch (_) {}
      }
    }
    await server.close(force: true);
  }
}
