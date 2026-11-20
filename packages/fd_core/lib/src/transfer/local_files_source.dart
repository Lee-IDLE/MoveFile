import 'dart:io';
import 'dart:typed_data';

import '../log/log.dart';
import '../protocol/error_codes.dart';
import '../protocol/messages.dart';
import '../share/rel_path.dart';
import '../share/scanner.dart';
import 'file_source.dart';

/// §17.3: a fixed list of picked files, no tree walk.
class LocalFilesSource implements FileSource, KindedSource {
  LocalFilesSource(List<String> absolutePaths)
      : _paths = List<String>.of(absolutePaths);

  final List<String> _paths;

  Map<int, ManifestEntry> _byId = const {};

  @override
  ShareKind get kind => ShareKind.files;

  @override
  String get rootName => '';

  @override
  Future<ScanResult> scan() async {
    var excluded = 0;
    final picked = <({String path, String name})>[];

    void skip(String reason) {
      excluded++;
      FdLog.warn('scan', 'share_item_excluded', {'reason': reason});
    }

    for (final path in _paths) {
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file) {
        skip('not_file');
        continue;
      }
      final name = nfcNormalize(_baseName(path));
      if (!validateRelPath(name)) {
        skip('invalid_name');
        continue;
      }
      picked.add((path: path, name: name));
    }

    picked.sort((a, b) => compareNames(a.name, b.name));
    final names = dedupeSourceNames([for (final item in picked) item.name]);

    final entries = <ManifestEntry>[];
    var files = 0;
    var bytes = 0;
    for (var index = 0; index < picked.length; index++) {
      final item = picked[index];
      int size;
      try {
        size = File(windowsLongPath(item.path)).lengthSync();
      } on FileSystemException {
        skip('not_file');
        continue;
      }
      files++;
      bytes += size;
      entries.add(ManifestEntry(
        i: index + 1,
        p: names[index],
        d: false,
        s: size,
        absPath: item.path,
      ));
    }

    _byId = {for (final entry in entries) entry.i: entry};
    return ScanResult(
      rootName: '',
      entries: entries,
      files: files,
      dirs: 0,
      bytes: bytes,
      excluded: excluded,
    );
  }

  ManifestEntry _entry(int id) {
    final entry = _byId[id];
    if (entry == null || entry.absPath == null) {
      throw const FdError(FdErrorCode.FILE_READ_FAILED);
    }
    return entry;
  }

  @override
  Stream<Uint8List> openRead(int id) => openLocalFile(_entry(id).absPath!);

  @override
  Future<String> sha256(int id) => sha256LocalFile(_entry(id).absPath!);
}

String _baseName(String path) {
  final normalized = path.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}
