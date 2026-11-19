import 'dart:async';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../common/crash_capture.dart';
import '../common/settings_store.dart';
import '../common/trusted_store.dart';
import 'connector.dart';
import 'saf_channel.dart';
import 'saf_dest_store.dart';

enum ConnState { idle, connecting, connected, transferring, failed }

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
  });

  static const Duration connectBudget = Duration(seconds: 15);
  static const Duration resumeRetryDelay = Duration(seconds: 1);

  final Identity identity;
  final AndroidSettingsStore settings;
  final TrustedHostStore trusted;
  final HostConnector connector;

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

  SecureSession? _session;
  Receiver? _receiver;
  Completer<void>? _authCompleter;
  Completer<ShareInfoMsg?>? _shareCompleter;
  String? _expectedDeviceId;
  Uint8List? _serverPublicKey;
  String? _connectedIp;
  String _deviceName = 'Android';
  bool _initialized = false;
  bool _crashBannerDismissed = false;
  bool _pickerOpen = false;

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
    await _connect(
      hosts: host.hosts,
      port: host.port,
      serverPublicKey: key,
      mode: 'resume',
      expectedDeviceId: host.deviceId,
    );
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
    notifyListeners();

    _expectedDeviceId = expectedDeviceId;
    _serverPublicKey = serverPublicKey;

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
      if (failed == null) return;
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

  Future<_ConnectFailure?> _attempt({
    required List<String> hosts,
    required int port,
    required Uint8List serverPublicKey,
    required String mode,
    Uint8List? token,
    required DateTime deadline,
  }) async {
    final socketBudget = deadline.difference(DateTime.now());
    try {
      final connection = await connector(
        identity: identity,
        hosts: hosts,
        port: port,
        serverPublicKey: serverPublicKey,
      ).timeout(socketBudget.isNegative ? Duration.zero : socketBudget);

      final session = connection.session;
      _session = session;
      _connectedIp = connection.host;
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
      final authBudget = deadline.difference(DateTime.now());
      await _authCompleter!.future.timeout(
        authBudget.isNegative ? Duration.zero : authBudget,
      );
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
      if (state != ConnState.failed) {
        state = ConnState.connected;
        notifyListeners();
      }
      return null;
    } on TimeoutException {
      return const _ConnectFailure('timeout', FdErrorCode.NET_UNREACHABLE);
    } on FdError catch (error) {
      return _ConnectFailure(_stageOf(error.code), error.code);
    } catch (_) {
      return const _ConnectFailure('handshake', FdErrorCode.NET_UNREACHABLE);
    }
  }

  Future<void> _closeAttempt() async {
    final session = _session;
    _session = null;
    _authCompleter = null;
    _shareCompleter = null;
    if (session != null && !session.isClosed) {
      try {
        await session.close();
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
    if (message is AuthOk) {
      await _handleAuthOk(message);
      return;
    }
    if (message is ErrorMsg) {
      final completer = _authCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(FdError(message.code));
      }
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
  }

  void _onClosed(SecureSession session, FdError? error) {
    if (!identical(_session, session)) return;
    _session = null;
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
