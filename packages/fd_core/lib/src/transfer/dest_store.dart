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
