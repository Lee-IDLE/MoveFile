import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';

import 'saf_channel.dart';

/// DestStore backed by the Android SAF channel (§9.3).
class SafDestStore implements DestStore, BaseRootStore {
  SafDestStore(this.treeUri);

  final String treeUri;

  static final RegExp _tempFilePattern = RegExp(r'^\.fdtmp-\d+-[0-9a-f]{6}$');

  String? _rootUri;
  final Map<String, String> _dirUris = <String, String>{};
  final Map<String, List<Map<String, dynamic>>> _children =
      <String, List<Map<String, dynamic>>>{};
  final Set<String> _cleaned = <String>{};

  @override
  Future<int> freeBytes() async => await SafChannel.freeBytes(treeUri) ?? 0;

  @override
  Future<String> ensureRoot(String rootName) async {
    final entries = await _list(treeUri);
    final existing = _find(entries, rootName);
    if (existing != null && existing['isDir'] == true) {
      _rootUri = '${existing['uri']}';
      _dirUris[''] = _rootUri!;
      return '${existing['name']}';
    }
    if (existing != null) {
      final unique = await uniqueName(rootName);
      final uri = await SafChannel.createDir(treeUri, nameOfRel(unique));
      _rootUri = uri;
      _dirUris[''] = uri;
      _invalidate(treeUri);
      return nameOfRel(unique);
    }
    final uri = await SafChannel.createDir(treeUri, rootName);
    _rootUri = uri;
    _dirUris[''] = uri;
    _invalidate(treeUri);
    return rootName;
  }

  @override
  Future<void> useBaseAsRoot() async {
    // §17.3: no new folder; the picked files land in the storage root.
    _rootUri = treeUri;
    _dirUris[''] = treeUri;
    await _list(treeUri);
  }

  @override
  Future<void> ensureDir(String rel) async {
    final parent = await _parentUri(rel);
    final uri = await SafChannel.createDir(parent, nameOfRel(rel));
    _dirUris[rel] = uri;
    _invalidate(parent);
  }

  @override
  Future<DestStat?> stat(String rel) async {
    final parent = await _parentUri(rel);
    final entry = _find(await _list(parent), nameOfRel(rel));
    if (entry == null) return null;
    return DestStat(
      isDir: entry['isDir'] == true,
      size: (entry['size'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<String> sha256(String rel) async {
    final uri = await _docUri(rel);
    if (uri == null) throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    return SafChannel.sha256(uri);
  }

  @override
  Future<String> uniqueName(String rel) async {
    final parent = await _parentUri(rel);
    final names = (await _list(parent))
        .map((entry) => nfcNormalize('${entry['name']}').toLowerCase())
        .toSet();
    final name = nameOfRel(rel);
    for (var n = 1;; n++) {
      final candidate = numberedName(name, n);
      if (!names.contains(nfcNormalize(candidate).toLowerCase())) {
        return joinRel(parentOfRel(rel), candidate);
      }
    }
  }

  @override
  Future<DestWriter> openWrite(String rel) async {
    final parent = await _parentUri(rel);
    final name = nameOfRel(rel);
    final created = await SafChannel.createFile(parent, name);
    _invalidate(parent);
    final uri = '${created['uri']}';
    if ('${created['name']}' != name) {
      // SAF may return a different name (§9.3): drop the doc and fail the file.
      try {
        await SafChannel.delete(uri);
      } catch (_) {}
      throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    }
    final handle = await SafChannel.openWrite(uri);
    return _SafWriter(handle);
  }

  @override
  Future<void> rename(String fromRel, String toRel) async {
    final uri = await _docUri(fromRel);
    if (uri == null) throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    final name = nameOfRel(toRel);
    final renamed = await SafChannel.rename(uri, name);
    final parent = await _parentUri(fromRel);
    _invalidate(parent);
    if ('${renamed['name']}' != name) {
      throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    }
  }

  @override
  Future<void> delete(String rel) async {
    final uri = await _docUri(rel);
    if (uri == null) return;
    try {
      await SafChannel.delete(uri);
    } on FdError {
      return;
    }
    final parent = await _parentUri(rel);
    _invalidate(parent);
    _dirUris.remove(rel);
  }

  Future<String> _parentUri(String rel) async {
    final parent = parentOfRel(rel);
    if (parent.isEmpty) {
      final root = _rootUri;
      if (root == null) throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
      return root;
    }
    final cached = _dirUris[parent];
    if (cached != null) return cached;
    final grandParent = await _parentUri(parent);
    final entry = _find(await _list(grandParent), nameOfRel(parent));
    if (entry == null || entry['isDir'] != true) {
      throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    }
    final uri = '${entry['uri']}';
    _dirUris[parent] = uri;
    return uri;
  }

  Future<String?> _docUri(String rel) async {
    if (rel.isEmpty) return _rootUri;
    final parent = await _parentUri(rel);
    final entry = _find(await _list(parent), nameOfRel(rel));
    return entry == null ? null : '${entry['uri']}';
  }

  Future<List<Map<String, dynamic>>> _list(String parentUri) async {
    final cached = _children[parentUri];
    if (cached != null) return cached;
    var entries = await SafChannel.childDocs(parentUri);
    if (_cleaned.add(parentUri)) {
      // §17.11-11: only our own temp names, never a user file.
      final stale = entries
          .where((entry) =>
              entry['isDir'] != true &&
              _tempFilePattern.hasMatch('${entry['name']}'))
          .toList();
      for (final entry in stale) {
        try {
          await SafChannel.delete('${entry['uri']}');
        } catch (_) {}
      }
      if (stale.isNotEmpty) {
        entries = entries
            .where((entry) => !stale.contains(entry))
            .toList();
      }
    }
    _children[parentUri] = entries;
    return entries;
  }

  void _invalidate(String parentUri) => _children.remove(parentUri);

  static Map<String, dynamic>? _find(
    List<Map<String, dynamic>> entries,
    String name,
  ) {
    final key = nfcNormalize(name).toLowerCase();
    for (final entry in entries) {
      if (nfcNormalize('${entry['name']}').toLowerCase() == key) return entry;
    }
    return null;
  }
}

class _SafWriter implements DestWriter {
  _SafWriter(this._handle);

  final int _handle;

  @override
  Future<void> write(Uint8List data) => SafChannel.write(_handle, data);

  @override
  Future<void> close() => SafChannel.closeWrite(_handle);
}
