import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fd_core/fd_core.dart';

class _Node {
  _Node({required this.isDir, required this.path, this.data});

  final bool isDir;
  final String path;
  final Uint8List? data;
}

/// In-memory DestStore for loopback tests (§9.2).
class MemoryDestStore implements DestStore {
  MemoryDestStore({String? rootName}) {
    if (rootName != null) {
      _root = rootName;
      _nodes[_key(rootName)] = _Node(isDir: true, path: rootName);
    }
  }

  final Map<String, _Node> _nodes = <String, _Node>{};
  String? _root;

  static String _key(String rel) => nfcNormalize(rel).toLowerCase();

  Set<String> get paths => _nodes.values
      .map((node) => node.path)
      .where((path) => path != _root)
      .toSet();

  Uint8List? bytesOf(String rel) => _nodes[_key(rel)]?.data;

  bool isDir(String rel) => _nodes[_key(rel)]?.isDir ?? false;

  void seedFile(String rel, List<int> bytes) {
    var parent = parentOfRel(rel);
    if (parent.isNotEmpty) {
      final segments = parent.split('/');
      var current = '';
      for (final segment in segments) {
        current = current.isEmpty ? segment : '$current/$segment';
        _nodes.putIfAbsent(
          _key(current),
          () => _Node(isDir: true, path: current),
        );
      }
    }
    _nodes[_key(rel)] = _Node(
      isDir: false,
      path: rel,
      data: Uint8List.fromList(bytes),
    );
  }

  @override
  Future<int> freeBytes() async => 1 << 40;

  @override
  Future<String> ensureRoot(String rootName) async {
    final existing = _nodes[_key(rootName)];
    if (existing != null && existing.isDir) {
      _root = existing.path;
      return existing.path;
    }
    if (existing != null) {
      final unique = await uniqueName(rootName);
      _nodes[_key(unique)] = _Node(isDir: true, path: unique);
      _root = unique;
      return unique;
    }
    _nodes[_key(rootName)] = _Node(isDir: true, path: rootName);
    _root = rootName;
    return rootName;
  }

  @override
  Future<void> ensureDir(String rel) async {
    final parent = parentOfRel(rel);
    if (parent.isNotEmpty && _nodes[_key(parent)]?.isDir != true) {
      throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    }
    _nodes[_key(rel)] = _Node(isDir: true, path: rel);
  }

  @override
  Future<DestStat?> stat(String rel) async {
    final node = _nodes[_key(rel)];
    if (node == null) return null;
    return DestStat(isDir: node.isDir, size: node.data?.length ?? 0);
  }

  @override
  Future<String> sha256(String rel) async {
    final node = _nodes[_key(rel)];
    if (node == null || node.data == null) {
      throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    }
    return crypto.sha256.convert(node.data!).toString();
  }

  @override
  Future<String> uniqueName(String rel) async {
    if (_nodes[_key(rel)] == null) return rel;
    final parent = parentOfRel(rel);
    final name = nameOfRel(rel);
    for (var n = 1;; n++) {
      final candidate = joinRel(parent, numberedName(name, n));
      if (_nodes[_key(candidate)] == null) return candidate;
    }
  }

  @override
  Future<DestWriter> openWrite(String rel) async {
    final parent = parentOfRel(rel);
    if (parent.isNotEmpty && _nodes[_key(parent)]?.isDir != true) {
      throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    }
    return _MemoryWriter((data) {
      _nodes[_key(rel)] = _Node(isDir: false, path: rel, data: data);
    });
  }

  @override
  Future<void> rename(String fromRel, String toRel) async {
    final node = _nodes.remove(_key(fromRel));
    if (node == null) throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    _nodes[_key(toRel)] = _Node(
      isDir: node.isDir,
      path: toRel,
      data: node.data,
    );
  }

  @override
  Future<void> delete(String rel) async {
    _nodes.remove(_key(rel));
  }
}

class _MemoryWriter implements DestWriter {
  _MemoryWriter(this._onClose);

  final void Function(Uint8List data) _onClose;
  final BytesBuilder _buffer = BytesBuilder();
  bool _closed = false;

  @override
  Future<void> write(Uint8List data) async {
    _buffer.add(data);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _onClose(_buffer.toBytes());
  }
}
