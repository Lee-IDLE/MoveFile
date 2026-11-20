import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../common/crash_capture.dart';
import '../common/settings_store.dart';
import '../common/trusted_store.dart';
import 'net_candidates.dart';

enum ServerState { starting, listening, connected, transferring, error }

class ServerController extends ChangeNotifier {
  ServerController({
    required this.identity,
    required this.settings,
    required this.trusted,
    this.hostCandidates = netCandidates,
    this.defaultReceiveDir,
  });

  final Identity identity;
  final WindowsSettingsStore settings;
  final TrustedDeviceStore trusted;
  final Future<List<String>> Function() hostCandidates;

  /// §17.10: injectable default receive folder; null = the §17.4 value.
  final String? Function()? defaultReceiveDir;
  final Sender sender = Sender();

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
      final session = await SecureSession.accept(
        transport: WsTransport(socket),
        identity: identity,
      ).timeout(const Duration(seconds: 10));
      FdLog.info('session', 'hello', {'v': kProtocolVersion});
      final authTimer = Timer(const Duration(seconds: 10), () {
        if (!identical(_session, session)) session.close(code: 4001);
      });
      final subscription = session.messages.listen(
        (message) => _onSessionMessage(session, message),
      );
      session.closed.then((error) {
        subscription.cancel();
        authTimer.cancel();
        _pending--;
        _onSessionClosed(session, error);
      });
    } catch (e) {
      _pending--;
      FdLog.warn('server', 'conn_fail', {'msg': '$e'});
      try {
        await socket?.close();
      } catch (_) {}
    }
  }

  Future<void> _onSessionMessage(SecureSession session, Message message) async {
    if (message is AuthMsg) {
      await _handleAuth(session, message);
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

  Future<void> _handleAuth(SecureSession session, AuthMsg message) async {
    final peerPublicKey = session.peerStaticPublicKey;
    if (peerPublicKey == null) {
      await _reject(session, FdErrorCode.AUTH_KEY_MISMATCH, 4001);
      return;
    }
    final deviceId = Identity.deviceIdOf(peerPublicKey);
    final isPair = message.mode == 'pair';

    if (isPair) {
      final presented = message.token;
      final currentToken = token;
      final valid =
          presented != null &&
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

    session.markAuthenticated();
    connectedName = message.deviceName;
    connectedDeviceId = deviceId;
    state = ServerState.connected;
    sender.bind(session);
    // §16.4: 화면 상태는 파일 저장·전송 뒤로 밀지 않고 즉시 알린다.
    FdLog.info('session', 'auth_ok', {'peer': deviceId, 'mode': message.mode});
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
    if (!identical(_session, session)) return;
    _session = null;
    _sessionDeviceId = null;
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

  Future<void> revokeDevice(String deviceId) async {
    await trusted.remove(deviceId);
    final session = _session;
    if (session != null && _sessionDeviceId == deviceId) {
      try {
        await session.send(const ErrorMsg(code: FdErrorCode.AUTH_REVOKED));
      } catch (_) {}
      await session.close(code: 4004);
    }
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
    if (token != null && DateTime.now().isAfter(tokenExpiry)) {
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
      notifyListeners();
    }
  }

  void _newToken() {
    token = randomBytes(16);
    tokenExpiry = DateTime.now().add(const Duration(minutes: 5));
    _buildPairUri();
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
