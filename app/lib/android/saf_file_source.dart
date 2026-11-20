import 'dart:convert';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';

import 'saf_channel.dart';

/// §17.5: the SAF calls a source needs, injectable for tests.
abstract class SafSourceApi {
  Future<List<Map<String, dynamic>>> childDocs(String parentDocUri);
  Future<Map<String, dynamic>?> queryDoc(String docUri);
  Future<String> sha256(String docUri);
  Future<int> openRead(String docUri);
  Future<Uint8List> read(int handle, int max);
  Future<void> closeRead(int handle);
}

class RealSafSourceApi implements SafSourceApi {
  const RealSafSourceApi();

  @override
  Future<List<Map<String, dynamic>>> childDocs(String parentDocUri) =>
      SafChannel.childDocs(parentDocUri);

  @override
  Future<Map<String, dynamic>?> queryDoc(String docUri) =>
      SafChannel.queryDoc(docUri);

  @override
  Future<String> sha256(String docUri) => SafChannel.sha256(docUri);

  @override
  Future<int> openRead(String docUri) => SafChannel.openRead(docUri);

  @override
  Future<Uint8List> read(int handle, int max) =>
      SafChannel.read(handle, max);

  @override
  Future<void> closeRead(int handle) => SafChannel.closeRead(handle);
}

const Duration _readTimeout = Duration(seconds: 30);

/// §17.5: a picked SAF folder tree (kind = folder).
class SafTreeSource implements FileSource, KindedSource {
  SafTreeSource({
    required this.treeUri,
    required this.label,
    this.api = const RealSafSourceApi(),
  }) : rootName = _rootNameFromLabel(label);

  final String treeUri;
  final String label;
  final SafSourceApi api;

  @override
  final String rootName;

  @override
  ShareKind get kind => ShareKind.folder;

  final Map<int, String> _byId = <int, String>{};

  @override
  Future<ScanResult> scan() async {
    _byId.clear();
    final entries = <ManifestEntry>[];
    var nextId = 1;
    var files = 0;
    var dirs = 0;
    var bytes = 0;
    var excluded = 0;

    void skip(String reason) {
      excluded++;
      FdLog.warn('scan', 'share_item_excluded', {'reason': reason});
    }

    Future<void> walk(String parentUri, String prefix) async {
      final List<Map<String, dynamic>> children;
      try {
        children = await api.childDocs(parentUri);
      } catch (_) {
        skip('list_failed');
        return;
      }

      final accepted = <({Map<String, dynamic> doc, String name})>[];
      for (final doc in children) {
        final isDir = doc['isDir'] == true;
        final name = nfcNormalize('${doc['name'] ?? ''}');
        if (name.isEmpty) {
          skip('invalid_name');
          continue;
        }
        if (excludedNames.contains(name.toLowerCase())) {
          skip('excluded_name');
          continue;
        }
        if (!validateRelPath(name)) {
          skip('invalid_name');
          continue;
        }
        final rel = joinRel(prefix, name);
        if (_utf8Length(rel) > 1024) {
          skip('too_long');
          continue;
        }
        if (!isDir) {
          final size = (doc['size'] as num?)?.toInt() ?? -1;
          if (size < 0) {
            skip('unknown_size');
            continue;
          }
          if (doc['virtual'] == true) {
            skip('virtual');
            continue;
          }
        }
        accepted.add((doc: doc, name: name));
      }

      // §7.1 order: files first, then directories, each name-sorted.
      accepted.sort((a, b) {
        final aDir = a.doc['isDir'] == true;
        final bDir = b.doc['isDir'] == true;
        if (aDir != bDir) return aDir ? 1 : -1;
        return compareNames(a.name, b.name);
      });
      // §17.11-5 resolves duplicates in name order, then the entries keep the
      // files-first order above.
      final byName = List<int>.generate(accepted.length, (index) => index)
        ..sort((a, b) => compareNames(accepted[a].name, accepted[b].name));
      final resolved = dedupeSourceNames(
        [for (final index in byName) accepted[index].name],
      );
      final names = List<String>.filled(accepted.length, '');
      for (var k = 0; k < byName.length; k++) {
        names[byName[k]] = resolved[k];
      }

      final subdirs = <({String uri, String rel})>[];
      for (var index = 0; index < accepted.length; index++) {
        final doc = accepted[index].doc;
        final rel = joinRel(prefix, names[index]);
        final uri = '${doc['uri']}';
        if (doc['isDir'] == true) {
          entries.add(ManifestEntry(i: nextId++, p: rel, d: true, s: 0));
          dirs++;
          subdirs.add((uri: uri, rel: rel));
        } else {
          final size = (doc['size'] as num?)?.toInt() ?? 0;
          final id = nextId++;
          entries.add(ManifestEntry(i: id, p: rel, d: false, s: size));
          _byId[id] = uri;
          files++;
          bytes += size;
        }
      }

      for (final sub in subdirs) {
        await walk(sub.uri, sub.rel);
      }
    }

    await walk(treeUri, '');
    return ScanResult(
      rootName: rootName,
      entries: entries,
      files: files,
      dirs: dirs,
      bytes: bytes,
      excluded: excluded,
    );
  }

  @override
  Stream<Uint8List> openRead(int id) async* {
    final uri = _byId[id];
    if (uri == null) throw const FdError(FdErrorCode.FILE_READ_FAILED);
    final handle = await api.openRead(uri);
    try {
      while (true) {
        final chunk = await api.read(handle, chunkSize).timeout(_readTimeout);
        if (chunk.isEmpty) break;
        yield chunk;
      }
    } finally {
      try {
        await api.closeRead(handle);
      } catch (_) {}
    }
  }

  @override
  Future<String> sha256(int id) async {
    final uri = _byId[id];
    if (uri == null) throw const FdError(FdErrorCode.FILE_READ_FAILED);
    return api.sha256(uri).timeout(_readTimeout);
  }
}

class PickedDoc {
  const PickedDoc({required this.uri, required this.name, required this.size});

  final String uri;
  final String name;
  final int size;
}

/// §17.5: picked SAF documents (kind = files).
class SafFilesSource implements FileSource, KindedSource {
  SafFilesSource(
    List<PickedDoc> docs, {
    this.api = const RealSafSourceApi(),
  }) : _docs = List<PickedDoc>.of(docs);

  final List<PickedDoc> _docs;
  final SafSourceApi api;

  final Map<int, String> _byId = <int, String>{};

  @override
  ShareKind get kind => ShareKind.files;

  @override
  String get rootName => '';

  @override
  Future<ScanResult> scan() async {
    _byId.clear();
    var excluded = 0;
    final picked = <({String uri, String name, int size})>[];

    void skip(String reason) {
      excluded++;
      FdLog.warn('scan', 'share_item_excluded', {'reason': reason});
    }

    for (final doc in _docs) {
      Map<String, dynamic>? info;
      try {
        info = await api.queryDoc(doc.uri);
      } catch (_) {
        info = null;
      }
      if (info == null) {
        skip('not_file');
        continue;
      }
      final size = (info['size'] as num?)?.toInt() ?? -1;
      if (size < 0) {
        skip('unknown_size');
        continue;
      }
      if (info['virtual'] == true) {
        skip('virtual');
        continue;
      }
      final name = nfcNormalize('${info['name'] ?? doc.name}');
      if (!validateRelPath(name)) {
        skip('invalid_name');
        continue;
      }
      picked.add((uri: doc.uri, name: name, size: size));
    }

    picked.sort((a, b) => compareNames(a.name, b.name));
    final names = dedupeSourceNames([for (final item in picked) item.name]);

    final entries = <ManifestEntry>[];
    var bytes = 0;
    for (var index = 0; index < picked.length; index++) {
      final item = picked[index];
      final id = index + 1;
      entries.add(ManifestEntry(i: id, p: names[index], d: false, s: item.size));
      _byId[id] = item.uri;
      bytes += item.size;
    }

    return ScanResult(
      rootName: '',
      entries: entries,
      files: entries.length,
      dirs: 0,
      bytes: bytes,
      excluded: excluded,
    );
  }

  @override
  Stream<Uint8List> openRead(int id) async* {
    final uri = _byId[id];
    if (uri == null) throw const FdError(FdErrorCode.FILE_READ_FAILED);
    final handle = await api.openRead(uri);
    try {
      while (true) {
        final chunk = await api.read(handle, chunkSize).timeout(_readTimeout);
        if (chunk.isEmpty) break;
        yield chunk;
      }
    } finally {
      try {
        await api.closeRead(handle);
      } catch (_) {}
    }
  }

  @override
  Future<String> sha256(int id) async {
    final uri = _byId[id];
    if (uri == null) throw const FdError(FdErrorCode.FILE_READ_FAILED);
    return api.sha256(uri).timeout(_readTimeout);
  }
}

int _utf8Length(String value) => utf8.encode(value).length;

String _rootNameFromLabel(String label) {
  final index = label.lastIndexOf('/');
  final raw = nfcNormalize(index < 0 ? label : label.substring(index + 1));
  final name = raw.replaceAll(RegExp(r'[\\:*?"<>|\x00-\x1F]'), '_');
  return name.isEmpty ? 'Phone_Folder' : name;
}
