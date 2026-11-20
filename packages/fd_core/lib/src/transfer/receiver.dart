import 'dart:async';
import 'dart:collection';

import 'package:crypto/crypto.dart' as crypto;

import '../protocol/error_codes.dart';
import '../protocol/messages.dart';
import '../session/secure_session.dart';
import '../share/rel_path.dart';
import '../util/bytes.dart';
import '../util/digest_sink.dart';
import 'dest_store.dart';
import 'progress.dart';

class _CancelSignal implements Exception {
  const _CancelSignal();
}

class _AbortSignal implements Exception {
  const _AbortSignal(this.code);

  final FdErrorCode code;
}

class _FileFailed implements Exception {
  const _FileFailed(this.code);

  final FdErrorCode code;
}

class _Sample {
  const _Sample(this.time, this.bytes);

  final DateTime time;
  final int bytes;
}

class _Inbox {
  final Queue<Message> _queue = Queue<Message>();
  Completer<void>? _signal;
  FdError? _closed;
  bool _interrupted = false;

  void add(Message message) {
    _queue.add(message);
    _wake();
  }

  void close(FdError error) {
    _closed = error;
    _wake();
  }

  void interrupt() {
    _interrupted = true;
    _wake();
  }

  void resume() => _interrupted = false;

  void _wake() {
    final signal = _signal;
    _signal = null;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  Future<Message> next({Duration? timeout}) async {
    while (_queue.isEmpty) {
      if (_closed != null) throw _closed!;
      if (_interrupted) throw const _CancelSignal();
      _signal ??= Completer<void>();
      final signal = _signal!;
      if (timeout == null) {
        await signal.future;
      } else {
        await signal.future.timeout(timeout);
      }
    }
    if (_interrupted) throw const _CancelSignal();
    return _queue.removeFirst();
  }
}

/// Pull-driven receiving side (§7.4).
class Receiver {
  Receiver({
    required this.session,
    required this.destStore,
    required this.conflictPolicy,
    required this.shareInfo,
    this.onProgress,
    this.progressInterval = const Duration(milliseconds: 500),
    this.cancelGraceCloses = true,
  });

  final SecureSession session;
  final DestStore destStore;
  final ConflictPolicy conflictPolicy;
  final ShareInfoMsg shareInfo;
  final Duration progressInterval;

  /// §17.11-2: false = never close the session when the cancel handshake
  /// times out (Windows reverse receive).
  final bool cancelGraceCloses;
  void Function(TransferProgress progress)? onProgress;

  final _Inbox _inbox = _Inbox();
  final List<_Sample> _samples = <_Sample>[];
  final List<TransferFailure> _failures = <TransferFailure>[];
  final Map<String, String> _dirMap = {'': ''};
  final Map<String, FdErrorCode> _failedDirs = <String, FdErrorCode>{};

  StreamSubscription<Message>? _subscription;
  Timer? _timer;
  Timer? _progressTimer;
  DateTime? _lastProgressSent;
  String? _shareId;
  String? _currentTmp;
  String? _currentPath;
  int _currentReceived = 0;
  int _ok = 0;
  int _skipped = 0;
  int _failed = 0;
  int _totalFiles = 0;
  int _totalBytes = 0;
  int _doneBytes = 0;
  int _totalReceived = 0;
  bool _cancelling = false;
  bool _begun = false;
  bool _done = false;
  ShareKind _kind = ShareKind.folder;

  Future<TransferResult> run() async {
    final stopwatch = Stopwatch()..start();
    _subscription = session.messages.listen(_inbox.add);
    unawaited(session.closed.then((error) {
      if (!_done) _inbox.close(error ?? const FdError(FdErrorCode.CONN_LOST));
    }));
    _samples.add(_Sample(DateTime.now(), 0));
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    _progressTimer = Timer.periodic(
      progressInterval,
      (_) => unawaited(_sendProgress()),
    );
    try {
      return await _run(stopwatch);
    } on _CancelSignal {
      return await _finishCancel(stopwatch);
    } on _AbortSignal catch (abort) {
      await _cleanupTemp();
      final result = _result(TransferOutcome.failed, stopwatch, code: abort.code);
      await _sendEnd(result);
      return result;
    } on FdError catch (error) {
      await _cleanupTemp();
      return _result(TransferOutcome.failed, stopwatch, code: error.code);
    } catch (_) {
      await _cleanupTemp();
      return _result(TransferOutcome.failed, stopwatch, code: FdErrorCode.INTERNAL);
    } finally {
      _done = true;
      _timer?.cancel();
      _progressTimer?.cancel();
      await _subscription?.cancel();
    }
  }

  void cancel() {
    if (_cancelling || _done) return;
    _cancelling = true;
    _inbox.interrupt();
    unawaited(session.send(const TransferCancel()).catchError((Object _) {}));
  }

  /// True once `transfer_begin` was sent (§17.6-4 fallback in the controller).
  bool get begun => _begun;

  Future<TransferResult> _run(Stopwatch stopwatch) async {
    await session.send(const ManifestReq());

    final entries = <ManifestEntry>[];
    var info = shareInfo;
    while (true) {
      _checkCancel();
      final message = await _inbox.next();
      if (message is ShareInfoMsg) {
        if (message.state == ShareState.scanning) continue;
        if (message.state != ShareState.ready) {
          throw const FdError(FdErrorCode.SHARE_NONE);
        }
        info = message;
        continue;
      }
      if (message is ManifestPage) {
        _shareId ??= message.shareId;
        // §17.2-3: the first page decides how the root is created.
        if (entries.isEmpty) _kind = message.kind;
        entries.addAll(message.entries);
        if (message.last) break;
        continue;
      }
      if (message is ErrorMsg) throw FdError(message.code);
      throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
    }

    _shareId ??= info.shareId;
    final shareId = _shareId;
    if (shareId == null) throw const FdError(FdErrorCode.PROTO_BAD_FRAME);

    _totalFiles = entries.where((e) => !e.d).length;
    _totalBytes = entries.where((e) => !e.d).fold(0, (sum, e) => sum + e.s);

    if (_kind == ShareKind.files) {
      // §17.3: picked files land directly in the storage root.
      final store = destStore;
      if (store is! BaseRootStore) {
        throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
      }
      await (store as BaseRootStore).useBaseAsRoot();
    } else {
      final rawName = info.name ?? 'PC_Folder';
      final rootName = validateRelPath(rawName) ? rawName : 'PC_Folder';
      await destStore.ensureRoot(rootName);
    }

    await session.send(TransferBegin(
      shareId: shareId,
      files: _totalFiles,
      bytes: _totalBytes,
    ));
    _begun = true;

    for (final entry in entries) {
      _checkCancel();
      if (entry.d) {
        await _handleDir(entry);
      } else {
        try {
          await _handleFile(entry, shareId);
        } on _FileFailed catch (failure) {
          _recordFailure(entry.p, failure.code, entry.s);
        }
      }
    }

    final outcome = _failed == 0 && _failedDirs.isEmpty
        ? TransferOutcome.completed
        : (_ok + _skipped > 0 || _failedDirs.isNotEmpty
            ? TransferOutcome.partial
            : TransferOutcome.failed);
    final code = outcome == TransferOutcome.failed && _failures.isNotEmpty
        ? _failures.last.code
        : null;
    final result = _result(outcome, stopwatch, code: code);
    _progressTimer?.cancel();
    await _flushProgress();
    await _sendEnd(result);
    return result;
  }

  Future<void> _handleDir(ManifestEntry entry) async {
    // §17.11-9: a files share has no directories.
    if (_kind == ShareKind.files || !validateRelPath(entry.p)) {
      _failDir(entry, FdErrorCode.DEST_INVALID_PATH);
      return;
    }
    final parent = parentOfRel(entry.p);
    final parentFailure = _failedDirs[parent];
    if (parentFailure != null) {
      _failDir(entry, parentFailure);
      return;
    }
    final parentDest = _dirMap[parent];
    if (parentDest == null) {
      _failDir(entry, FdErrorCode.DEST_INVALID_PATH);
      return;
    }
    final dest = joinRel(parentDest, nameOfRel(entry.p));
    try {
      final stat = await destStore.stat(dest);
      if (stat == null) {
        await destStore.ensureDir(dest);
        _dirMap[entry.p] = dest;
      } else if (stat.isDir) {
        _dirMap[entry.p] = dest;
      } else {
        final unique = await destStore.uniqueName(dest);
        await destStore.ensureDir(unique);
        _dirMap[entry.p] = unique;
      }
    } on FdError catch (error) {
      if (_isAbort(error.code)) throw _AbortSignal(error.code);
      _failDir(entry, error.code);
    } catch (_) {
      _failDir(entry, FdErrorCode.FILE_WRITE_FAILED);
    }
  }

  /// §17.11-6: a failed directory is listed itself; its files follow.
  void _failDir(ManifestEntry entry, FdErrorCode code) {
    _failedDirs[entry.p] = code;
    _failures.add(TransferFailure(path: entry.p, code: code));
  }

  Future<void> _handleFile(ManifestEntry entry, String shareId) async {
    if (!validateRelPath(entry.p)) {
      throw const _FileFailed(FdErrorCode.DEST_INVALID_PATH);
    }
    if (_kind == ShareKind.files && entry.p.contains('/')) {
      throw const _FileFailed(FdErrorCode.DEST_INVALID_PATH);
    }
    final parent = parentOfRel(entry.p);
    final parentFailure = _failedDirs[parent];
    if (parentFailure != null) throw _FileFailed(parentFailure);
    final parentDest = _dirMap[parent];
    if (parentDest == null) throw const _FileFailed(FdErrorCode.DEST_INVALID_PATH);

    var target = joinRel(parentDest, nameOfRel(entry.p));
    var replaceExisting = false;

    final existing = await _store(() => destStore.stat(target));

    if (existing != null) {
      if (existing.isDir) {
        target = await _store(() => destStore.uniqueName(target));
      } else {
        var conflict = existing.size != entry.s;
        if (!conflict) {
          final remote = await _remoteHash(entry.i, shareId);
          String? local;
          try {
            local = await destStore.sha256(target);
          } catch (_) {}
          if (local != null && local == remote) {
            _skipped++;
            _doneBytes += entry.s;
            return;
          }
          conflict = true;
        }
        if (conflict) {
          if (conflictPolicy == ConflictPolicy.overwrite) {
            replaceExisting = true;
          } else {
            target = await _store(() => destStore.uniqueName(target));
          }
        }
      }
    }

    await _transfer(entry, shareId, target, replaceExisting);
  }

  /// Runs a store call and turns its `FdError` into a per-entry failure (§17.6).
  Future<T> _store<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on FdError catch (error) {
      if (_isAbort(error.code)) throw _AbortSignal(error.code);
      throw _FileFailed(error.code);
    }
  }

  Future<String> _remoteHash(int id, String shareId) async {
    await session.send(FileHashReq(shareId: shareId, i: id));
    final message = await _inbox.next();
    if (message is FileHashMsg && message.i == id) return message.sha256;
    if (message is FileErrorMsg && message.i == id) throw _FileFailed(message.code);
    if (message is ErrorMsg) throw _AbortSignal(message.code);
    if (message is TransferCancelled) throw const _CancelSignal();
    throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
  }

  Future<void> _transfer(
    ManifestEntry entry,
    String shareId,
    String target,
    bool replaceExisting,
  ) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final tmp = joinRel(
        parentOfRel(target),
        '.fdtmp-${entry.i}-${hexEncode(randomBytes(3))}',
      );
      _currentTmp = tmp;
      _currentPath = entry.p;
      _currentReceived = 0;
      DestWriter? writer;
      try {
        await session.send(FileReq(shareId: shareId, i: entry.i));
        final start = await _expectStart(entry.i);
        writer = await destStore.openWrite(tmp);
        final output = DigestSink();
        final digest = crypto.sha256.startChunkedConversion(output);
        var received = 0;
        var lastAck = 0;
        FileEnd? end;

        while (end == null) {
          final message = await _inbox.next();
          if (message is DataChunk) {
            if (message.fileId != entry.i || message.offset != received) {
              throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
            }
            await writer.write(message.data);
            digest.add(message.data);
            received += message.data.length;
            _currentReceived = received;
            _noteBytes(message.data.length);
            if (received - lastAck >= 4 * 1024 * 1024) {
              lastAck = received;
              await session.send(Ack(i: entry.i, o: received));
            }
            continue;
          }
          if (message is FileEnd) {
            if (message.i != entry.i) {
              throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
            }
            end = message;
            break;
          }
          if (message is FileErrorMsg) {
            if (message.i != entry.i) {
              throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
            }
            throw _FileFailed(message.code);
          }
          if (message is ErrorMsg) throw _AbortSignal(message.code);
          if (message is TransferCancelled) {
            if (_cancelling) throw const _CancelSignal();
            throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
          }
          throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
        }

        if (received != start.s) throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
        await writer.close();
        writer = null;
        await session.send(Ack(i: entry.i, o: received));
        digest.close();
        final localHash = digestHex(output);

        if (localHash != end.sha256) {
          await destStore.delete(tmp);
          _currentTmp = null;
          _currentReceived = 0;
          if (attempt == 0) continue;
          throw const _FileFailed(FdErrorCode.FILE_HASH_MISMATCH);
        }

        if (replaceExisting) await destStore.delete(target);
        await destStore.rename(tmp, target);
        _currentTmp = null;
        _currentReceived = 0;
        _ok++;
        _doneBytes += entry.s;
        return;
      } catch (error) {
        try {
          await writer?.close();
        } catch (_) {}
        writer = null;
        try {
          await destStore.delete(tmp);
        } catch (_) {}
        _currentTmp = null;
        _currentReceived = 0;
        if (error is _FileFailed || error is _AbortSignal || error is _CancelSignal) {
          rethrow;
        }
        if (error is FdError) {
          if (_isAbort(error.code)) throw _AbortSignal(error.code);
          if (error.code == FdErrorCode.PROTO_BAD_FRAME ||
              error.code == FdErrorCode.CONN_LOST) {
            rethrow;
          }
          throw _FileFailed(error.code);
        }
        throw const _FileFailed(FdErrorCode.FILE_WRITE_FAILED);
      }
    }
  }

  Future<FileStart> _expectStart(int id) async {
    final message = await _inbox.next();
    if (message is FileStart && message.i == id) return message;
    if (message is FileErrorMsg && message.i == id) throw _FileFailed(message.code);
    if (message is ErrorMsg) throw _AbortSignal(message.code);
    if (message is TransferCancelled) throw const _CancelSignal();
    throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
  }

  Future<TransferResult> _finishCancel(Stopwatch stopwatch) async {
    if (!_begun) {
      await _cleanupTemp();
      return _result(TransferOutcome.cancelled, stopwatch, code: FdErrorCode.CANCELLED);
    }
    _inbox.resume();
    var acknowledged = false;
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    try {
      while (true) {
        final remaining = deadline.difference(DateTime.now());
        if (remaining <= Duration.zero) break;
        final message = await _inbox.next(timeout: remaining);
        if (message is TransferCancelled) {
          acknowledged = true;
          break;
        }
      }
    } on TimeoutException {
      // fall through to bye
    } on FdError {
      // session already gone
    }
    await _cleanupTemp();
    if (!acknowledged && cancelGraceCloses) {
      try {
        await session.send(const Bye(reason: 'cancel'));
      } catch (_) {}
      try {
        await session.close();
      } catch (_) {}
    }
    final result = _result(TransferOutcome.cancelled, stopwatch, code: FdErrorCode.CANCELLED);
    await _sendEnd(result);
    return result;
  }

  void _checkCancel() {
    if (_cancelling) throw const _CancelSignal();
  }

  Future<void> _cleanupTemp() async {
    final tmp = _currentTmp;
    _currentTmp = null;
    if (tmp == null) return;
    try {
      await destStore.delete(tmp);
    } catch (_) {}
  }

  Future<void> _sendEnd(TransferResult result) async {
    try {
      await session.send(TransferEnd(
        result: result.outcome,
        ok: result.ok,
        skipped: result.skipped,
        failed: result.failed,
        code: result.code,
        // §17.2(5): the first 50 failures, in processing order.
        failures: _failures.take(50).toList(),
      ));
    } catch (_) {}
  }

  void _recordFailure(String path, FdErrorCode code, int size) {
    _failed++;
    _doneBytes += size;
    _currentReceived = 0;
    _currentPath = null;
    _failures.add(TransferFailure(path: path, code: code, size: size));
  }

  void _noteBytes(int count) {
    _totalReceived += count;
  }

  void _tick() {
    if (_done) return;
    _samples.add(_Sample(DateTime.now(), _totalReceived));
    onProgress?.call(_progress());
  }

  Future<void> _sendProgress() async {
    if (_done || !_begun) return;
    final progress = _progress();
    try {
      await session.send(ProgressMsg(
        doneFiles: _ok + _skipped + _failed,
        doneBytes: _doneBytes + _currentReceived,
        skippedFiles: _skipped,
        failedFiles: _failed,
        totalFiles: _totalFiles,
        totalBytes: _totalBytes,
        current: _currentPath,
        bps: progress.bps,
      ));
      _lastProgressSent = DateTime.now();
    } catch (_) {}
  }

  /// Reports the final totals in the same cadence as the periodic messages, so
  /// the last `progress` always matches the result (§7.4).
  Future<void> _flushProgress() async {
    final last = _lastProgressSent;
    if (last != null) {
      final wait = progressInterval - DateTime.now().difference(last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    await _sendProgress();
  }

  TransferProgress _progress() => TransferProgress(
        totalFiles: _totalFiles,
        totalBytes: _totalBytes,
        doneFiles: _ok + _skipped + _failed,
        skippedFiles: _skipped,
        failedFiles: _failed,
        processedBytes: _doneBytes + _currentReceived,
        currentPath: _currentPath,
        currentReceived: _currentReceived,
        bps: _bps(),
      );

  int _bps() {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 3));
    _samples.removeWhere((sample) => sample.time.isBefore(cutoff));
    if (_samples.length < 2) return 0;
    final first = _samples.first;
    final last = _samples.last;
    final millis = last.time.difference(first.time).inMilliseconds;
    if (millis <= 0) return 0;
    // A sub-second window turns the first chunk into a garbage rate (37 B/s ⇒
    // 10120분 ETA), so no speed/ETA until 1 s and 1 MiB of samples exist.
    if (millis < 1000 || _totalReceived < 1024 * 1024) return 0;
    return ((last.bytes - first.bytes) * 1000 / millis).round();
  }

  TransferResult _result(
    TransferOutcome outcome,
    Stopwatch stopwatch, {
    FdErrorCode? code,
  }) =>
      TransferResult(
        outcome: outcome,
        ok: _ok,
        skipped: _skipped,
        failed: _failed,
        totalBytes: _totalBytes,
        duration: stopwatch.elapsed,
        failures: List<TransferFailure>.unmodifiable(_failures),
        code: code,
      );
}

bool _isAbort(FdErrorCode code) =>
    code == FdErrorCode.DEST_NO_SPACE || code == FdErrorCode.DEST_NO_PERMISSION;
