import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../protocol/error_codes.dart';
import '../share/rel_path.dart';
import '../util/digest_sink.dart';
import 'dest_store.dart';
import 'file_source.dart';

final RegExp _tempFilePattern = RegExp(r'^\.fdtmp-\d+-[0-9a-f]{6}$');

/// dart:io DestStore. Used by tests and by the Windows receiver (§17.6).
class LocalDirDestStore implements DestStore, BaseRootStore {
  LocalDirDestStore(
    this.rootPath, {
    bool? windowsRules,
    this.markDownloaded = false,
  })  : _base = rootPath,
        _windowsRules = windowsRules ?? Platform.isWindows;

  final String rootPath;

  /// §17.6: reserved device names and trailing dots/spaces are rejected.
  final bool _windowsRules;

  /// §17.11-12: writes the Zone.Identifier stream after each rename.
  final bool markDownloaded;

  /// Root directory used by all relative paths; set by [ensureRoot] (§9.2).
  String _base;

  final Set<String> _cleaned = <String>{};

  String _abs(String rel) => rel.isEmpty
      ? _base
      : '$_base${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}';

  String _path(String rel) => windowsLongPath(_abs(rel));

  void _check(String rel) {
    final valid = _windowsRules ? validateWindowsRelPath(rel) : validateRelPath(rel);
    if (!valid) {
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
    try {
      _check(rootName);
      final existing = await stat(rootName);
      if (existing != null && existing.isDir) {
        _base = _abs(rootName);
        return rootName;
      }
      if (existing != null) {
        final unique = await uniqueName(rootName);
        await Directory(_path(unique)).create(recursive: true);
        _base = _abs(unique);
        return nameOfRel(unique);
      }
      await Directory(_path(rootName)).create(recursive: true);
      _base = _abs(rootName);
      return rootName;
    } catch (e) {
      if (e is FdError && e.code == FdErrorCode.DEST_NO_SPACE) rethrow;
      throw const FdError(FdErrorCode.RECV_DIR_UNAVAILABLE, 'root unavailable');
    }
  }

  @override
  Future<void> useBaseAsRoot() async {
    try {
      await Directory(windowsLongPath(rootPath)).create(recursive: true);
    } catch (e) {
      throw const FdError(FdErrorCode.RECV_DIR_UNAVAILABLE, 'root unavailable');
    }
    _base = rootPath;
  }

  @override
  Future<void> ensureDir(String rel) async {
    _check(rel);
    try {
      await Directory(_path(rel)).create();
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
      return _LocalWriter(File(_path(rel)).openWrite());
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
    final to = _path(toRel);
    try {
      await File(from).rename(to);
    } catch (e) {
      throw _mapError(e);
    }
    if (markDownloaded) _markDownloaded(to);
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

  /// §17.11-11: only our own temp names are cleaned, never a user file.
  void _cleanTemp(Directory dir) {
    if (!_cleaned.add(dir.path)) return;
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        if (!_tempFilePattern.hasMatch(_baseName(entity.path))) continue;
        try {
          entity.deleteSync();
        } catch (_) {}
      }
    } on FileSystemException {
      // unreadable directory: nothing to clean
    }
  }

  Future<String?> _resolve(String rel) async {
    if (rel.isEmpty) return _base;
    var current = _base;
    for (final segment in rel.split('/')) {
      final dir = Directory(windowsLongPath(current));
      if (!await dir.exists()) return null;
      _cleanTemp(dir);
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

  /// §17.11-12: best effort; FAT/exFAT has no ADS and that is fine.
  void _markDownloaded(String path) {
    try {
      File('$path:Zone.Identifier')
          .writeAsStringSync('[ZoneTransfer]\r\nZoneId=3\r\n', flush: true);
    } catch (_) {}
  }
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
    if (code == 28 || code == 112 || code == 39) {
      return const FdError(FdErrorCode.DEST_NO_SPACE, 'disk full');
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
