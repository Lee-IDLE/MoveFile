// devin_ self-check for the 2026-11-20 real-device failure: every phone → PC
// file failed with FILE_READ_FAILED because Sender required entry.absPath
// (a local Windows path) before streaming. SAF entries have no absPath.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/release_rig.dart';

/// A source shaped like `SafFilesSource`: bytes come from the source itself and
/// the manifest entries carry no local path.
class _NoPathSource implements FileSource, KindedSource {
  _NoPathSource(this.files);

  final Map<String, List<int>> files;

  @override
  ShareKind get kind => ShareKind.files;

  @override
  String get rootName => '';

  @override
  Future<ScanResult> scan() async {
    final entries = <ManifestEntry>[];
    var id = 1;
    var bytes = 0;
    for (final file in files.entries) {
      entries.add(
          ManifestEntry(i: id++, p: file.key, d: false, s: file.value.length));
      bytes += file.value.length;
    }
    return ScanResult(
      rootName: '',
      entries: entries,
      files: entries.length,
      dirs: 0,
      bytes: bytes,
      excluded: 0,
    );
  }

  @override
  Stream<Uint8List> openRead(int id) async* {
    final bytes = files.values.elementAt(id - 1);
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      final end = offset + chunkSize < bytes.length
          ? offset + chunkSize
          : bytes.length;
      yield Uint8List.fromList(bytes.sublist(offset, end));
    }
  }

  @override
  Future<String> sha256(int id) async => 'unused';
}

Future<void> _rm(Directory dir) async {
  for (var i = 0; i < 8; i++) {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
      return;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }
}

void main() {
  test('devin_1 a source without absPath still streams every file', () async {
    final dst = await Directory.systemTemp.createTemp('fd_devin1_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(dst);
    });

    final sender = await bindReverseSender(
      rig,
      _NoPathSource({
        'a.txt': 'hello'.codeUnits,
        'zero.bin': const [],
        'b.bin': List<int>.generate(300000, (i) => i % 251),
      }),
    );
    final offer = await publishOffer(rig, sender);
    final result = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: ShareInfoMsg(
        shareId: offer.shareId,
        name: offer.name,
        state: ShareState.ready,
        files: offer.files,
        dirs: offer.dirs,
        bytes: offer.bytes,
        excluded: offer.excluded,
        kind: offer.kind,
      ),
    ).run().timeout(const Duration(seconds: 30));

    expect(result.outcome, TransferOutcome.completed,
        reason: '${result.code?.name}');
    expect(result.failed, 0);
    expect(result.ok, 3);
    expect(File('${dst.path}/a.txt').readAsStringSync(), 'hello');
    expect(File('${dst.path}/zero.bin').lengthSync(), 0);
    expect(File('${dst.path}/b.bin').lengthSync(), 300000);
  });
}
