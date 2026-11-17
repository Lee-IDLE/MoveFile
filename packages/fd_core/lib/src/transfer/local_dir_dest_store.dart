import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../protocol/error_codes.dart';
import '../share/rel_path.dart';
import '../util/digest_sink.dart';
import 'dest_store.dart';

/// dart:io DestStore. Used by tests and by the phase-3 Windows receiver.
class LocalDirDestStore implements DestStore {
  LocalDirDestStore(this.rootPath) : _base = rootPath;

  final String rootPath;

  /// Root directory used by all relative paths; set by [ensureRoot] (§9.2).
  String _base;

  String _abs(String rel) =>
      '$_base${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}';

  void _check(String rel) {
    if (!validateRelPath(rel)) {
      throw const FdError(FdErrorCode.DEST_INVALID_PATH);
    }
  }

  @override
  Future<int> freeBytes() async {
    // shortcut: dart:io has no statvfs, phase-3 Windows UI only, use a large value.
    return 1 << 40;
  }

  @override
  Future<String> ensureRoot(String rootName) async {
    _check(rootName);
    final existing = await stat(rootName);
    if (existing != null && existing.isDir) {
      _base = _abs(rootName);
      return rootName;
    }
    if (existing != null) {
      final unique = await uniqueName(rootName);
      await Directory(_abs(unique)).create();
      _base = _abs(unique);
      return nameOfRel(unique);
    }
    await Directory(_abs(rootName)).create();
    _base = _abs(rootName);
    return rootName;
  }

  @override
  Future<void> ensureDir(String rel) async {
    _check(rel);
    try {
      await Directory(_abs(rel)).create();
    } catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<DestStat?> stat(String rel) async {
    _check(rel);
    final path = await _resolve(rel);
    if (path == null) return null;
    final stat = await FileStat.stat(path);
    if (stat.type == FileSystemEntityType.notFound) return null;
    return DestStat(
      isDir: stat.type == FileSystemEntityType.directory,
      size: stat.size,
    );
  }

  @override
  Future<String> sha256(String rel) async {
    _check(rel);
    final path = await _resolve(rel);
    if (path == null) throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    try {
      final output = DigestSink();
      final input = crypto.sha256.startChunkedConversion(output);
      await for (final chunk in File(path).openRead()) {
        input.add(chunk);
      }
      input.close();
      return digestHex(output);
    } catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<String> uniqueName(String rel) async {
    _check(rel);
    if (await stat(rel) == null) return rel;
    final parent = parentOfRel(rel);
    final name = nameOfRel(rel);
    for (var n = 1;; n++) {
      final candidate = joinRel(parent, numberedName(name, n));
      if (await stat(candidate) == null) return candidate;
    }
  }

  @override
  Future<DestWriter> openWrite(String rel) async {
    _check(rel);
    try {
      return _LocalWriter(File(_abs(rel)).openWrite());
    } catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<void> rename(String fromRel, String toRel) async {
    _check(fromRel);
    _check(toRel);
    final from = await _resolve(fromRel);
    if (from == null) throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    try {
      await File(from).rename(_abs(toRel));
    } catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<void> delete(String rel) async {
    _check(rel);
    final path = await _resolve(rel);
    if (path == null) return;
    try {
      final stat = await FileStat.stat(path);
      if (stat.type == FileSystemEntityType.directory) {
        await Directory(path).delete();
      } else {
        await File(path).delete();
      }
    } on FileSystemException {
      // best effort: missing file is fine
    }
  }

  Future<String?> _resolve(String rel) async {
    if (rel.isEmpty) return _base;
    var current = _base;
    for (final segment in rel.split('/')) {
      final dir = Directory(current);
      if (!await dir.exists()) return null;
      String? found;
      try {
        await for (final entity in dir.list(followLinks: false)) {
          if (nfcNormalize(_baseName(entity.path)).toLowerCase() ==
              nfcNormalize(segment).toLowerCase()) {
            found = entity.path;
            break;
          }
        }
      } on FileSystemException {
        return null;
      }
      if (found == null) return null;
      current = found;
    }
    return current;
  }
}

String numberedName(String name, int n) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name ($n)';
  return '${name.substring(0, dot)} ($n)${name.substring(dot)}';
}

String _baseName(String path) {
  final normalized = path.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}

FdError _mapError(Object error) {
  if (error is FdError) return error;
  if (error is FileSystemException) {
    final code = error.osError?.errorCode;
    if (code == 28 || code == 112) {
      return const FdError(FdErrorCode.DEST_NO_SPACE, 'disk full');
    }
    if (code == 5 || code == 13) {
      return const FdError(FdErrorCode.DEST_NO_PERMISSION, 'access denied');
    }
  }
  return const FdError(FdErrorCode.FILE_WRITE_FAILED);
}

class _LocalWriter implements DestWriter {
  _LocalWriter(this._sink);

  final IOSink _sink;

  @override
  Future<void> write(Uint8List data) async {
    try {
      _sink.add(data);
      await _sink.flush();
    } catch (e) {
      throw _mapError(e);
    }
  }

  @override
  Future<void> close() async {
    try {
      await _sink.flush();
      await _sink.close();
    } catch (e) {
      throw _mapError(e);
    }
  }
}
