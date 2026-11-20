import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/session_pair.dart';

/// §5.4: after `transfer_cancelled` the sender must not emit a chunk or a
/// `file_*` for the cancelled transfer, even when the peer's `transfer_end`
/// lands while the file is still streaming.
class _SlowSource implements FileSource {
  _SlowSource(this.inner, this.delay);

  final FileSource inner;
  final Duration delay;

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() => inner.scan();

  @override
  Future<String> sha256(int id) => inner.sha256(id);

  @override
  Stream<Uint8List> openRead(int id) async* {
    await for (final chunk in inner.openRead(id)) {
      await Future<void>.delayed(delay);
      yield chunk;
    }
  }
}

void main() {
  test('no chunk or file_* follows transfer_cancelled', () async {
    final root = await Directory.systemTemp.createTemp('fd_cancel_order_');
    addTearDown(() async {
      try {
        await root.delete(recursive: true);
      } catch (_) {
        // The sender may still hold the file on Windows.
      }
    });
    final file = File('${root.path}/big.bin');
    await file.writeAsBytes(Uint8List(2 * 1024 * 1024));

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(
      _SlowSource(LocalFileSource(root.path), const Duration(milliseconds: 100)),
    );
    sender.bind(pair.server);
    final shareId = sender.shareId!;

    var cancelledSeen = false;
    var chunksSeen = 0;
    var afterCancel = 0;
    pair.client.messages.listen((message) {
      if (message is TransferCancelled) {
        cancelledSeen = true;
        // The receiver's cancel handshake ends the transfer right after ack.
        unawaited(pair.client.send(const TransferEnd(
          result: TransferOutcome.cancelled,
          ok: 0,
          skipped: 0,
          failed: 0,
        )));
        return;
      }
      if (!cancelledSeen) {
        if (message is DataChunk) chunksSeen++;
        return;
      }
      if (message is DataChunk ||
          message is FileStart ||
          message is FileEnd ||
          message is FileHashMsg ||
          message is FileErrorMsg) {
        afterCancel++;
      }
    });

    await pair.client.send(TransferBegin(
      shareId: shareId,
      files: 1,
      bytes: await file.length(),
    ));
    await pair.client.send(FileReq(shareId: shareId, i: 1));
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (chunksSeen < 2 && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(chunksSeen, greaterThan(1), reason: 'transfer never started');
    await pair.client.send(const TransferCancel());
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(cancelledSeen, isTrue);
    expect(afterCancel, 0, reason: 'messages after transfer_cancelled');
    expect(sender.transferring, isFalse);
  });
}
