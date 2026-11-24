import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../common/trusted_store.dart';

/// §18.5.2: which kind of room the accepted session belongs to.
enum RoomKind { trusted, pair }

enum RoomLinkState { connecting, waiting, inSession, offline, quota }

typedef RelayConnectFn = Future<RelayTransport> Function({
  required Uri baseUrl,
  required String roomId,
  required RelayRole role,
  Duration timeout,
});

typedef RelaySessionHandler = Future<void> Function(
  RoomLink link,
  RelayTransport transport,
  RoomKind kind,
);

/// §18.5.1: one room link. The hub keeps it until it is removed or revoked.
class RoomLink {
  RoomLink({
    required this.kind,
    required this.roomId,
    this.deviceId,
    this.delay,
  });

  final RoomKind kind;
  final String? deviceId;
  final Future<void> Function(Duration)? delay;
  String roomId;

  RoomLinkState state = RoomLinkState.connecting;
  DateTime stateSince = DateTime.now();
  bool removed = false;
  bool retireAfterSession = false;
  bool rateLimited = false;
  RelayTransport? transport;

  int generation = 0;
  bool running = false;
  int retryIndex = 0;
  final List<DateTime> replacedAt = [];
  Completer<void>? _wake;

  void wake() {
    final wake = _wake;
    _wake = null;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  Future<void> sleep(Duration duration) async {
    final completer = Completer<void>();
    _wake = completer;
    final timer = delay?.call(duration) ?? Future<void>.delayed(duration);
    await Future.any<void>([timer, completer.future]);
    _wake = null;
  }

  bool get isIdle => state == RoomLinkState.connecting || state == RoomLinkState.offline;
}

/// §18.5.1: keeps one relay socket per trusted device and per QR token.
class RelayHub extends ChangeNotifier {
  RelayHub({
    required this.identity,
    required this.baseUrl,
    required this.trusted,
    required this.onSession,
    this.connect,
    this.delay,
    this.maxConcurrentConnects = 4,
    this.networkChanges,
  }) {
    _networkSubscription = networkChanges?.listen((_) => onNetworkChanged());
  }

  final Identity identity;
  final Uri baseUrl;
  final TrustedDeviceStore trusted;
  final RelaySessionHandler onSession;
  final RelayConnectFn? connect;
  final Future<void> Function(Duration)? delay;
  final int maxConcurrentConnects;
  final Stream<void>? networkChanges;
  StreamSubscription<void>? _networkSubscription;

  final Map<String, RoomLink> _trusted = {};
  final List<RoomLink> _pairs = [];
  int _connecting = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  bool _disposed = false;

  Iterable<RoomLink> get trustedLinks => _trusted.values;

  /// The newest QR link; W1's phone card follows this one.
  RoomLink? get pairLink {
    for (var i = _pairs.length - 1; i >= 0; i--) {
      if (!_pairs[i].removed) return _pairs[i];
    }
    return null;
  }

  Future<void> start() async {
    await syncTrusted();
  }

  /// Adds links for new trusted devices and drops removed ones.
  Future<void> syncTrusted() async {
    final keep = <String>{};
    for (final device in trusted.devices) {
      keep.add(device.deviceId);
      if (_trusted.containsKey(device.deviceId)) continue;
      final key = b64urlDecodeSafe(device.publicKey);
      if (key == null || key.length != 32) continue;
      final roomId = await trustedRoomIdOf(identity, key);
      if (_disposed) return;
      final link = RoomLink(
        kind: RoomKind.trusted,
        deviceId: device.deviceId,
        roomId: roomId,
        delay: delay,
      );
      _trusted[device.deviceId] = link;
      _kick(link);
      FdLog.info('relay', 'relay_connect', {
        'role': 'host',
        'kind': 'trusted',
      });
    }
    for (final deviceId in _trusted.keys.toList()) {
      if (!keep.contains(deviceId)) _remove(_trusted[deviceId]!);
    }
  }

  /// §18.5.1: a new QR token gets its own link. The previous one keeps a
  /// running session, then goes away without reconnecting.
  Future<void> setPairToken(Uint8List? token) async {
    for (final link in _pairs.toList()) {
      if (link.state == RoomLinkState.inSession) {
        link.retireAfterSession = true;
      } else {
        _remove(link);
      }
    }
    _pairs.removeWhere((link) => link.removed);
    if (token == null || _disposed) return;
    final roomId = await pairRoomId(token);
    if (_disposed) return;
    final link = RoomLink(kind: RoomKind.pair, roomId: roomId, delay: delay);
    _pairs.add(link);
    _kick(link);
    FdLog.info('relay', 'relay_connect', {'role': 'host', 'kind': 'pair'});
  }

  void revoke(String deviceId, {bool closeSocket = true}) {
    final link = _trusted[deviceId];
    if (link != null) _remove(link, closeSocket: closeSocket);
  }

  void _remove(RoomLink link, {bool closeSocket = true}) {
    link.removed = true;
    link.generation++;
    link.wake();
    if (closeSocket) unawaited(link.transport?.close(1000));
    link.transport = null;
    if (link.deviceId != null) _trusted.remove(link.deviceId);
    _pairs.remove(link);
    notifyListeners();
  }

  void onNetworkChanged() {
    for (final link in [..._trusted.values, ..._pairs]) {
      if (link.removed || link.state == RoomLinkState.inSession) continue;
      link.generation++;
      link.wake();
      unawaited(link.transport?.close(1000));
      link.transport = null;
      if (!link.running) _kick(link);
    }
  }

  void _kick(RoomLink link) {
    if (link.removed) return;
    link.generation++;
    link.wake();
    if (!link.running) unawaited(_run(link));
  }

  Future<void> _run(RoomLink link) async {
    link.running = true;
    try {
      while (!link.removed) {
        final generation = link.generation;
        link.rateLimited = false;
        await _setState(link, RoomLinkState.connecting);
        await _acquire();
        RelayTransport transport;
        try {
          transport = await _connectRoom(link);
        } on FdError catch (error) {
          _release();
          if (link.removed || generation != link.generation) continue;
          await _handleFailure(link, error);
          continue;
        } catch (_) {
          _release();
          if (link.removed || generation != link.generation) continue;
          await _handleFailure(link, const FdError(FdErrorCode.RELAY_UNAVAILABLE));
          continue;
        }
        _release();
        if (link.removed || generation != link.generation) {
          await transport.close(1000);
          continue;
        }
        link.retryIndex = 0;
        link.transport = transport;
        FdLog.info('relay', 'relay_ready', {'peer': transport.peerPresent});
        await _setState(link, RoomLinkState.waiting);

        final start = await _waitForPeer(transport);
        if (link.removed) {
          await transport.close(1000);
          break;
        }
        if (generation != link.generation) {
          await transport.close(1000);
          continue;
        }
        if (start) {
          FdLog.info('relay', 'relay_peer_joined', {});
          await _setState(link, RoomLinkState.inSession);
          try {
            await onSession(link, transport, link.kind);
          } catch (_) {}
          await transport.close(1000);
          link.transport = null;
          if (link.removed) break;
          if (link.retireAfterSession) {
            _remove(link);
            break;
          }
          await link.sleep(
            transport.closeCode == 4102
                ? Duration.zero
                : const Duration(seconds: 1),
          );
          continue;
        }

        await transport.close(1000);
        link.transport = null;
        final code = transport.closeCode;
        if (code == 4101) {
          if (!_registerReplaced(link)) {
            await _setState(link, RoomLinkState.connecting);
            await link.sleep(const Duration(seconds: 60));
          }
        }
      }
    } finally {
      link.running = false;
    }
  }

  Future<RelayTransport> _connectRoom(RoomLink link) {
    final fn = connect ?? connectRelay;
    return fn(
      baseUrl: baseUrl,
      roomId: link.roomId,
      role: RelayRole.host,
      timeout: const Duration(seconds: 10),
    );
  }

  /// True when the link may reconnect right away.
  bool _registerReplaced(RoomLink link) {
    final now = DateTime.now();
    link.replacedAt.removeWhere((at) => now.difference(at) > const Duration(minutes: 1));
    link.replacedAt.add(now);
    return link.replacedAt.length <= 5;
  }

  Future<bool> _waitForPeer(RelayTransport transport) async {
    if (transport.peerPresent) return true;
    final joined = Completer<bool>();
    final subscription = transport.events.listen((event) {
      if (event is RelayPeerJoined && !joined.isCompleted) joined.complete(true);
    });
    final result = await Future.any<bool>([
      joined.future,
      transport.done.then((_) => false),
    ]);
    await subscription.cancel();
    return result;
  }

  Future<void> _handleFailure(RoomLink link, FdError error) async {
    switch (error.code) {
      case FdErrorCode.RELAY_QUOTA:
        FdLog.warn('relay', 'relay_fail', {'stage': 'http', 'code': 'quota'});
        await _setState(link, RoomLinkState.quota);
        await link.sleep(_untilQuotaRetry());
      case FdErrorCode.NET_NO_INTERNET:
      case FdErrorCode.RELAY_UNAVAILABLE:
        link.rateLimited = error.message == 'rate_limited';
        await _setState(link, RoomLinkState.offline);
        link.retryIndex++;
        await link.sleep(_retryDelay(link.retryIndex));
      default:
        await _setState(link, RoomLinkState.offline);
        await link.sleep(const Duration(seconds: 60));
    }
  }

  Duration _retryDelay(int index) {
    const delays = [2, 4, 8, 16, 32, 60];
    return Duration(seconds: delays[index.clamp(1, delays.length) - 1]);
  }

  /// §18.5.1: next 00:00 UTC + 1 min, or one hour, whichever is sooner.
  Duration _untilQuotaRetry() {
    final now = DateTime.now().toUtc();
    final midnight = DateTime.utc(now.year, now.month, now.day + 1)
        .add(const Duration(minutes: 1));
    final hour = now.add(const Duration(hours: 1));
    final target = midnight.isBefore(hour) ? midnight : hour;
    return target.difference(now);
  }

  Future<void> _setState(RoomLink link, RoomLinkState state) async {
    if (link.state != state) {
      link.state = state;
      link.stateSince = DateTime.now();
      FdLog.info('relay', 'relay_link', {'state': state.name});
      notifyListeners();
    }
  }

  Future<void> _acquire() async {
    if (_connecting < maxConcurrentConnects) {
      _connecting++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
      return;
    }
    if (_connecting > 0) _connecting--;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _networkSubscription?.cancel();
    for (final link in [..._trusted.values, ..._pairs]) {
      link.removed = true;
      link.generation++;
      link.wake();
      unawaited(link.transport?.close(1000));
    }
    _trusted.clear();
    _pairs.clear();
    super.dispose();
  }
}
