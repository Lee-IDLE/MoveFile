import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fd_core/fd_core.dart';

class ScriptedFile {
  ScriptedFile({
    required this.path,
    required this.bytes,
    this.wrongHashesRemaining = 0,
    this.endHash,
  });

  final String path;
  final Uint8List bytes;
  int wrongHashesRemaining;
  final String? endHash;
  int requests = 0;

  String get contentHash => crypto.sha256.convert(bytes).toString();
}

/// Test-side sender. Speaks the file protocol so the receiver can be driven
/// with a wrong sha256 or an invalid manifest. Not product code.
class ScriptedPeer {
  ScriptedPeer({
    required this.session,
    required this.files,
    this.dirs = const [],
    this.shareId = 'scripted-share',
    this.name = 'Folder',
    this.fileStartDelay = Duration.zero,
    this.beforeEndDelay = Duration.zero,
  });

  final SecureSession session;
  final Map<int, ScriptedFile> files;
  final List<ManifestEntry> dirs;
  final String shareId;
  final String name;
  final Duration fileStartDelay;
  final Duration beforeEndDelay;

  Future<void> _chain = Future<void>.value();

  void start() {
    session.messages.listen((message) {
      _chain = _chain.then((_) => _on(message));
    });
  }

  Future<void> _on(Message message) async {
    if (message is ManifestReq) {
      final entries = <ManifestEntry>[
        ...dirs,
        for (final item in files.entries)
          ManifestEntry(
            i: item.key,
            p: item.value.path,
            d: false,
            s: item.value.bytes.length,
          ),
      ];
      await session.send(ShareInfoMsg(
        shareId: shareId,
        name: name,
        state: ShareState.ready,
        files: files.length,
        dirs: dirs.length,
        bytes: files.values.fold<int>(0, (sum, file) => sum + file.bytes.length),
      ));
      await session.send(ManifestPage(
        shareId: shareId,
        page: 0,
        entries: entries,
        last: true,
      ));
      return;
    }
    if (message is FileHashReq) {
      final file = files[message.i];
      if (file == null) {
        await session.send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
        return;
      }
      await session.send(FileHashMsg(i: message.i, sha256: file.contentHash));
      return;
    }
    if (message is FileReq) {
      final file = files[message.i];
      if (file == null) {
        await session.send(FileErrorMsg(i: message.i, code: FdErrorCode.FILE_READ_FAILED));
        return;
      }
      file.requests++;
      if (fileStartDelay > Duration.zero) {
        await Future<void>.delayed(fileStartDelay);
      }
      await session.send(FileStart(i: message.i, s: file.bytes.length));
      if (file.bytes.isNotEmpty) {
        await session.send(DataChunk(
          fileId: message.i,
          offset: 0,
          data: file.bytes,
        ));
      }
      if (beforeEndDelay > Duration.zero && file.wrongHashesRemaining > 0) {
        await Future<void>.delayed(beforeEndDelay);
      }
      final wrong = file.wrongHashesRemaining > 0;
      if (wrong) file.wrongHashesRemaining--;
      await session.send(FileEnd(
        i: message.i,
        sha256: wrong ? ('ab' * 32) : (file.endHash ?? file.contentHash),
      ));
    }
  }
}
