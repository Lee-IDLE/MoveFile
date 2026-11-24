import 'dart:async';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../common/crash_capture.dart';
import '../common/relay_config.dart';
import '../common/settings_store.dart';
import '../common/trusted_store.dart';
import 'connector.dart';
import 'saf_channel.dart';
import 'saf_dest_store.dart';
import 'saf_file_source.dart';

enum ConnState { idle, connecting, connected, transferring, failed }

/// §18.6: which attempt A3 is showing.
enum ConnectStage { lan, relay, approval }

class _ConnectFailure {
  const _ConnectFailure(this.stage, this.code);

  final String stage;
  final FdErrorCode code;
}

class ClientController extends ChangeNotifier {
  ClientController({
    required this.identity,
    required this.settings,
    required this.trusted,
    this.connector = connectToHost,
    this.connectRelayFn,
    this.isOnMobileData,
    this.relayBaseUrl = kRelayBaseUrl,
    this.lanTimeout = const Duration(seconds: 5),
    this.relayTimeout = const Duration(seconds: 10),
    this.peerWait = const Duration(seconds: 3),
    this.authTimeout = const Duration(seconds: 10),
    this.pairApprovalTimeout = const Duration(seconds: 35),
    this.overallTimeout = const Duration(seconds: 30),
  }) {
    sender = Sender(
      announceShareInfo: false,
      requireOffer: true,
      onChanged: notifyListeners,
    );
  }

  static const Duration connectBudget = Duration(seconds: 15);
  static const Duration resumeRetryDelay = Duration(seconds: 1);
  static const Duration offerTimeout = Duration(seconds: 10);

  final Identity identity;
  final AndroidSettingsStore settings;
  final TrustedHostStore trusted;
  final HostConnector connector;

  /// §18.16-7: relay injection points; all have working defaults.
  final Future<RelayTransport> Function({
    required Uri baseUrl,
    required String roomId,
    required RelayRole role,
    Duration timeout,
  })? connectRelayFn;
  final Future<bool> Function()? isOnMobileData;
  final String relayBaseUrl;
  final Duration lanTimeout;
  final Duration relayTimeout;
  final Duration peerWait;
  final Duration authTimeout;
  final Duration pairApprovalTimeout;
  final Duration overallTimeout;

  bool get relayOn => relayBaseUrl.isNotEmpty;

  late final Sender sender;

  ConnState state = ConnState.idle;
  FdErrorCode? failure;
  String? hostName;
  String? hostDeviceId;
  ShareInfoMsg? shareInfo;
  String? treeUri;
  String? treeLabel;
  int? freeBytes;
  bool storageOk = false;
  TransferProgress? progress;
  TransferResult? result;
  PairUri? lastPair;
  TrustedHost? lastHost;
  String deviceId = '';

  /// §17.7: which way the active transfer runs.
  TransferDirection? direction;

  /// §17.7: true while [보내기] waits for the PC to accept.
  bool offerPending = false;
  bool cancelling = false;

  /// §18.6: path of the active session and A3 progress.
  ConnRoute? route;
  ConnectStage stage = ConnectStage.lan;
  String? approvalCode;
  int approvalSeconds = 0;

  /// §17.6: completes with the phone → PC result after [beginSend].
  Future<TransferResult>? sendFuture;

  SecureSession? _session;
  Receiver? _receiver;
  Completer<void>? _authCompleter;
  Completer<ShareInfoMsg?>? _shareCompleter;
  Completer<bool>? _offerAccepted;
  Completer<FdErrorCode>? _offerRejected;
  Completer<TransferEnd?>? _sendEnd;
  Timer? _sendEndTimer;
  bool _cancelSend = false;
  String? _expectedDeviceId;
  Uint8List? _serverPublicKey;
  String? _connectedIp;
  String _deviceName = 'Android';
  String? _sourceDeviceId;
  bool _initialized = false;
  bool _disposed = false;
  bool _crashBannerDismissed = false;
  bool _pickerOpen = false;
  RelayTransport? _relayTransport;
  bool _pairPending = false;
  void Function(Duration)? _armAuthTimer;
  Timer? _approvalTimer;
  Timer? _overallTimer;

  /// §16.2: 지난 실행의 비정상 종료 배너. 닫거나 E1을 열면 이번 실행 동안 숨긴다.
  bool get crashBannerVisible => hadCrashLastRun && !_crashBannerDismissed;

  void dismissCrashBanner() {
    if (_crashBannerDismissed) return;
    _crashBannerDismissed = true;
    notifyListeners();
  }

  ConflictPolicy get conflictPolicy => settings.conflictPolicy;

  bool get sessionAlive => _session != null && !_session!.isClosed;

  bool get canImport =>
      state == ConnState.connected &&
      shareInfo?.state == ShareState.ready &&
      treeUri != null &&
      storageOk;

  /// §17.7: [보내기] needs a ready source and a live session.
  bool get canSend =>
      state == ConnState.connected &&
      sender.state == ShareState.ready &&
      !offerPending &&
      !cancelling;

  bool get canPickSend => !offerPending && state != ConnState.transferring;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await settings.load();
    // A1 lists the stored hosts regardless of network state (§12.3).
    await trusted.load();
    deviceId = await identity.deviceId();
    _deviceName = await androidDeviceName();
    treeUri = settings.lastTreeUri;
    treeLabel = settings.lastTreeLabel;
    if (treeUri != null) {
      try {
        storageOk = await SafChannel.hasPermission(treeUri!);
      } catch (_) {
        storageOk = false;
      }
      if (!storageOk) {
        treeUri = null;
        treeLabel = null;
        settings.lastTreeUri = null;
        settings.lastTreeLabel = null;
        await settings.save();
      } else {
        await refreshFreeSpace();
      }
    }
    notifyListeners();
  }

  Future<void> connectPair(PairUri pair) async {
    lastPair = pair;
    lastHost = null;
    // §18.7: a v=1 QR ends as PROTO_VERSION without trying LAN or the relay.
    if (pair.version != kProtocolVersion) {
      _fail(FdErrorCode.PROTO_VERSION);
      return;
    }
    await _dropSourceFor(pair.deviceId);
    await _connect(
      hosts: pair.hosts,
      port: pair.port,
      serverPublicKey: pair.publicKey,
      mode: 'pair',
      token: pair.token,
      expectedDeviceId: pair.deviceId,
    );
  }

  Future<void> connectHost(TrustedHost host) async {
    lastHost = host;
    lastPair = null;
    final key = b64urlDecodeSafe(host.publicKey);
    if (key == null || key.length != 32) {
      _fail(FdErrorCode.AUTH_KEY_MISMATCH);
      return;
    }
    await _dropSourceFor(host.deviceId);
    await _connect(
      hosts: host.hosts,
      port: host.port,
      serverPublicKey: key,
      mode: 'resume',
      expectedDeviceId: host.deviceId,
    );
  }

  /// §17.11-10: the picked source survives a resume to the same PC only.
  Future<void> _dropSourceFor(String deviceId) async {
    if (_sourceDeviceId == null || _sourceDeviceId == deviceId) return;
    _sourceDeviceId = null;
    await sender.setSource(null);
  }

  Future<void> _connect({
    required List<String> hosts,
    required int port,
    required Uint8List serverPublicKey,
    required String mode,
    Uint8List? token,
    required String expectedDeviceId,
  }) async {
    await disconnect();
    state = ConnState.connecting;
    failure = null;
    shareInfo = null;
    route = null;
    stage = ConnectStage.lan;
    approvalCode = null;
    approvalSeconds = 0;
    notifyListeners();

    _expectedDeviceId = expectedDeviceId;
    _serverPublicKey = serverPublicKey;

    if (!relayOn) {
      await _connectLanOnly(
        hosts: hosts,
        port: port,
        serverPublicKey: serverPublicKey,
        mode: mode,
        token: token,
      );
      return;
    }
    await _connectWithRelay(
      hosts: hosts,
      port: port,
      serverPublicKey: serverPublicKey,
      mode: mode,
      token: token,
    );
  }

  Future<void> _connectLanOnly({
    required List<String> hosts,
    required int port,
    required Uint8List serverPublicKey,
    required String mode,
    Uint8List? token,
  }) async {
    final deadline = DateTime.now().add(connectBudget);
    FdLog.info('client', 'connect_try', {
      'mode': mode,
      'hosts': hosts.join(','),
    });

    var attempts = 0;
    while (true) {
      attempts++;
      final failed = await _attempt(
        hosts: hosts,
        port: port,
        serverPublicKey: serverPublicKey,
        mode: mode,
        token: token,
        deadline: deadline,
      );
      if (failed == null) {
        _finishConnect(ConnRoute.lan);
        return;
      }
      FdLog.warn('client', 'connect_fail', {
        'mode': mode,
        'stage': failed.stage,
        'code': failed.code.name,
      });
      // §16.3: resume의 소켓·핸드셰이크 실패만 1초 뒤 한 번 다시 시도한다.
      final retry =
          mode == 'resume' &&
          attempts == 1 &&
          (failed.stage == 'socket' || failed.stage == 'handshake') &&
          DateTime.now().add(resumeRetryDelay).isBefore(deadline);
      await _closeAttempt();
      if (!retry) {
        _fail(failed.code);
        return;
      }
      await Future<void>.delayed(resumeRetryDelay);
    }
  }

  /// §18.6: LAN first, then the relay; one overall 30 s budget.
  Future<void> _connectWithRelay({
    required List<String> hosts,
    required int port,
    required Uint8List serverPublicKey,
    required String mode,
    Uint8List? token,
  }) async {
    final String roomId;
    try {
      roomId = mode == 'pair'
          ? await pairRoomId(token!)
          : await trustedRoomIdOf(identity, serverPublicKey);
    } on FdError catch (error) {
      _fail(error.code);
      return;
    }

    _overallTimer?.cancel();
    _overallTimer = Timer(overallTimeout, () {
      if (state != ConnState.connecting) return;
      FdLog.warn('client', 'connect_fail', {'stage': 'overall'});
      unawaited(_closeAttempt());
      _fail(FdErrorCode.NET_PC_OFFLINE);
    });

    FdLog.info('client', 'connect_try', {
      'mode': mode,
      'hosts': hosts.join(','),
    });

    if (hosts.isNotEmpty) {
      stage = ConnectStage.lan;
      notifyListeners();
      final lan = await _attempt(
        hosts: hosts,
        port: port,
        serverPublicKey: serverPublicKey,
        mode: mode,
        token: token,
        deadline: DateTime.now().add(lanTimeout),
        authTimeout: lanTimeout,
      );
      // The overall timer may have already ended the attempt (§18.6).
      if (state != ConnState.connecting) return;
      if (lan == null) {
        _finishConnect(ConnRoute.lan);
        return;
      }
      FdLog.warn('client', 'connect_fail', {
        'mode': mode,
        'stage': lan.stage,
        'code': lan.code.name,
      });
      await _closeAttempt();
      if (!_isLanPathFailure(lan)) {
        _fail(lan.code);
        return;
      }
    }

    stage = ConnectStage.relay;
    FdLog.info('relay', 'relay_connect', {
      'role': 'guest',
      'kind': mode == 'pair' ? 'pair' : 'trusted',
    });
    notifyListeners();
    final watch = Stopwatch()..start();
    try {
      final transport = await _openRelay(roomId);
      if (state != ConnState.connecting) {
        await transport.close(1000);
        return;
      }
      _relayTransport = transport;
      FdLog.info('relay', 'relay_ready', {'peer': transport.peerPresent});
      if (!transport.peerPresent) {
        final joined = await _waitForPeer(transport);
        if (!joined) {
          await transport.close(1000);
          _relayTransport = null;
          _fail(FdErrorCode.NET_PC_OFFLINE);
          return;
        }
      }
      final session = await SecureSession.connect(
        transport: transport,
        identity: identity,
        serverStaticPub: serverPublicKey,
      ).timeout(authTimeout);
      if (state != ConnState.connecting) {
        await session.close();
        return;
      }
      final failure = await _runSession(
        session,
        mode: mode,
        token: token,
        authBudget: _remainingAuth(authTimeout, watch),
        relay: true,
      );
      if (failure == null) {
        _finishConnect(ConnRoute.relay);
        return;
      }
      if (state != ConnState.connecting) return;
      final code = _relayPreAuthError(failure, transport.closeCode);
      FdLog.warn('client', 'connect_fail', {
        'mode': mode,
        'stage': failure.stage,
        'code': code.name,
      });
      await _closeAttempt();
      _fail(code);
    } on FdError catch (error) {
      FdLog.warn('client', 'connect_fail', {
        'mode': mode,
        'stage': 'relay',
        'code': error.code.name,
      });
      await _closeAttempt();
      _fail(error.code);
    } on TimeoutException {
      await _closeAttempt();
      _fail(FdErrorCode.NET_PC_OFFLINE);
    } catch (_) {
      await _closeAttempt();
      _fail(FdErrorCode.NET_PC_OFFLINE);
    } finally {
      _overallTimer?.cancel();
      _overallTimer = null;
    }
  }

  Duration _remainingAuth(Duration budget, Stopwatch watch) {
    final left = budget - watch.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  Future<RelayTransport> _openRelay(String roomId) {
    final fn = connectRelayFn ?? connectRelay;
    return fn(
      baseUrl: Uri.parse(relayBaseUrl),
      roomId: roomId,
      role: RelayRole.guest,
      timeout: relayTimeout,
    );
  }

  /// §18.6: wait up to 3 s for the PC to join the room.
  Future<bool> _waitForPeer(RelayTransport transport) async {
    final joined = Completer<bool>();
    final subscription = transport.events.listen((event) {
      if (event is RelayPeerJoined && !joined.isCompleted) joined.complete(true);
    });
    final result = await Future.any<bool>([
      joined.future,
      transport.done.then((_) => false),
    ]).timeout(peerWait, onTimeout: () => false);
    await subscription.cancel();
    return result;
  }

  void _finishConnect(ConnRoute value) {
    _overallTimer?.cancel();
    _overallTimer = null;
    route = value;
    stage = ConnectStage.lan;
    approvalCode = null;
    approvalSeconds = 0;
    _approvalTimer?.cancel();
    _approvalTimer = null;
    if (state != ConnState.failed) {
      state = ConnState.connected;
      notifyListeners();
    }
  }

  /// §18.6: only these LAN failures fall through to the relay.
  bool _isLanPathFailure(_ConnectFailure failed) {
    if (failed.code == FdErrorCode.AUTH_KEY_MISMATCH ||
        failed.code == FdErrorCode.CONN_LOST) {
      return true;
    }
    switch (failed.code) {
      case FdErrorCode.NET_NO_WIFI:
      case FdErrorCode.NET_DIFFERENT_NETWORK:
      case FdErrorCode.NET_UNREACHABLE:
      case FdErrorCode.NET_NO_LAN:
      case FdErrorCode.SERVER_BIND_FAILED:
        return true;
      default:
        return false;
    }
  }

  /// §18.4.3: close codes before `auth_ok`.
  FdErrorCode _relayPreAuthError(_ConnectFailure failure, int? closeCode) {
    // §18.5.4-8: the approval wait has its own timeout and code.
    if (failure.code == FdErrorCode.PAIR_TIMEOUT) return failure.code;
    switch (closeCode) {
      case 4101:
        return FdErrorCode.CONN_LOST;
      case 4103:
      case 1009:
        return FdErrorCode.PROTO_BAD_FRAME;
      case 4102:
      case 4104:
      case 1000:
      case 1001:
      case null:
        return FdErrorCode.NET_PC_OFFLINE;
      default:
        return failure.code;
    }
  }

  Future<_ConnectFailure?> _attempt({
    required List<String> hosts,
    required int port,
    required Uint8List serverPublicKey,
    required String mode,
    Uint8List? token,
    required DateTime deadline,
    Duration? authTimeout,
  }) async {
    final socketBudget = deadline.difference(DateTime.now());
    final watch = Stopwatch()..start();
    try {
      final connection = await connector(
        identity: identity,
        hosts: hosts,
        port: port,
        serverPublicKey: serverPublicKey,
      ).timeout(socketBudget.isNegative ? Duration.zero : socketBudget);
      // §18.6: the LAN handshake and auth share one 5 s budget.
      final budget = authTimeout == null
          ? deadline.difference(DateTime.now())
          : authTimeout - watch.elapsed;
      return await _runSession(
        connection.session,
        mode: mode,
        token: token,
        authBudget: budget.isNegative ? Duration.zero : budget,
        host: connection.host,
      );
    } on TimeoutException {
      return const _ConnectFailure('timeout', FdErrorCode.NET_UNREACHABLE);
    } on FdError catch (error) {
      return _ConnectFailure(_stageOf(error.code), error.code);
    } catch (_) {
      return const _ConnectFailure('handshake', FdErrorCode.NET_UNREACHABLE);
    }
  }

  /// §18.5.4-8: a `pair_pending` replaces the auth budget with 35 s.
  Future<_ConnectFailure?> _runSession(
    SecureSession session, {
    required String mode,
    Uint8List? token,
    required Duration authBudget,
    String? host,
    bool relay = false,
  }) async {
    _session = session;
    _connectedIp = host;
    _pairPending = false;
    _authCompleter = Completer<void>();
    _shareCompleter = Completer<ShareInfoMsg?>();

    final subscription = session.messages.listen(
      (message) => unawaited(_onMessage(message)),
    );
    unawaited(
      session.closed.then((error) {
        subscription.cancel();
        _onClosed(session, error);
      }),
    );

    await session.send(
      AuthMsg(mode: mode, token: token, deviceName: _deviceName),
    );

    final authDone = _authCompleter!.future;
    final timedOut = Completer<void>();
    Timer? timer;
    void arm(Duration budget) {
      timer?.cancel();
      timer = Timer(budget, () {
        if (!timedOut.isCompleted) timedOut.complete();
      });
    }

    _armAuthTimer = arm;
    arm(authBudget);
    try {
      final ok = await Future.any<Object?>([
        authDone.then((_) => true),
        timedOut.future.then((_) => false),
      ]);
      if (ok != true) {
        if (_pairPending) {
          return const _ConnectFailure('approval', FdErrorCode.PAIR_TIMEOUT);
        }
        return _ConnectFailure(
          'timeout',
          relay ? FdErrorCode.NET_PC_OFFLINE : FdErrorCode.NET_UNREACHABLE,
        );
      }
    } on FdError catch (error) {
      return _ConnectFailure(_stageOf(error.code), error.code);
    } finally {
      timer?.cancel();
      _armAuthTimer = null;
    }

    final info = await _shareCompleter!.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () => null,
    );
    if (session.isClosed) {
      return _ConnectFailure(
        'handshake',
        session.closeError?.code ?? FdErrorCode.CONN_LOST,
      );
    }
    if (info != null) shareInfo = info;
    return null;
  }

  Future<void> _closeAttempt() async {
    final session = _session;
    _session = null;
    _authCompleter = null;
    _shareCompleter = null;
    _pairPending = false;
    if (session != null && !session.isClosed) {
      try {
        await session.close();
      } catch (_) {}
    }
    final relay = _relayTransport;
    _relayTransport = null;
    if (relay != null) {
      try {
        await relay.close();
      } catch (_) {}
    }
  }

  /// §16.3: 실패 단계를 로그로 구분한다. 소켓이면 §7.6 판정, 나머지는 문구는
  /// NET_UNREACHABLE로 두되 stage로 나눈다.
  String _stageOf(FdErrorCode code) {
    switch (code) {
      case FdErrorCode.NET_NO_WIFI:
      case FdErrorCode.NET_DIFFERENT_NETWORK:
      case FdErrorCode.NET_UNREACHABLE:
      case FdErrorCode.NET_NO_LAN:
      case FdErrorCode.SERVER_BIND_FAILED:
        return 'socket';
      case FdErrorCode.PROTO_VERSION:
      case FdErrorCode.PROTO_BAD_FRAME:
      case FdErrorCode.CONN_LOST:
        return 'handshake';
      default:
        return 'auth';
    }
  }

  Future<void> _onMessage(Message message) async {
    if (message is PairPending) {
      _pairPending = true;
      stage = ConnectStage.approval;
      approvalCode = confirmCode(_session?.transcriptHash ?? Uint8List(0));
      approvalSeconds = message.timeoutSec;
      // §18.5.4-8: the approval wait is outside the 30 s connect budget.
      _overallTimer?.cancel();
      _overallTimer = null;
      _approvalTimer?.cancel();
      _approvalTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (approvalSeconds > 0) approvalSeconds--;
        notifyListeners();
      });
      _armAuthTimer?.call(pairApprovalTimeout);
      FdLog.info('pair', 'pair_pending', {});
      notifyListeners();
      return;
    }
    if (message is AuthOk) {
      await _handleAuthOk(message);
      return;
    }
    if (message is ErrorMsg) {
      final reject = _offerRejected;
      if (reject != null && !reject.isCompleted) {
        reject.complete(message.code);
        return;
      }
      final completer = _authCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(FdError(message.code));
      }
      return;
    }
    if (message is TransferEnd) {
      _sendEndTimer?.cancel();
      final end = _sendEnd;
      if (end != null && !end.isCompleted) end.complete(message);
      return;
    }
    if (message is ShareInfoMsg) {
      shareInfo = message;
      final completer = _shareCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.complete(message);
      }
      notifyListeners();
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
    }
  }

  Future<void> _handleAuthOk(AuthOk ack) async {
    if (_expectedDeviceId != null && ack.deviceId != _expectedDeviceId) {
      _fail(FdErrorCode.AUTH_KEY_MISMATCH);
      await _session?.close();
      return;
    }
    hostName = ack.deviceName;
    hostDeviceId = ack.deviceId;
    final merged = <String>{?_connectedIp, ...ack.hosts}.take(4).toList();

    final publicKey = _serverPublicKey;
    if (publicKey != null) {
      final now = trustedNow();
      await trusted.upsert(
        TrustedHost(
          deviceId: ack.deviceId,
          name: ack.deviceName,
          publicKey: b64urlEncode(publicKey),
          hosts: merged,
          port: ack.port,
          pairedAt: now,
          lastSeenAt: now,
        ),
      );
    }

    final completer = _authCompleter;
    if (completer != null && !completer.isCompleted) completer.complete();
    // §17.5: one Sender per session; the source stays across a resume.
    final session = _session;
    if (session != null) sender.bind(session);
  }

  void _onClosed(SecureSession session, FdError? error) {
    if (!identical(_session, session)) return;
    _session = null;
    route = null;
    _approvalTimer?.cancel();
    _approvalTimer = null;
    _pairPending = false;
    sender.unbind();
    final offer = _offerAccepted;
    if (offer != null && !offer.isCompleted) {
      offer.complete(false);
    }
    final reject = _offerRejected;
    if (reject != null && !reject.isCompleted) {
      reject.complete(error?.code ?? FdErrorCode.CONN_LOST);
    }
    final end = _sendEnd;
    if (end != null && !end.isCompleted) end.complete(null);
    if (state == ConnState.connecting) {
      // §16.3: 인증 전에 끊기면 close code(§5.2)를 보존해 A3에 그 코드를 쓴다.
      final completer = _authCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(error ?? const FdError(FdErrorCode.CONN_LOST));
      }
      return;
    }
    if (state == ConnState.transferring) return;
    if (state == ConnState.connected) {
      if (_pickerOpen) {
        // The OS dropped the socket while DocumentsUI was in front; A4 stays
        // put and pickStorage() resumes once the picker returns (§7).
        state = ConnState.connecting;
        notifyListeners();
        return;
      }
      failure = error?.code ?? FdErrorCode.CONN_LOST;
      state = ConnState.failed;
      notifyListeners();
    }
  }

  void _fail(FdErrorCode code) {
    _overallTimer?.cancel();
    _overallTimer = null;
    _approvalTimer?.cancel();
    _approvalTimer = null;
    _pairPending = false;
    route = null;
    stage = ConnectStage.lan;
    approvalCode = null;
    approvalSeconds = 0;
    failure = code;
    state = ConnState.failed;
    final completer = _authCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(FdError(code));
    }
    notifyListeners();
    final session = _session;
    _session = null;
    if (session != null && !session.isClosed) {
      unawaited(session.close());
    }
  }

  Future<void> disconnect() async {
    final session = _session;
    _session = null;
    _receiver = null;
    route = null;
    _overallTimer?.cancel();
    _overallTimer = null;
    _approvalTimer?.cancel();
    _approvalTimer = null;
    _pairPending = false;
    approvalCode = null;
    approvalSeconds = 0;
    sender.unbind();
    _resetOffer();
    offerPending = false;
    if (session != null && !session.isClosed) {
      try {
        await session.send(const Bye());
      } catch (_) {}
      await session.close();
    }
    if (state != ConnState.idle) {
      state = ConnState.idle;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sendEndTimer?.cancel();
    sender.unbind();
    super.dispose();
  }

  /// A session can close after the screen is gone; that must not throw.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  Future<void> pickStorage() async {
    final session = _session;
    _pickerOpen = true;
    FdLog.info('client', 'picker_open', {});
    Map<String, String>? picked;
    try {
      picked = await SafChannel.pickTree();
    } finally {
      _pickerOpen = false;
    }
    FdLog.info('client', 'picker_closed', {
      'picked': picked != null,
      'alive': session != null && !session.isClosed,
    });
    // HyperOS destroys a backgrounded app's sockets while DocumentsUI is in
    // front, so the session is usually gone. Resume without the QR (§7) so the
    // user stays on A4 instead of landing on A3.
    if (session != null && session.isClosed && state == ConnState.connecting) {
      final host = hostDeviceId == null ? null : trusted.find(hostDeviceId!);
      if (host != null) {
        FdLog.info('client', 'picker_resume', {'mode': 'resume'});
        await connectHost(host);
      } else if (lastPair != null) {
        FdLog.info('client', 'picker_resume', {'mode': 'pair'});
        await connectPair(lastPair!);
      }
    }
    if (picked == null) return;
    treeUri = picked['uri'];
    treeLabel = picked['label'];
    storageOk = true;
    settings.lastTreeUri = treeUri;
    settings.lastTreeLabel = treeLabel;
    await settings.save();
    await refreshFreeSpace();
    notifyListeners();
  }

  Future<void> refreshFreeSpace() async {
    final uri = treeUri;
    if (uri == null) {
      freeBytes = null;
      notifyListeners();
      return;
    }
    try {
      final value = await SafChannel.freeBytes(uri);
      freeBytes = value == null || value <= 0 ? null : value;
    } catch (_) {
      freeBytes = null;
    }
    // §16.5: 기억된 위치로 A4에 들어올 때 값이 늦게 와도 화면을 갱신한다.
    notifyListeners();
  }

  Future<TransferResult> transfer() async {
    final session = _session;
    final info = shareInfo;
    final uri = treeUri;
    if (session == null || info == null || uri == null) {
      throw const FdError(FdErrorCode.INTERNAL);
    }
    state = ConnState.transferring;
    direction = TransferDirection.pcToPhone;
    progress = null;
    result = null;
    notifyListeners();
    await WakelockPlus.enable();

    final receiver = Receiver(
      session: session,
      destStore: SafDestStore(uri),
      conflictPolicy: conflictPolicy,
      shareInfo: info,
      onProgress: (value) {
        progress = value;
        notifyListeners();
      },
    );
    _receiver = receiver;
    try {
      final outcome = await receiver.run();
      result = outcome;
      progress = null;
      if (session.isClosed) {
        failure = session.closeError?.code ?? FdErrorCode.CONN_LOST;
        state = ConnState.failed;
      } else {
        state = ConnState.connected;
      }
      notifyListeners();
      return outcome;
    } finally {
      _receiver = null;
      await WakelockPlus.disable();
    }
  }

  void cancelTransfer() => _receiver?.cancel();

  /// §17.5: pick a folder to send, surviving a picker-time disconnect.
  Future<void> pickSendFolder() async {
    final picked = await _pickWithResume(SafChannel.pickSourceTree);
    if (picked == null) return;
    await _setSource(SafTreeSource(
      treeUri: picked['uri']!,
      label: picked['label']!,
    ));
  }

  /// §17.5: pick one or more documents to send.
  Future<void> pickSendFiles() async {
    final picked = await _pickWithResume(SafChannel.pickFiles);
    if (picked == null || picked.isEmpty) return;
    final docs = [
      for (final item in picked)
        PickedDoc(
          uri: '${item['uri']}',
          name: '${item['name']}',
          size: (item['size'] as num?)?.toInt() ?? -1,
        ),
    ];
    await _setSource(SafFilesSource(docs));
  }

  Future<void> _setSource(FileSource source) async {
    _sourceDeviceId = hostDeviceId ?? _expectedDeviceId;
    await sender.setSource(source);
    FdLog.info('scan', 'share_selected', {
      'kind': sender.kind.name,
      'files': sender.scan?.files ?? 0,
      'bytes': sender.scan?.bytes ?? 0,
      'excluded': sender.scan?.excluded ?? 0,
    });
    notifyListeners();
  }

  Future<T?> _pickWithResume<T>(Future<T?> Function() pick) async {
    final session = _session;
    _pickerOpen = true;
    FdLog.info('client', 'picker_open', {});
    T? picked;
    try {
      picked = await pick();
    } finally {
      _pickerOpen = false;
    }
    FdLog.info('client', 'picker_closed', {
      'picked': picked != null,
      'alive': session != null && !session.isClosed,
    });
    if (session != null && session.isClosed && state == ConnState.connecting) {
      final host = hostDeviceId == null ? null : trusted.find(hostDeviceId!);
      if (host != null) {
        FdLog.info('client', 'picker_resume', {'mode': 'resume'});
        await connectHost(host);
      } else if (lastPair != null) {
        FdLog.info('client', 'picker_resume', {'mode': 'pair'});
        await connectPair(lastPair!);
      }
    }
    return picked;
  }

  /// §17.6-2: send `send_offer` and wait up to 10 s for the PC to accept.
  /// Returns null when accepted (the transfer is already running in
  /// [sendFuture]), otherwise the code to show or record.
  Future<FdErrorCode?> beginSend() async {
    final session = _session;
    final info = sender.shareInfo;
    if (session == null ||
        session.isClosed ||
        sender.scan == null ||
        sender.state != ShareState.ready) {
      return FdErrorCode.INTERNAL;
    }
    if (state != ConnState.connected || offerPending) return FdErrorCode.RECV_BUSY;

    offerPending = true;
    cancelling = false;
    _cancelSend = false;
    direction = TransferDirection.phoneToPc;
    progress = null;
    result = null;
    final accepted = Completer<bool>();
    final rejected = Completer<FdErrorCode>();
    _offerAccepted = accepted;
    _offerRejected = rejected;
    sender.onManifestRequested = () {
      if (!accepted.isCompleted) accepted.complete(true);
    };
    notifyListeners();

    sender.openOffer();
    FdLog.info('transfer', 'send_offer', {
      'kind': info.kind.name,
      'files': info.files,
      'bytes': info.bytes,
    });
    try {
      await session.send(SendOffer(
        shareId: info.shareId ?? '',
        kind: info.kind,
        name: info.name,
        files: info.files,
        dirs: info.dirs,
        bytes: info.bytes,
        excluded: info.excluded,
      ));
    } on FdError catch (error) {
      _resetOffer();
      sender.closeOffer();
      return error.code;
    }

    final timedOut = Completer<void>();
    final offerTimer = Timer(offerTimeout, timedOut.complete);
    final winner = await Future.any<Object?>([
      accepted.future,
      rejected.future,
      timedOut.future.then((_) => null),
    ]);
    offerTimer.cancel();
    _resetOffer();
    offerPending = false;

    if (winner == true) {
      sendFuture = _runSend(session, info);
      notifyListeners();
      return null;
    }
    sender.closeOffer();
    if (winner is FdErrorCode) {
      notifyListeners();
      return winner;
    }
    notifyListeners();
    return winner == false ? FdErrorCode.CONN_LOST : FdErrorCode.RECV_NO_RESPONSE;
  }

  void _resetOffer() {
    _offerAccepted = null;
    _offerRejected = null;
    sender.onManifestRequested = null;
  }

  Future<TransferResult> _runSend(
    SecureSession session,
    ShareInfoMsg info,
  ) async {
    final stopwatch = Stopwatch()..start();
    final done = Completer<TransferEnd?>();
    _sendEnd = done;
    state = ConnState.transferring;
    direction = TransferDirection.phoneToPc;
    progress = null;
    notifyListeners();
    await WakelockPlus.enable();

    final end = await done.future;
    _sendEndTimer?.cancel();
    _sendEnd = null;
    sender.closeOffer();

    final TransferResult outcome;
    if (end != null) {
      outcome = TransferResult(
        outcome: end.result,
        ok: end.ok,
        skipped: end.skipped,
        failed: end.failed,
        totalBytes: progress?.totalBytes ?? info.bytes,
        duration: stopwatch.elapsed,
        failures: end.failures,
        code: end.code,
      );
    } else {
      final code = _cancelSend
          ? FdErrorCode.CANCELLED
          : (session.closeError?.code ?? FdErrorCode.CONN_LOST);
      outcome = TransferResult(
        outcome: _cancelSend ? TransferOutcome.cancelled : TransferOutcome.failed,
        ok: 0,
        skipped: 0,
        failed: 0,
        totalBytes: progress?.totalBytes ?? info.bytes,
        duration: stopwatch.elapsed,
        failures: const [],
        code: code,
      );
    }

    result = outcome;
    progress = null;
    cancelling = false;
    FdLog.info('transfer', 'transfer_end', {
      'dir': 'phone_to_pc',
      'result': outcome.outcome.name,
      'ok': outcome.ok,
      'skipped': outcome.skipped,
      'failed': outcome.failed,
    });
    final lost = session.isClosed;
    if (end == null && !_cancelSend) {
      failure = outcome.code;
      state = ConnState.failed;
    } else if (lost) {
      failure = session.closeError?.code ?? FdErrorCode.CONN_LOST;
      state = ConnState.failed;
    } else {
      state = ConnState.connected;
    }
    _cancelSend = false;
    notifyListeners();
    await WakelockPlus.disable();
    return outcome;
  }

  /// §17.6-8: ask the PC to stop; close the session after 10 s.
  Future<void> cancelSend() async {
    final session = _session;
    if (session == null || cancelling) return;
    cancelling = true;
    _cancelSend = true;
    notifyListeners();
    FdLog.info('transfer', 'cancel_req', {});
    try {
      await session.send(const CancelReq());
    } catch (_) {}
    _sendEndTimer?.cancel();
    _sendEndTimer = Timer(const Duration(seconds: 10), () {
      unawaited(_forceCancel(session));
    });
  }

  Future<void> _forceCancel(SecureSession session) async {
    try {
      await session.send(const Bye(reason: 'cancel'));
    } catch (_) {}
    try {
      await session.close();
    } catch (_) {}
    final end = _sendEnd;
    if (end != null && !end.isCompleted) end.complete(null);
  }

  /// §18.6.1: only a relay session on mobile data asks before a transfer.
  Future<bool> usingMobileData() async {
    if (route != ConnRoute.relay) return false;
    final probe = isOnMobileData;
    if (probe != null) return probe();
    try {
      final results = await Connectivity().checkConnectivity();
      return results.contains(ConnectivityResult.mobile) &&
          !results.contains(ConnectivityResult.wifi) &&
          !results.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return false;
    }
  }

  Future<void> setConflictPolicy(ConflictPolicy policy) async {
    settings.conflictPolicy = policy;
    await settings.save();
    notifyListeners();
  }

  Future<void> revokeHost(String deviceId) async {
    await trusted.remove(deviceId);
    final session = _session;
    if (session != null && hostDeviceId == deviceId) {
      try {
        await session.send(const Bye());
      } catch (_) {}
      await session.close();
    }
    notifyListeners();
  }
}
