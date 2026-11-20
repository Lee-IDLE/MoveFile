import 'dart:typed_data';

class DestStat {
  const DestStat({required this.isDir, required this.size});

  final bool isDir;
  final int size;
}

abstract class DestWriter {
  Future<void> write(Uint8List data);
  Future<void> close();
}

enum ConflictPolicy { copy, overwrite }

/// §17.3: stores that can write straight into their base (kind = files).
/// Separate from [DestStore] so existing implementers stay source compatible.
abstract interface class BaseRootStore {
  Future<void> useBaseAsRoot();
}

/// §9.2 destination storage abstraction.
abstract class DestStore {
  Future<int> freeBytes();
  Future<String> ensureRoot(String rootName);
  Future<void> ensureDir(String rel);
  Future<DestStat?> stat(String rel);
  Future<String> sha256(String rel);
  Future<String> uniqueName(String rel);
  Future<DestWriter> openWrite(String rel);
  Future<void> rename(String fromRel, String toRel);
  Future<void> delete(String rel);
}
