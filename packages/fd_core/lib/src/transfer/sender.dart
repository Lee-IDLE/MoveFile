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

/// Server-side share state and file serving (§7.2). One instance per server,
/// bound to the active session.
class Sender {
  Sender({this.onShareInfo, this.onChanged});

  void Function(ShareInfoMsg info)? onShareInfo;
  void Function()? onChanged;

  FileSource? _source;
  SecureSession? _session;
  StreamSubscription<Message>? _subscription;
  ScanResult? _scan;
  Map<int, ManifestEntry> _byId = const {};
  String? _shareId;
  ShareState _state = ShareState.none;
  bool _transferring = false;
  bool _cancelled = false;
  bool _sendingFile = false;
  int _acked = 0;
  int _generation = 0;
  Completer<void>? _ackWaiter;

  ShareState get state => _state;
  bool get transferring => _transferring;
  ScanResult? get scan => _scan;
  String? get shareId => _shareId;

  ShareInfoMsg get shareInfo => ShareInfoMsg(
        shareId: _shareId,
        name: _source?.rootName,
        state: _state,
        files: _scan?.files ?? 0,
        dirs: _scan?.dirs ?? 0,
        bytes: _scan?.bytes ?? 0,
        excluded: _scan?.excluded ?? 0,
      );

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
    _sendingFile = false;
    _ackWaiter?.complete();
    _ackWaiter = null;
  }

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
      _shareId = uuidV4();
      _state = ShareState.ready;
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
    if (session != null && !session.isClosed) {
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
        _transferring = false;
        _cancelled = false;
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

    var page = 0;
    var batch = <ManifestEntry>[];
    var bytes = 0;
    Future<void> flush(bool last) async {
      await _send(ManifestPage(
        shareId: shareId,
        page: page++,
        entries: List<ManifestEntry>.of(batch),
        last: last,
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
    if (message.shareId != _shareId) {
      await _sendError(FdErrorCode.SHARE_CHANGED);
      return;
    }
    _transferring = true;
    _cancelled = false;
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
      await _send(FileHashMsg(i: message.i, sha256: hash));
    } catch (_) {
      await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
    }
  }

  Future<void> _handleFile(FileReq message) async {
    if (message.shareId != _shareId) {
      await _sendError(FdErrorCode.SHARE_CHANGED);
      return;
    }
    if (_sendingFile) return;

    final entry = _byId[message.i];
    final source = _source;
    if (entry == null || entry.d || entry.absPath == null || source == null) {
      await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
      return;
    }

    try {
      final length = await File(windowsLongPath(entry.absPath!)).length();
      if (length != entry.s) {
        await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_CHANGED));
        return;
      }
    } on FileSystemException {
      await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
      return;
    }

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

      if (aborted) {
        await _send(const TransferCancelled());
        _finishTransfer();
        return;
      }
      if (sent != entry.s) {
        await _send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_CHANGED));
        return;
      }
      digest.close();
      await _send(FileEnd(i: message.i, sha256: digestHex(output)));
    } on FdError catch (e) {
      if (e.code != FdErrorCode.CONN_LOST) {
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
    if (!_sendingFile) {
      await _send(const TransferCancelled());
      _finishTransfer();
    }
  }

  void _finishTransfer() {
    _transferring = false;
    _cancelled = false;
    _sendingFile = false;
    onChanged?.call();
  }
}
