import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/memory_dest_store.dart';
import 'support/session_pair.dart';

/// Design §5: until a rate exists, remaining time is `계산 중…`, not `n분`.
String etaLine(TransferProgress progress) {
  final remaining = progress.remaining;
  if (remaining == null) return '계산 중…';
  return '${formatRemaining(remaining)} 남음';
}

class _SlowSource implements FileSource {
  _SlowSource(this.inner);

  final FileSource inner;

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() => inner.scan();

  @override
  Future<String> sha256(int id) => inner.sha256(id);

  @override
  Stream<Uint8List> openRead(int id) async* {
    await for (final chunk in inner.openRead(id)) {
      for (var offset = 0; offset < chunk.length; offset += 4096) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final end = math.min(offset + 4096, chunk.length);
        yield Uint8List.sublistView(chunk, offset, end);
      }
    }
  }
}

void main() {
  test('TC-56 first second of a transfer does not show an absurd ETA', () async {
    final root = await Directory.systemTemp.createTemp('fd_eta_');
    await File('${root.path}/big.bin').writeAsBytes(Uint8List(64 * 1024));
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(_SlowSource(LocalFileSource(root.path)));
    sender.bind(pair.server);

    final early = <TransferProgress>[];
    DateTime? started;
    final receiver = Receiver(
      session: pair.client,
      destStore: MemoryDestStore(rootName: shareRootName(root.path)),
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
      onProgress: (progress) {
        if (progress.totalBytes <= 0 && progress.currentReceived == 0) return;
        started ??= DateTime.now();
        if (DateTime.now().difference(started!) <= const Duration(seconds: 1)) {
          early.add(progress);
        }
      },
    );
    final running = receiver.run();
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (early.every((progress) => progress.currentReceived == 0) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(started, isNotNull, reason: 'transfer never reported a size');
    expect(
      early.any((progress) => progress.currentReceived > 0),
      isTrue,
      reason: 'no bytes in the first second, so an absurd ETA could not show',
    );
    final remain = const Duration(seconds: 1) - DateTime.now().difference(started!);
    if (remain > Duration.zero) {
      await Future<void>.delayed(remain + const Duration(milliseconds: 50));
    }
    receiver.cancel();
    await running.timeout(const Duration(seconds: 20));

    expect(early, isNotEmpty);
    for (final progress in early) {
      expect(progress.bps, 0, reason: 'speed in the first second');
      expect(progress.remaining, isNull, reason: 'ETA in the first second');
      expect(etaLine(progress), '계산 중…');
      expect(etaLine(progress), isNot(matches(RegExp(r'\d+분'))));
    }
  });
}
