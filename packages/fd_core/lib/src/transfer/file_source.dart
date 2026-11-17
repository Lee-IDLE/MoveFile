import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../protocol/error_codes.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../share/scanner.dart';
import '../util/digest_sink.dart';

abstract class FileSource {
  String get rootName;
  Future<ScanResult> scan();
  Stream<Uint8List> openRead(int id);
  Future<String> sha256(int id);
}

class LocalFileSource implements FileSource {
  LocalFileSource(this.rootPath) : rootName = shareRootName(rootPath);

  final String rootPath;

  @override
  final String rootName;

  Map<int, ManifestEntry> _byId = const {};

  @override
  Future<ScanResult> scan() async {
    // §7.1: scanning runs off the UI isolate.
    final result = await Isolate.run(() => scanDirectory(rootPath));
    _byId = {for (final entry in result.entries) entry.i: entry};
    return result;
  }

  ManifestEntry _entry(int id) {
    final entry = _byId[id];
    if (entry == null || entry.absPath == null) {
      throw const FdError(FdErrorCode.FILE_READ_FAILED);
    }
    return entry;
  }

  @override
  Stream<Uint8List> openRead(int id) async* {
    final entry = _entry(id);
    final file = await File(windowsLongPath(entry.absPath!)).open();
    try {
      while (true) {
        final chunk = await file.read(chunkSize);
        if (chunk.isEmpty) break;
        yield chunk;
      }
    } finally {
      await file.close();
    }
  }

  @override
  Future<String> sha256(int id) async {
    final output = DigestSink();
    final input = crypto.sha256.startChunkedConversion(output);
    await for (final chunk in openRead(id)) {
      input.add(chunk);
    }
    input.close();
    return digestHex(output);
  }
}

/// §7.1 long-path prefix for Windows.
String windowsLongPath(String path) {
  if (!Platform.isWindows || path.length < 260) return path;
  if (path.startsWith(r'\\?\')) return path;
  if (path.startsWith(r'\\')) return r'\\?\UNC\' + path.substring(2);
  return r'\\?\' + path;
}
