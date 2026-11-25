import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../common/crash_capture.dart';
import '../common/relay_config.dart';
import '../common/settings_store.dart';
import '../common/trusted_store.dart';
import 'net_candidates.dart';
import 'relay_hub.dart';

enum ServerState { starting, listening, connected, transferring, error }

/// §18.5.4: result of the W2 approval window.
enum PairDecision { allow, reject, timeout, cancelled }

class PairRequest {
  const PairRequest({
    required this.deviceName,
    required this.confirmCode,
    required this.timeout,
  });

  final String deviceName;
  final String confirmCode;
  final Duration timeout;
}

typedef PairApproval = Future<PairDecision> Function(PairRequest request);

class ServerController extends ChangeNotifier {
  ServerController({
    required this.identity,
    required this.settings,
    required this.trusted,
    this.hostCandidates = netCandidates,
    this.defaultReceiveDir,
    this.pairApprovalTimeout = const Duration(seconds: 30),
    this.askApproval,
    this.relayHub,
    this.relayBaseUrl = kRelayBaseUrl,
    this.relayConnect,
    Zone? zone,
  }) : _zone = zone ?? Zone.current;

  final Identity identity;
  final WindowsSettingsStore settings;
  final TrustedDeviceStore trusted;
  final Future<List<String>> Function() hostCandidates;

  /// §18.5.5: revoke closes a socket after the tap. That work must not inherit
  /// the caller's zone — a widget test's fake-async zone never runs the io
  /// timers, so the close would strand. Production passes the app zone.
  final Zone _zone;

  /// §17.10: injectable default receive folder; null = the §17.4 value.
  final String? Function()? defaultReceiveDir;

  /// §18.16-7: W2 wait time and the approval source (default = the window).
  final Duration pairApprovalTimeout;
  final PairApproval? askApproval;

  /// §18.14: relay address and connect function injection points.
  final String relayBaseUrl;
  final RelayConnectFn? relayConnect;
  final Sender sender = Sender();

  /// §18.5.1: null when the relay is disabled (§18.3.4).
  RelayHub? relayHub;
  bool get relayOn => relayBaseUrl.isNotEmpty && relayHub != null;

  ServerState state = ServerState.starting;
  FdErrorCode? bindError;
  bool netNoLan = false;
  FdErrorCode? bannerCode;
  int port = 0;
  List<String> hosts = const [];
  Uint8List? token;
  DateTime tokenExpiry = DateTime.now();
  PairUri? pairUri;
  String? connectedName;
  String? connectedDeviceId;
  TransferProgress? progress;
  TransferResult? lastResult;
  String? lastResultNote;

  /// §17.7: set while a transfer runs, for the direction badge.
  TransferDirection? direction;

  /// §17.4: shown for 10 s when [변경] picks an unusable folder.
  String? receiveDirError;
  String deviceId = '';
  Uint8List publicKey = Uint8List(0);

  HttpServer? _http;
  SecureSession? _session;
  String? _sessionDeviceId;
  int _pending = 0;
  Timer? _tick;
  Timer? _hostsTimer;
  Timer? _bannerTimer;
  Timer? _receiveDirErrorTimer;
  DateTime? _transferStart;
  bool _disposed = false;
  Receiver? _receiver;
  bool _reverseActive = false;
  bool _cancelRequested = false;
  String? _supportReceiveDir;

  /// §18.5.2: path of the active session; null when not connected.
  ConnRoute? sessionRoute;

  /// §18.16-3: shown for 10 s after a v1 peer tried to connect.
  bool versionBannerVisible = false;
  Timer? _versionTimer;

  /// §18.5.4: W2 state while a remote pairing request waits for approval.
  PairRequest? pendingApproval;
  int _approvalSeconds = 0;
  Timer? _approvalTick;
  Completer<PairDecision>? _approvalCompleter;
  SecureSession? _approvalSession;
  bool _approvalPending = false;
  final Map<SecureSession, Timer> _authTimers = {};

  /// §18.5.4-5 / 디자인 §8.1: the displayed countdown is the timeout. Reaching
  /// 0 — from the ticker or any other writer — ends the approval the same way.
  int get approvalSeconds => _approvalSeconds;
  set approvalSeconds(int value) {
    _approvalSeconds = value < 0 ? 0 : value;
    if (_approvalSeconds == 0 && pendingApproval != null) {
      _finishApproval(PairDecision.timeout);
      return;
    }
    notifyListeners();
  }

  bool get qrVisible => pairUri != null && !netNoLan && bindError == null;

  bool get canChangeFolder =>
      state != ServerState.transferring && sender.state != ShareState.scanning;

  bool get firewallBannerVisible => !settings.firewallBannerDismissed;

  /// §17.4: configured folder, else `%USERPROFILE%\Downloads\FolderDownload`.
  String get receiveDir {
    final configured = settings.receiveDir;
    if (configured != null && configured.isNotEmpty) return configured;
    final custom = defaultReceiveDir;
    if (custom != null) return custom() ?? 'received';
    final home = Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      return '$home${Platform.pathSeparator}Downloads'
          '${Platform.pathSeparator}FolderDownload';
    }
    return _supportReceiveDir ?? 'received';
  }

  bool get receiving => _receiver != null;

  /// §18.5.6: per-device relay link state for the trusted card.
  RoomLink? roomLinkFor(String deviceId) {
    final hub = relayHub;
    if (hub == null) return null;
    for (final link in hub.trustedLinks) {
      if (link.deviceId == deviceId) return link;
    }
    return null;
  }

  RoomLink? get pairLink => relayHub?.pairLink;

  bool get canChangeReceiveDir => state != ServerState.transferring;

  bool _crashBannerDismissed = false;

  /// §16.2: 지난 실행의 비정상 종료 배너. 닫거나 E1을 열면 이번 실행 동안 숨긴다.
  bool get crashBannerVisible => hadCrashLastRun && !_crashBannerDismissed;

  void dismissCrashBanner() {
    if (_crashBannerDismissed) return;
    _crashBannerDismissed = true;
    notifyListeners();
  }

  Duration get tokenRemaining {
    final remaining = tokenExpiry.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  Future<void> start() async {
    await settings.load();
    await trusted.load();
    deviceId = await identity.deviceId();
    publicKey = await identity.publicKey();
    await refreshHosts();
    if (relayBaseUrl.isNotEmpty && relayHub == null) {
      relayHub = RelayHub(
        identity: identity,
        baseUrl: Uri.parse(relayBaseUrl),
        trusted: trusted,
        connect: relayConnect,
        onSession: (link, transport, kind) => _acceptTransport(
          transport,
          route: ConnRoute.relay,
          room: kind,
          roomDeviceId: link.deviceId,
        ),
      );
    }
    if (relayHub != null) {
      relayHub!.addListener(notifyListeners);
      await relayHub!.start();
    }
    await _bind();
    sender.onChanged = () {
      _syncState();
      notifyListeners();
    };
    sender.onShareInfo = (_) => notifyListeners();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    _hostsTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => refreshHosts(),
    );
    final last = settings.lastSharePath;
    if (last != null && Directory(last).existsSync()) {
      await sender.setSource(LocalFileSource(last));
    }
    notifyListeners();
  }

  Future<void> _bind() async {
    for (final candidate in const [
      47823,
      47824,
      47825,
      47826,
      47827,
      47828,
      47829,
    ]) {
      try {
        _http = await HttpServer.bind(InternetAddress.anyIPv4, candidate);
        port = candidate;
        break;
      } catch (_) {
        continue;
      }
    }
    if (_http == null) {
      state = ServerState.error;
      bindError = FdErrorCode.SERVER_BIND_FAILED;
      return;
    }
    _http!.listen(_handleRequest);
    state = ServerState.listening;
    _newToken();
    FdLog.info('server', 'server_listen', {
      'port': port,
      'hosts': hosts.join(','),
    });
  }

  Future<void> _handleRequest(HttpRequest request) async {
    if (request.uri.path != '/fd') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    if (_pending >= 4) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
      return;
    }
    _pending++;
    WebSocket? socket;
    try {
      final remote = request.connectionInfo?.remoteAddress.address ?? '';
      socket = await WebSocketTransformer.upgrade(request);
      FdLog.info('server', 'conn_open', {'remote': remote});
      await _acceptTransport(WsTransport(socket), route: ConnRoute.lan);
    } catch (e) {
      _pending--;
      FdLog.warn('server', 'conn_fail', {'msg': '$e'});
      try {
        await socket?.close();
      } catch (_) {}
    }
  }

  /// §18.5.2: LAN and relay share everything after the upgrade.
  Future<void> _acceptTransport(
    Transport transport, {
    required ConnRoute route,
    RoomKind? room,
    String? roomDeviceId,
  }) async {
    final counted = route == ConnRoute.lan;
    final SecureSession session;
    try {
      session = await SecureSession.accept(
        transport: transport,
        identity: identity,
      ).timeout(const Duration(seconds: 10));
    } on FdError catch (error) {
      if (counted) _pending--;
      if (error.code == FdErrorCode.PROTO_VERSION) _showVersionBanner();
      FdLog.warn('server', 'conn_fail', {'code': error.code.name});
      try {
        await transport.close(4002);
      } catch (_) {}
      return;
    } catch (e) {
      if (counted) _pending--;
      FdLog.warn('server', 'conn_fail', {'msg': '$e'});
      try {
        await transport.close();
      } catch (_) {}
      return;
    }
    FdLog.info('session', 'hello', {'v': kProtocolVersion});
    final authTimer = Timer(const Duration(seconds: 10), () {
      if (!identical(_session, session)) session.close(code: 4001);
    });
    _authTimers[session] = authTimer;
    final subscription = session.messages.listen(
      (message) => _onSessionMessage(
        session,
        message,
        room: room,
        roomDeviceId: roomDeviceId,
        route: route,
      ),
    );
    session.closed.then((error) {
      subscription.cancel();
      _authTimers.remove(session)?.cancel();
      if (counted) _pending--;
      _onSessionClosed(session, error);
    });
    // §18.5.1: the hub keeps the link `inSession` until the session ends.
    if (route == ConnRoute.relay) await session.closed;
  }

  Future<void> _onSessionMessage(
    SecureSession session,
    Message message, {
    RoomKind? room,
    String? roomDeviceId,
    required ConnRoute route,
  }) async {
    if (message is AuthMsg) {
      await _handleAuth(
        session,
        message,
        room: room,
        roomDeviceId: roomDeviceId,
        route: route,
      );
      return;
    }
    if (message is SendOffer) {
      await _handleSendOffer(session, message);
      return;
    }
    if (message is CancelReq) {
      FdLog.info('transfer', 'cancel_req', {});
      _cancelRequested = true;
      _receiver?.cancel();
      return;
    }
    if (message is ErrorMsg) {
      // §17.2-1: the reverse Receiver owns A→W errors; otherwise just note it.
      if (_receiver != null) return;
      FdLog.warn('transfer', 'unexpected_error', {'code': message.code.name});
      return;
    }
    if (message is ProgressMsg) {
      progress = TransferProgress(
        totalFiles: message.totalFiles,
        totalBytes: message.totalBytes,
        doneFiles: message.doneFiles,
        skippedFiles: message.skippedFiles,
        failedFiles: message.failedFiles,
        processedBytes: message.doneBytes,
        currentPath: message.current,
        currentReceived: 0,
        bps: message.bps,
      );
      notifyListeners();
      return;
    }
    if (message is TransferBegin) {
      _transferStart = DateTime.now();
      direction = TransferDirection.pcToPhone;
      progress = null;
      lastResult = null;
      lastResultNote = null;
      if (identical(_session, session)) state = ServerState.transferring;
      notifyListeners();
      return;
    }
    if (message is TransferEnd) {
      final elapsed = _transferStart == null
          ? Duration.zero
          : DateTime.now().difference(_transferStart!);
      lastResult = TransferResult(
        outcome: message.result,
        ok: message.ok,
        skipped: message.skipped,
        failed: message.failed,
        totalBytes: progress?.totalBytes ?? 0,
        duration: elapsed,
        failures: message.failures,
        code: message.code,
      );
      lastResultNote = message.result == TransferOutcome.cancelled
          ? '휴대폰에서 전송을 취소했습니다'
          : null;
      FdLog.info('transfer', 'transfer_end', {
        'dir': 'pc_to_phone',
        'result': message.result.name,
        'ok': message.ok,
        'skipped': message.skipped,
        'failed': message.failed,
      });
      progress = null;
      if (identical(_session, session)) state = ServerState.connected;
      notifyListeners();
    }
  }

  Future<void> _handleAuth(
    SecureSession session,
    AuthMsg message, {
    RoomKind? room,
    String? roomDeviceId,
    required ConnRoute route,
  }) async {
    final peerPublicKey = session.peerStaticPublicKey;
    if (peerPublicKey == null) {
      await _reject(session, FdErrorCode.AUTH_KEY_MISMATCH, 4001);
      return;
    }
    final deviceId = Identity.deviceIdOf(peerPublicKey);
    final isPair = message.mode == 'pair';

    if (room == RoomKind.trusted) {
      // §18.5.2: the room itself names the device; resume only.
      if (isPair || roomDeviceId != deviceId) {
        await _reject(session, FdErrorCode.AUTH_UNKNOWN_DEVICE, 4001);
        return;
      }
    } else if (room == RoomKind.pair) {
      if (!isPair) {
        await _reject(session, FdErrorCode.AUTH_TOKEN_INVALID, 4001);
        return;
      }
      if (_approvalPending) {
        await _reject(session, FdErrorCode.AUTH_TOKEN_INVALID, 4001);
        return;
      }
      final presented = message.token;
      final currentToken = token;
      final valid = presented != null &&
          currentToken != null &&
          DateTime.now().isBefore(tokenExpiry) &&
          constantTimeEquals(presented, currentToken);
      if (!valid) {
        await _reject(session, FdErrorCode.AUTH_TOKEN_INVALID, 4001);
        return;
      }
      // §18.5.4-1.2: check the active session before showing a window.
      final active = _session;
      if (active != null && !active.isClosed && _sessionDeviceId != deviceId) {
        await _reject(session, FdErrorCode.SESSION_BUSY, 4003);
        return;
      }
      _approvalPending = true;
      _authTimers.remove(session)?.cancel();
      _approvalSession = session;
      FdLog.info('pair', 'pair_pending', {});
      try {
        await session.send(
          PairPending(timeoutSec: pairApprovalTimeout.inSeconds),
        );
      } on FdError {
        _clearApproval();
        return;
      }
      final request = PairRequest(
        deviceName: message.deviceName,
        confirmCode: confirmCode(session.transcriptHash),
        timeout: pairApprovalTimeout,
      );
      final decision = await _approval(request).timeout(
        pairApprovalTimeout,
        onTimeout: () {
          _finishApproval(PairDecision.timeout);
          return PairDecision.timeout;
        },
      );
      _clearApproval();
      if (session.isClosed || decision == PairDecision.cancelled) return;
      if (decision != PairDecision.allow) {
        _newToken();
        await _reject(
          session,
          decision == PairDecision.reject
              ? FdErrorCode.PAIR_REJECTED
              : FdErrorCode.PAIR_TIMEOUT,
          4001,
        );
        return;
      }
      // §18.5.4-3: the window may have taken 30 s; check §6.7 again.
      final current = _session;
      if (current != null && !current.isClosed && _sessionDeviceId != deviceId) {
        _newToken();
        await _reject(session, FdErrorCode.SESSION_BUSY, 4003);
        return;
      }
      _newToken();
    } else if (isPair) {
      // §18.16-12: the token is locked by an open remote approval, so a LAN
      // pair with it is rejected and the first window stays open.
      if (_approvalPending) {
        await _reject(session, FdErrorCode.AUTH_TOKEN_INVALID, 4001);
        return;
      }
      final presented = message.token;
      final currentToken = token;
      final valid = presented != null &&
          currentToken != null &&
          DateTime.now().isBefore(tokenExpiry) &&
          constantTimeEquals(presented, currentToken);
      if (!valid) {
        await _reject(session, FdErrorCode.AUTH_TOKEN_INVALID, 4001);
        return;
      }
      _newToken();
    } else if (trusted.find(deviceId) == null) {
      await _reject(session, FdErrorCode.AUTH_UNKNOWN_DEVICE, 4001);
      return;
    }

    final current = _session;
    if (current != null && !current.isClosed) {
      if (_sessionDeviceId == deviceId) {
        _session = session;
        _sessionDeviceId = deviceId;
        unawaited(current.close(code: 4005));
        FdLog.info('session', 'session_replace', {'peer': deviceId});
      } else {
        await _reject(session, FdErrorCode.SESSION_BUSY, 4003);
        return;
      }
    } else {
      _session = session;
      _sessionDeviceId = deviceId;
    }

    sessionRoute = route;
    session.markAuthenticated();
    connectedName = message.deviceName;
    connectedDeviceId = deviceId;
    state = ServerState.connected;
    sender.bind(session);
    // §16.4: 화면 상태는 파일 저장·전송 뒤로 밀지 않고 즉시 알린다.
    FdLog.info('session', 'auth_ok', {'peer': deviceId, 'mode': message.mode});
    FdLog.info('session', 'route', {'route': route.name});
    notifyListeners();

    final now = trustedNow();
    await trusted.upsert(
      TrustedDevice(
        deviceId: deviceId,
        name: message.deviceName,
        publicKey: b64urlEncode(peerPublicKey),
        pairedAt: now,
        lastSeenAt: now,
      ),
    );
    await relayHub?.syncTrusted();

    try {
      await session.send(
        AuthOk(
          deviceId: this.deviceId,
          deviceName: Platform.localHostname,
          hosts: hosts,
          port: port,
        ),
      );
    } on FdError {
      // The peer closed while we were authenticating; the session end is
      // already handled by _onSessionClosed.
      await session.close();
      return;
    }
    sender.emitShareInfo();
  }

  /// §18.5.4: default is the W2 window driven by [approvePairing]/[rejectPairing].
  Future<PairDecision> _approval(PairRequest request) {
    pendingApproval = request;
    _approvalSeconds = request.timeout.inSeconds;
    _approvalTick?.cancel();
    _approvalTick = Timer.periodic(const Duration(seconds: 1), (_) {
      approvalSeconds = _approvalSeconds > 0 ? _approvalSeconds - 1 : 0;
    });
    notifyListeners();
    // §18.16-7: the injection point replaces the window, not the pending state.
    final custom = askApproval;
    if (custom != null) return custom(request);
    final completer = Completer<PairDecision>();
    _approvalCompleter = completer;
    return completer.future;
  }

  void approvePairing() => _finishApproval(PairDecision.allow);

  void rejectPairing() => _finishApproval(PairDecision.reject);

  void _finishApproval(PairDecision decision) {
    final completer = _approvalCompleter;
    _approvalCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete(decision);
    FdLog.info('pair', 'pair_approval', {'result': decision.name});
    _clearApproval();
  }

  void _clearApproval() {
    _approvalCompleter = null;
    pendingApproval = null;
    _approvalSeconds = 0;
    _approvalTick?.cancel();
    _approvalTick = null;
    _approvalPending = false;
    _approvalSession = null;
    notifyListeners();
  }

  void _showVersionBanner() {
    versionBannerVisible = true;
    _versionTimer?.cancel();
    _versionTimer = Timer(const Duration(seconds: 10), () {
      versionBannerVisible = false;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> _reject(
    SecureSession session,
    FdErrorCode code,
    int closeCode,
  ) async {
    try {
      await session.send(ErrorMsg(code: code));
    } catch (_) {}
    await session.close(code: closeCode);
    FdLog.info('session', 'auth_fail', {'code': code.name});
  }

  /// §17.6: accept a phone → PC offer and run the receiving side.
  Future<void> _handleSendOffer(SecureSession session, SendOffer offer) async {
    if (!identical(_session, session)) return;
    FdLog.info('transfer', 'send_offer', {
      'kind': offer.kind.name,
      'files': offer.files,
      'bytes': offer.bytes,
    });
    if (state != ServerState.connected || _receiver != null || _reverseActive) {
      await _rejectOffer(FdErrorCode.RECV_BUSY);
      return;
    }
    _reverseActive = true;
    final dir = await _receiveDirForUse();
    if (!await _prepareReceiveDir(dir)) {
      _reverseActive = false;
      await _rejectOffer(FdErrorCode.RECV_DIR_UNAVAILABLE);
      return;
    }

    direction = TransferDirection.phoneToPc;
    state = ServerState.transferring;
    progress = null;
    lastResult = null;
    lastResultNote = null;
    _cancelRequested = false;
    _transferStart = DateTime.now();
    sender.blocked = true;
    notifyListeners();
    unawaited(WakelockPlus.enable().catchError((Object _) {}));
    FdLog.info('transfer', 'recv_begin', {
      'kind': offer.kind.name,
      'files': offer.files,
      'bytes': offer.bytes,
    });

    final info = ShareInfoMsg(
      shareId: offer.shareId,
      name: offer.kind == ShareKind.folder
          ? windowsSafeName(offer.name)
          : null,
      state: ShareState.ready,
      files: offer.files,
      dirs: offer.dirs,
      bytes: offer.bytes,
      excluded: offer.excluded,
      kind: offer.kind,
    );
    final receiver = Receiver(
      session: session,
      destStore: LocalDirDestStore(dir, markDownloaded: true),
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: info,
      cancelGraceCloses: false,
      onProgress: (value) {
        progress = value;
        notifyListeners();
      },
    );
    _receiver = receiver;
    try {
      final result = await receiver.run();
      final code = result.code == FdErrorCode.DEST_NO_PERMISSION
          ? FdErrorCode.RECV_DIR_UNAVAILABLE
          : result.code;
      lastResult = TransferResult(
        outcome: result.outcome,
        ok: result.ok,
        skipped: result.skipped,
        failed: result.failed,
        totalBytes: result.totalBytes,
        duration: result.duration,
        failures: result.failures,
        code: code,
      );
      lastResultNote = result.outcome == TransferOutcome.cancelled
          ? '휴대폰에서 전송을 취소했습니다'
          : null;
      FdLog.info('transfer', 'transfer_end', {
        'dir': 'phone_to_pc',
        'result': result.outcome.name,
        'ok': result.ok,
        'skipped': result.skipped,
        'failed': result.failed,
      });
      if (identical(_session, session) && !session.isClosed) {
        if (!receiver.begun) {
          await _sendReverseEnd(session, result, code);
        }
        state = ServerState.connected;
      }
    } finally {
      _receiver = null;
      _reverseActive = false;
      _cancelRequested = false;
      sender.blocked = false;
      progress = null;
      if (identical(_session, session)) {
        // Settle the state here so a late close handler cannot read it as a
        // forward transfer.
        state = session.isClosed
            ? ServerState.listening
            : ServerState.connected;
      }
      unawaited(WakelockPlus.disable().catchError((Object _) {}));
      notifyListeners();
    }
  }

  Future<void> _rejectOffer(FdErrorCode code) async {
    FdLog.info('transfer', 'send_reject', {'code': code.name});
    try {
      await _session?.send(ErrorMsg(code: code));
    } catch (_) {}
  }

  /// §17.6-4: the Receiver ended before `transfer_begin`; still answer.
  Future<void> _sendReverseEnd(
    SecureSession session,
    TransferResult result,
    FdErrorCode? code,
  ) async {
    try {
      await session.send(TransferEnd(
        result: result.outcome == TransferOutcome.cancelled
            ? TransferOutcome.cancelled
            : TransferOutcome.failed,
        ok: 0,
        skipped: 0,
        failed: 0,
        code: code,
      ));
    } catch (_) {}
  }

  /// §17.4: `getApplicationSupportDirectory()/received` when `USERPROFILE` is
  /// missing. Resolved on demand so `start()` never needs the path_provider
  /// channel (flutter_test has no implementation for it).
  Future<String> _receiveDirForUse() async {
    final needsFallback = defaultReceiveDir == null &&
        Platform.environment['USERPROFILE'] == null &&
        (settings.receiveDir?.isEmpty ?? true);
    if (needsFallback) {
      try {
        final dir = await getApplicationSupportDirectory();
        _supportReceiveDir = '${dir.path}${Platform.pathSeparator}received';
        notifyListeners();
      } catch (_) {}
    }
    return receiveDir;
  }

  /// §17.4: create the folder and prove it is writable.
  Future<bool> _prepareReceiveDir(String path) async {
    try {
      final dir = Directory(path);
      await dir.create(recursive: true);
      final probe = File(
        '$path${Platform.pathSeparator}.fdtmp-probe-${hexEncode(randomBytes(3))}',
      );
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> setReceiveDir(String path) async {
    if (!await _prepareReceiveDir(path)) {
      receiveDirError = '이 폴더에는 저장할 수 없습니다. 다른 폴더를 고르세요.';
      _receiveDirErrorTimer?.cancel();
      _receiveDirErrorTimer = Timer(const Duration(seconds: 10), () {
        receiveDirError = null;
        notifyListeners();
      });
      notifyListeners();
      return;
    }
    settings.receiveDir = path;
    await settings.save();
    receiveDirError = null;
    notifyListeners();
  }

  Future<void> openReceiveDir() async {
    final path = await _receiveDirForUse();
    try {
      await Directory(path).create(recursive: true);
      await Process.run('explorer.exe', [path]);
    } catch (e) {
      FdLog.warn('ui', 'receive_dir_open_failed', {'msg': '$e'});
    }
  }

  void _onSessionClosed(SecureSession session, FdError? error) {
    // §18.5.4-6: the phone left while the window was open.
    if (identical(_approvalSession, session)) {
      _finishApproval(PairDecision.cancelled);
      _newToken();
      return;
    }
    if (!identical(_session, session)) return;
    _session = null;
    _sessionDeviceId = null;
    sessionRoute = null;
    sender.unbind();
    sender.blocked = false;
    final reverse = _reverseActive;
    final wasTransferring = state == ServerState.transferring;
    // §17.6-4/§17.7: 끊김 결과를 listening 전이와 같은 알림에 담아야 전송
    // 카드가 그 순간 이미 "전송 실패" + CONN_LOST를 보인다. 역방향 취소
    // 중이면 Receiver의 cancelled 결과를 그대로 둔다(§17.6-5).
    if (wasTransferring && (!reverse || !_cancelRequested)) {
      lastResult = TransferResult(
        outcome: TransferOutcome.failed,
        ok: 0,
        skipped: 0,
        failed: 0,
        totalBytes: progress?.totalBytes ?? 0,
        duration: _transferStart == null
            ? Duration.zero
            : DateTime.now().difference(_transferStart!),
        failures: const [],
        code: error?.code ?? FdErrorCode.CONN_LOST,
      );
    }
    if (!reverse) progress = null;
    connectedName = null;
    connectedDeviceId = null;
    state = ServerState.listening;
    // §17.6-5: a cancelled reverse transfer keeps the cancel result, not CONN_LOST.
    if (error?.code == FdErrorCode.CONN_LOST && !_cancelRequested) {
      bannerCode = error!.code;
      _bannerTimer?.cancel();
      _bannerTimer = Timer(const Duration(seconds: 10), () {
        bannerCode = null;
        notifyListeners();
      });
      FdLog.warn('session', 'conn_lost', {'reason': 'error'});
    }
    notifyListeners();
  }

  void _syncState() {
    if (_receiver != null) return;
    if (state == ServerState.connected && sender.transferring) {
      state = ServerState.transferring;
    } else if (state == ServerState.transferring && !sender.transferring) {
      state = ServerState.connected;
    }
  }

  Future<void> selectFolder(String path) async {
    if (state == ServerState.transferring) return;
    settings.lastSharePath = path;
    await settings.save();
    await sender.setSource(LocalFileSource(path));
    _logShareSelected();
    notifyListeners();
  }

  /// §17.3: send picked Windows files; the folder memory is cleared.
  Future<void> selectFiles(List<String> paths) async {
    if (paths.isEmpty || !canChangeFolder) return;
    settings.lastSharePath = null;
    await settings.save();
    await sender.setSource(LocalFilesSource(paths));
    _logShareSelected();
    notifyListeners();
  }

  void _logShareSelected() {
    FdLog.info('scan', 'share_selected', {
      'kind': sender.kind.name,
      'files': sender.scan?.files ?? 0,
      'bytes': sender.scan?.bytes ?? 0,
      'excluded': sender.scan?.excluded ?? 0,
    });
  }

  Future<void> revokeDevice(String deviceId) {
    // §18.5.5: the card drops the device on the next frame; the write and the
    // socket close finish later. `remove` empties the list synchronously.
    final removal = _zone.run(() => trusted.remove(deviceId));
    notifyListeners();
    return _zone.run(() => _revokeNow(deviceId, removal));
  }

  Future<void> _revokeNow(String deviceId, Future<void> removal) async {
    final session = _session;
    final active = session != null && _sessionDeviceId == deviceId;
    // Stop reconnecting first. An active relay session carries AUTH_REVOKED and
    // closes 4004 itself; an idle room socket closes with 1000 so the room has
    // no host and the revoked phone gets NET_PC_OFFLINE (§18.5.5, ㉚).
    relayHub?.revoke(
      deviceId,
      closeSocket: !(active && sessionRoute == ConnRoute.relay),
    );
    if (session != null && active) {
      try {
        await session.send(const ErrorMsg(code: FdErrorCode.AUTH_REVOKED));
      } catch (_) {}
      await session.close(code: 4004);
    }
    await removal;
    notifyListeners();
  }

  Future<void> dismissFirewallBanner() async {
    settings.firewallBannerDismissed = true;
    await settings.save();
    notifyListeners();
  }

  Future<void> openLogFolder() async {
    final dir = FdLog.logDirectory;
    if (dir == null) return;
    await Process.run('explorer.exe', [dir.path]);
  }

  void _onTick() {
    // §18.5.4-1.3: a pending approval holds the token until it finishes.
    if (!_approvalPending &&
        token != null &&
        DateTime.now().isAfter(tokenExpiry)) {
      _newToken();
    }
    notifyListeners();
  }

  Future<void> refreshHosts() async {
    final next = await hostCandidates();
    final changed =
        next.length != hosts.length ||
        !List.generate(next.length, (i) => next[i] == hosts[i]).every((v) => v);
    hosts = next;
    netNoLan = hosts.isEmpty;
    if (changed) {
      _buildPairUri();
      relayHub?.onNetworkChanged();
      notifyListeners();
    }
  }

  void _newToken() {
    token = randomBytes(16);
    tokenExpiry = DateTime.now().add(const Duration(minutes: 5));
    _buildPairUri();
    unawaited(relayHub?.setPairToken(token));
    FdLog.info('server', 'qr_rotate', {'port': port});
  }

  void _buildPairUri() {
    final currentToken = token;
    if (currentToken == null || hosts.isEmpty || port == 0) {
      pairUri = null;
      return;
    }
    pairUri = PairUri(
      deviceId: deviceId,
      name: Platform.localHostname,
      publicKey: publicKey,
      token: currentToken,
      port: port,
      hosts: hosts,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    _hostsTimer?.cancel();
    _bannerTimer?.cancel();
    _receiveDirErrorTimer?.cancel();
    _versionTimer?.cancel();
    _approvalTick?.cancel();
    relayHub?.removeListener(notifyListeners);
    relayHub?.dispose();
    _receiver?.cancel();
    sender.unbind();
    _session?.close();
    _http?.close(force: true);
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }
}
