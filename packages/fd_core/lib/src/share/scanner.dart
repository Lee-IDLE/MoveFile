import 'dart:convert';
import 'dart:io';

import '../log/log.dart';
import '../protocol/messages.dart';
import 'rel_path.dart';

class ScanResult {
  const ScanResult({
    required this.rootName,
    required this.entries,
    required this.files,
    required this.dirs,
    required this.bytes,
    required this.excluded,
  });

  final String rootName;
  final List<ManifestEntry> entries;
  final int files;
  final int dirs;
  final int bytes;
  final int excluded;
}

const Set<String> excludedNames = {'thumbs.db', 'desktop.ini'};

String shareRootName(String rootPath) {
  final normalized = rootPath.replaceAll('\\', '/');
  final trimmed = normalized.replaceFirst(RegExp(r'/+$'), '');
  final drive = RegExp(r'^([A-Za-z]):$').firstMatch(trimmed);
  if (drive != null) return 'Drive_${drive.group(1)!.toUpperCase()}';
  final index = trimmed.lastIndexOf('/');
  final name = index < 0 ? trimmed : trimmed.substring(index + 1);
  return sanitizeSegment(name);
}

int compareNames(String a, String b) {
  final na = nfcNormalize(a).toLowerCase();
  final nb = nfcNormalize(b).toLowerCase();
  final result = na.compareTo(nb);
  return result != 0 ? result : a.compareTo(b);
}

/// §17.11-5: renames duplicates with `numberedName`, keeping the given order.
/// Callers pass names already sorted by [compareNames].
List<String> dedupeSourceNames(List<String> names) {
  final sorted = List<String>.of(names);
  final used = <String>{};
  final result = <String>[];
  for (var index = 0; index < sorted.length; index++) {
    final original = sorted[index];
    final key = nfcNormalize(original).toLowerCase();
    if (used.add(key)) {
      result.add(original);
      continue;
    }
    final remaining = sorted
        .skip(index + 1)
        .map((name) => nfcNormalize(name).toLowerCase())
        .toSet();
    for (var n = 1;; n++) {
      final candidate = numberedName(original, n);
      final candidateKey = nfcNormalize(candidate).toLowerCase();
      if (!used.contains(candidateKey) && !remaining.contains(candidateKey)) {
        used.add(candidateKey);
        result.add(candidate);
        break;
      }
    }
  }
  return result;
}

/// §7.1 pre-order DFS scan. Runs synchronously; call it inside an isolate.
ScanResult scanDirectory(String rootPath) {
  final entries = <ManifestEntry>[];
  var nextId = 1;
  var files = 0;
  var dirs = 0;
  var bytes = 0;
  var excluded = 0;

  bool acceptRel(String rel) {
    if (!validateRelPath(rel) || utf8.encode(rel).length > 1024) {
      excluded++;
      FdLog.warn('scan', 'scan_excluded', {'path': rel});
      return false;
    }
    return true;
  }

  void walk(Directory dir, String prefix) {
    final List<FileSystemEntity> children;
    try {
      children = dir.listSync(followLinks: false);
    } on FileSystemException catch (e) {
      FdLog.warn('scan', 'scan_dir_unreadable', {'path': dir.path, 'msg': '$e'});
      return;
    }

    final fileEntities = <FileSystemEntity>[];
    final dirEntities = <FileSystemEntity>[];
    for (final entity in children) {
      final name = _nameOf(entity);
      if (entity is Link || excludedNames.contains(nfcNormalize(name).toLowerCase())) {
        excluded++;
        continue;
      }
      if (entity is File) {
        fileEntities.add(entity);
      } else if (entity is Directory) {
        dirEntities.add(entity);
      } else {
        excluded++;
      }
    }

    fileEntities.sort((a, b) => compareNames(_nameOf(a), _nameOf(b)));
    dirEntities.sort((a, b) => compareNames(_nameOf(a), _nameOf(b)));

    for (final entity in fileEntities) {
      final name = nfcNormalize(_nameOf(entity));
      final rel = joinRel(prefix, name);
      if (!acceptRel(rel)) continue;
      int size;
      try {
        size = (entity as File).lengthSync();
      } on FileSystemException catch (e) {
        excluded++;
        FdLog.warn('scan', 'scan_file_unreadable', {'path': rel, 'msg': '$e'});
        continue;
      }
      entries.add(ManifestEntry(i: nextId++, p: rel, d: false, s: size, absPath: entity.path));
      files++;
      bytes += size;
    }

    for (final entity in dirEntities) {
      final name = nfcNormalize(_nameOf(entity));
      final rel = joinRel(prefix, name);
      if (!acceptRel(rel)) continue;
      entries.add(ManifestEntry(i: nextId++, p: rel, d: true, s: 0, absPath: entity.path));
      dirs++;
      walk(entity as Directory, rel);
    }
  }

  walk(Directory(rootPath), '');
  return ScanResult(
    rootName: shareRootName(rootPath),
    entries: entries,
    files: files,
    dirs: dirs,
    bytes: bytes,
    excluded: excluded,
  );
}

String _nameOf(FileSystemEntity entity) {
  final path = entity.path.replaceAll('\\', '/');
  final trimmed = path.replaceFirst(RegExp(r'/+$'), '');
  final index = trimmed.lastIndexOf('/');
  return index < 0 ? trimmed : trimmed.substring(index + 1);
}
