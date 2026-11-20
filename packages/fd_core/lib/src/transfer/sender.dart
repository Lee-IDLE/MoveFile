import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

import '../log/log.dart';
import '../protocol/error_codes.dart';
import '../protocol/messages.dart';
import '../session/secure_session.dart';
import '../share/scanner.dart';
import '../util/bytes.dart';
import '../util/digest_sink.dart';
import 'file_source.dart';

/// Server-side share state and file serving (§7.2, §17.12). One instance per
/// session; used by Windows for PC → phone and by Android for phone → PC.
class Sender {
  Sender({
    this.onShareInfo,
    this.onChanged,
    this.announceShareInfo = true,
    this.requireOffer = false,
    this.onManifestRequested,
  });

  void Function(ShareInfoMsg info)? onShareInfo;
  void Function()? onChanged;

  /// §17.5: Android shares only through `send_offer`, never `share_info`.
  final bool announceShareInfo;

  /// §17.11-1: only answer `manifest_req` between [openOffer] and [closeOffer].
  final bool requireOffer;
  void Function()? onManifestRequested;

  /// §17.11-1: Windows blocks its forward sender while receiving.
  bool blocked = false;

  FileSource? _source;
  SecureSession? _session;
  StreamSubscription<Message>? _subscription;
  ScanResult? _scan;
  Map<int, ManifestEntry> _byId = const {};
  String? _shareId;
  ShareState _state = ShareState.none;
  bool _transferring = false;
  bool _cancelled = false;
  bool _cancelledSent = false;
  bool _sendingFile = false;
  bool _offerOpen = false;
  int _acked = 0;
  int _generation = 0;
  Completer<void>? _ackWaiter;

  ShareState get state => _state;
  bool get transferring => _transferring;
  ScanResult? get scan => _scan;
  String? get shareId => _shareId;

  /// §17.2: the kind of the current source (folder when there is none).
  ShareKind get kind =>
      _source == null ? ShareKind.folder : kindOf(_source!);

  ShareInfoMsg get shareInfo {
    final source = _source;
    final kind = source == null ? ShareKind.folder : kindOf(source);
    return ShareInfoMsg(
      shareId: _shareId,
      name: kind == ShareKind.files ? null : source?.rootName,
      state: _state,
      files: _scan?.files ?? 0,
      dirs: _scan?.dirs ?? 0,
      bytes: _scan?.bytes ?? 0,
      excluded: _scan?.excluded ?? 0,
      kind: kind,
    );
  }

  void bind(SecureSession session) {
    unbind();
    _session = session;
    _subscription = session.messages.listen(_onMessage);
  }

  void unbind() {
    _subscription?.cancel();
    _subscription = null;
    _session = null;
    _transferring = false;
    _cancelled = false;
    _cancelledSent = false;
    _sendingFile = false;
    _offerOpen = false;
    _ackWaiter?.complete();
    _ackWaiter = null;
  }

  /// §17.11-1: Android accepts `manifest_req` only while an offer is open.
  void openOffer() => _offerOpen = true;

  void closeOffer() => _offerOpen = false;

  Future<void> setSource(FileSource? source) async {
    _source = source;
    _scan = null;
    _byId = const {};
    _shareId = null;
    await rescan();
  }

  Future<void> rescan() async {
    final generation = ++_generation;
    final source = _source;
    if (source == null) {
      _state = ShareState.none;
      _scan = null;
      _shareId = null;
      _emit();
      return;
    }
    _state = ShareState.scanning;
    _emit();
    try {
      final result = await source.scan();
      if (generation != _generation) return;
      _scan = result;
      _byId = {for (final entry in result.entries) entry.i: entry};
      // §17.11-8: a file pick with nothing usable is an error, an empty
      // folder is still a valid (empty) share.
      if (kindOf(source) == ShareKind.files && result.files == 0) {
        _shareId = null;
        _state = ShareState.error;
      } else {
        _shareId = uuidV4();
        _state = ShareState.ready;
      }
      FdLog.info('scan', 'share_scanned', {
        'files': result.files,
        'bytes': result.bytes,
        'excluded': result.excluded,
      });
    } catch (e) {
      if (generation != _generation) return;
      FdLog.warn('scan', 'scan_failed', {'msg': '$e'});
      _scan = null;
      _byId = const {};
      _shareId = null;
      _state = ShareState.error;
    }
    _emit();
  }

  void emitShareInfo() => _emit();

  void _emit() {
    final info = shareInfo;
    final session = _session;
    if (announceShareInfo && session != null && !session.isClosed) {
      unawaited(session.send(info).catchError((Object _) {}));
    }
    onShareInfo?.call(info);
    onChanged?.call();
  }

  void _onMessage(Message message) {
    switch (message) {
      case ManifestReq():
        _guard(_handleManifest);
      case TransferBegin():
        _guard(() => _handleBegin(message));
      case FileHashReq():
        _guard(() => _handleHash(message));
      case FileReq():
        _guard(() => _handleFile(message));
      case Ack():
        _onAck(message);
      case TransferCancel():
        _guard(_handleCancel);
      case TransferEnd():
        // §5.4: the cancel state belongs to the transfer, and the peer's
        // `transfer_end` can arrive while a file is still streaming. Clearing
        // it here would let the send loop resume and emit chunks after
        // `transfer_cancelled`. Only the next `transfer_begin` clears it.
        _transferring = false;
        onChanged?.call();
      default:
        break;
    }
  }

  void _guard(Future<void> Function() body) {
    unawaited(body().catchError((Object e) {
      FdLog.warn('transfer', 'sender_error', {'msg': '$e'});
    }));
  }

  Future<void> _send(Message message) async {
    final session = _session;
    if (session == null || session.isClosed) {
      throw const FdError(FdErrorCode.CONN_LOST);
    }
    await session.send(message);
  }

  Future<void> _sendError(FdErrorCode code) async {
    try {
      await _send(ErrorMsg(code: code));
    } catch (_) {}
  }

  Future<void> _handleManifest() async {
    if (blocked) {
      await _sendError(FdErrorCode.RECV_BUSY);
      return;
    }
    if (requireOffer && !_offerOpen) {
      await _sendError(FdErrorCode.OFFER_EXPIRED);
      return;
    }
    onManifestRequested?.call();
    if (_source == null) {
      await _sendError(FdErrorCode.SHARE_NONE);
      return;
    }
    await rescan();
    final scan = _scan;
    final shareId = _shareId;
    if (_state != ShareState.ready || scan == null || shareId == null) {
      await _sendError(FdErrorCode.SHARE_NONE);
      return;
    }
    final kind = _source == null ? ShareKind.folder : kindOf(_source!);

    var page = 0;
    var batch = <ManifestEntry>[];
    var bytes = 0;
    Future<void> flush(bool last) async {
      await _send(ManifestPage(
        shareId: shareId,
        page: page++,
        entries: List<ManifestEntry>.of(batch),
        last: last,
        kind: kind,
      ));
      batch = <ManifestEntry>[];
      bytes = 0;
    }

    for (final entry in scan.entries) {
      final size = jsonEncode(entry.toJson()).length + 1;
      if (batch.isNotEmpty &&
          (batch.length >= 1000 || bytes + size > 512 * 1024 - 4096)) {
        await flush(false);
      }
      batch.add(entry);
      bytes += size;
    }
    await flush(true);
  }

  Future<void> _handleBegin(TransferBegin message) async {
    if (blocked) {
      await _sendError(FdErrorCode.RECV_BUSY);
      return;
    }
    if (message.shareId != _shareId) {
      await _sendError(FdErrorCode.SHARE_CHANGED);
      return;
    }
    _transferring = true;
    _cancelled = false;
    _cancelledSent = false;
    _acked = 0;
    onChanged?.call();
  }

  Future<void> _handleHash(FileHashReq message) async {
    if (message.shareId != _shareId) {
      await _sendError(FdErrorCode.SHARE_CHANGED);
      return;
    }
    final entry = _byId[message.i];
    final source = _source;
    if (entry == null || entry.d || source == null) {
      await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
      return;
    }
    try {
      final hash = await source.sha256(message.i);
      // §17.11-2: a hash that finishes after the cancel is discarded.
      if (_cancelled) return;
      await _send(FileHashMsg(i: message.i, sha256: hash));
    } catch (e) {
      if (_cancelled) return;
      _logReadFail(message.i, e);
      await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
    }
  }

  /// §11: a WARN line must not carry paths or URIs, so the message is masked.
  void _logReadFail(int id, Object error) {
    final text = error is FdError ? (error.message ?? '$error') : '$error';
    FdLog.warn('transfer', 'file_read_fail', {
      'i': id,
      'cls': '${error.runtimeType}',
      'msg': text
          .replaceAll(RegExp(r'(?:content|file)://\S*'), '…')
          .replaceAll(RegExp(r'[A-Za-z]:\\\S*'), '…')
          .replaceAll(RegExp(r'/(?:storage|sdcard|data|home|Users)/\S*'), '…'),
    });
  }

  Future<void> _handleFile(FileReq message) async {
    if (message.shareId != _shareId) {
      await _sendError(FdErrorCode.SHARE_CHANGED);
      return;
    }
    if (_sendingFile || _cancelled) return;

    final entry = _byId[message.i];
    final source = _source;
    if (entry == null || entry.d || source == null) {
      await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
      return;
    }

    // §7.2: a local file is opened to compare its size. A SAF source has no
    // local path; its size mismatch is caught after streaming (§17.5).
    final absPath = entry.absPath;
    if (absPath != null) {
      try {
        final length = await File(windowsLongPath(absPath)).length();
        if (length != entry.s) {
          await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_CHANGED));
          return;
        }
      } on FileSystemException {
        await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
        return;
      }
    }
    // §5.4: a cancel that landed while the size was checked wins.
    if (_cancelled) return;

    _sendingFile = true;
    try {
      await _send(FileStart(i: message.i, s: entry.s));
      final output = DigestSink();
      final digest = crypto.sha256.startChunkedConversion(output);
      var sent = 0;
      var aborted = false;

      await for (final chunk in source.openRead(message.i)) {
        if (_cancelled) {
          aborted = true;
          break;
        }
        await _waitWindow(sent + chunk.length);
        if (_cancelled) {
          aborted = true;
          break;
        }
        await _send(DataChunk(fileId: message.i, offset: sent, data: chunk));
        digest.add(chunk);
        sent += chunk.length;
      }

      // §5.4: a cancel that landed between the last chunk and the end must not
      // be followed by `file_end`.
      if (aborted || _cancelled) {
        await _sendCancelled();
        _finishTransfer();
        return;
      }
      if (sent != entry.s) {
        await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_CHANGED));
        return;
      }
      digest.close();
      await _send(FileEnd(i: message.i, sha256: digestHex(output)));
    } catch (e) {
      // §17.11-4: a stalled source read (TimeoutException) and any other
      // source failure become file_error so the receiver moves on.
      if (!_cancelled && !(e is FdError && e.code == FdErrorCode.CONN_LOST)) {
        _logReadFail(message.i, e);
        try {
          await _send(FileErrorMsg(
            i: message.i,
            code: FdErrorCode.FILE_READ_FAILED,
          ));
        } catch (_) {}
      }
    } finally {
      _sendingFile = false;
    }
  }

  Future<void> _waitWindow(int sent) async {
    const window = 16 * 1024 * 1024;
    while (sent - _acked > window) {
      if (_cancelled) return;
      _ackWaiter = Completer<void>();
      await _ackWaiter!.future;
    }
  }

  void _onAck(Ack message) {
    _acked = message.o;
    final waiter = _ackWaiter;
    _ackWaiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  Future<void> _handleCancel() async {
    _cancelled = true;
    final waiter = _ackWaiter;
    _ackWaiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
    // §17.11-2: answer within 1 s even while a hash is still running.
    await _sendCancelled();
    if (!_sendingFile) _finishTransfer();
  }

  Future<void> _sendCancelled() async {
    if (_cancelledSent) return;
    _cancelledSent = true;
    try {
      await _send(const TransferCancelled());
    } catch (_) {}
  }

  void _finishTransfer() {
    _transferring = false;
    _sendingFile = false;
    onChanged?.call();
  }
}
