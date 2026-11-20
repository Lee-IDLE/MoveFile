import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/memory_dest_store.dart';
import 'support/scripted_peer.dart';
import 'support/session_pair.dart';

class _ShortReadSource implements FileSource {
  _ShortReadSource(this.inner, this.shortId);

  final LocalFileSource inner;
  final int shortId;

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() => inner.scan();

  @override
  Future<String> sha256(int id) => inner.sha256(id);

  @override
  Stream<Uint8List> openRead(int id) {
    if (id == shortId) {
      return Stream<Uint8List>.value(Uint8List.fromList([1, 2, 3]));
    }
    return inner.openRead(id);
  }
}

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

class _PauseAfterByte implements FileSource {
  _PauseAfterByte(this.inner);

  final FileSource inner;

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() => inner.scan();

  @override
  Future<String> sha256(int id) => inner.sha256(id);

  @override
  Stream<Uint8List> openRead(int id) async* {
    var first = true;
    await for (final chunk in inner.openRead(id)) {
      if (!first) {
        yield chunk;
        continue;
      }
      first = false;
      yield Uint8List.fromList(chunk.take(1).toList());
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (chunk.length > 1) {
        yield Uint8List.fromList(chunk.sublist(1));
      }
    }
  }
}

class _FailDirStore extends MemoryDestStore {
  _FailDirStore(this.failRel);

  final String failRel;

  @override
  Future<void> ensureDir(String rel) async {
    if (rel == failRel) {
      throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    }
    await super.ensureDir(rel);
  }
}

Future<void> _writeRepeating(File file, int length, int seed) async {
  final raf = await file.open(mode: FileMode.write);
  final chunk = Uint8List(1024 * 1024);
  for (var i = 0; i < chunk.length; i++) {
    chunk[i] = (i + seed) & 0xff;
  }
  var left = length;
  while (left > 0) {
    final n = left < chunk.length ? left : chunk.length;
    await raf.writeFrom(chunk, 0, n);
    left -= n;
  }
  await raf.close();
}

Future<Set<String>> _relSet(String base) async {
  final out = <String>{};
  await for (final entity in Directory(base).list(recursive: true)) {
    var rel = entity.path.substring(base.length);
    if (rel.startsWith(Platform.pathSeparator)) {
      rel = rel.substring(1);
    }
    out.add(rel.replaceAll('\\', '/'));
  }
  return out;
}

String _hashFile(File file) => crypto.sha256.convert(file.readAsBytesSync()).toString();

void main() {
  test('TC-20 scanner order, empty dirs, exclusions and totals', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc20_');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/b.txt').writeAsString('bb');
    await File('${root.path}/A.txt').writeAsString('a');
    await File('${root.path}/empty.bin').writeAsBytes(const []);
    await File('${root.path}/한글.txt').writeAsString('한글');
    await Directory('${root.path}/c').create();
    await Directory('${root.path}/d').create();
    await Directory('${root.path}/d/mid').create();
    await Directory('${root.path}/d/mid/deep').create();
    await File('${root.path}/d/mid/deep/leaf.txt').writeAsString('leaf');
    await File('${root.path}/Thumbs.db').writeAsBytes(const [1]);
    await File('${root.path}/desktop.ini').writeAsBytes(const [2, 3]);

    final result = scanDirectory(root.path);
    expect(
      result.entries.map((e) => e.p).toList(),
      [
        'A.txt',
        'b.txt',
        'empty.bin',
        '한글.txt',
        'c',
        'd',
        'd/mid',
        'd/mid/deep',
        'd/mid/deep/leaf.txt',
      ],
    );
    expect(result.files, 5);
    expect(result.dirs, 4);
    expect(result.bytes, 2 + 1 + 0 + 6 + 4);
    expect(result.excluded, 2);
    expect(result.entries.map((e) => e.p), isNot(contains('Thumbs.db')));
    expect(result.entries.map((e) => e.p), isNot(contains('desktop.ini')));
  });

  test('TC-21 links and junctions are excluded', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc21_');
    addTearDown(() => root.delete(recursive: true));
    final target = Directory('${root.path}/real');
    await target.create();
    await File('${target.path}/inside.txt').writeAsString('x');
    final linkPath = '${root.path}/linkdir';
    var created = false;
    try {
      await Link(linkPath).create(target.path);
      created = true;
    } on FileSystemException {
      final junction = await Process.run('cmd', [
        '/c',
        'mklink',
        '/J',
        linkPath,
        target.path,
      ]);
      created = junction.exitCode == 0;
      if (!created) {
        markTestSkipped('link create needs a privilege this process does not have');
        return;
      }
    }

    final result = scanDirectory(root.path);
    final paths = result.entries.map((e) => e.p).toSet();
    expect(paths, isNot(contains('linkdir')));
    expect(paths, isNot(contains('linkdir/inside.txt')));
    expect(paths, contains('real'));
    expect(paths, contains('real/inside.txt'));
    expect(result.excluded, greaterThan(0));
  });

  test(
    'TC-40 full tree copy matches paths and SHA-256',
    () async {
      final root = await Directory.systemTemp.createTemp('fd_tc40_');
      final dest = await Directory.systemTemp.createTemp('fd_tc40_dst_');
      addTearDown(() async {
        for (final dir in [root, dest]) {
          if (await dir.exists()) await dir.delete(recursive: true);
        }
      });
      await File('${root.path}/a.txt').writeAsString('hello');
      await File('${root.path}/empty.bin').writeAsBytes(const []);
      await File('${root.path}/한글 이름.txt').writeAsString('korean');
      await Directory('${root.path}/sub/empty dir').create(recursive: true);
      await File('${root.path}/sub/nested.txt').writeAsString('nested');
      await Directory('${root.path}/sub/mid/deep').create(recursive: true);
      await File('${root.path}/sub/mid/deep/leaf.txt').writeAsString('leaf');
      await File('${root.path}/Thumbs.db').writeAsBytes(const [9]);
      await _writeRepeating(
        File('${root.path}/big.bin'),
        20 * 1024 * 1024 + 1,
        7,
      );
      await _writeRepeating(File('${root.path}/exact.bin'), chunkSize, 3);

      final source = LocalFileSource(root.path);
      final pair = await connectSessionPair();
      addTearDown(pair.close);
      final sender = Sender();
      await sender.setSource(source);
      sender.bind(pair.server);
      pair.server.messages.listen((message) async {
        if (message is AuthMsg) {
          pair.server.markAuthenticated();
          await pair.server.send(AuthOk(
            deviceId: 'server',
            deviceName: 'PC',
            hosts: const ['127.0.0.1'],
            port: pair.http.port,
          ));
          sender.emitShareInfo();
        }
      });
      await pair.client.send(AuthMsg(
        mode: 'pair',
        token: randomBytes(16),
        deviceName: 'phone',
      ));
      await pair.client.messages
          .firstWhere((message) => message is AuthOk)
          .timeout(const Duration(seconds: 5));

      final store = LocalDirDestStore(dest.path);
      final result = await Receiver(
        session: pair.client,
        destStore: store,
        conflictPolicy: ConflictPolicy.copy,
        shareInfo: sender.shareInfo,
      ).run().timeout(const Duration(seconds: 90));

      expect(result.outcome, TransferOutcome.completed, reason: '${result.code}');
      expect(result.failed, 0);
      final base = '${dest.path}${Platform.pathSeparator}${shareRootName(root.path)}';
      final got = await _relSet(base);
      final scanned = scanDirectory(root.path);
      final want = scanned.entries.map((e) => e.p).toSet();
      final dirs = scanned.entries.where((e) => e.d).map((e) => e.p).toSet();
      expect(got, want);
      expect(got, isNot(contains('Thumbs.db')));
      for (final rel in want.where((path) => !dirs.contains(path))) {
        final sourceFile = File(
          '${root.path}${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}',
        );
        final destFile = File(
          '$base${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}',
        );
        expect(destFile.lengthSync(), sourceFile.lengthSync(), reason: rel);
        expect(_hashFile(destFile), _hashFile(sourceFile), reason: rel);
      }
      expect(got.where((path) => path.contains('.fdtmp-')), isEmpty);
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  test('TC-41 second copy skips every file', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc41_');
    final dest = await Directory.systemTemp.createTemp('fd_tc41_dst_');
    addTearDown(() async {
      for (final dir in [root, dest]) {
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });
    await File('${root.path}/a.txt').writeAsString('hello');
    await Directory('${root.path}/empty').create();

    Future<TransferResult> once() async {
      final pair = await connectSessionPair();
      addTearDown(pair.close);
      final sender = Sender();
      await sender.setSource(LocalFileSource(root.path));
      sender.bind(pair.server);
      final result = await Receiver(
        session: pair.client,
        destStore: LocalDirDestStore(dest.path),
        conflictPolicy: ConflictPolicy.copy,
        shareInfo: sender.shareInfo,
      ).run().timeout(const Duration(seconds: 20));
      return result;
    }

    final first = await once();
    expect(first.outcome, TransferOutcome.completed);
    expect(first.ok, 1);
    final second = await once();
    expect(second.outcome, TransferOutcome.completed);
    expect(second.ok, 0);
    expect(second.skipped, 1);
    expect(second.failed, 0);
  });

  test('TC-42 copy keeps the original and numbers copies', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc42_');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/a.txt').writeAsString('new');
    await File('${root.path}/noext').writeAsString('new-noext');
    await File('${root.path}/.bashrc').writeAsString('new-dot');

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(LocalFileSource(root.path));
    sender.bind(pair.server);
    final store = MemoryDestStore(rootName: shareRootName(root.path));
    store.seedFile('a.txt', utf8.encode('old'));
    store.seedFile('noext', utf8.encode('old-noext'));
    store.seedFile('.bashrc', utf8.encode('old-dot'));

    final result = await Receiver(
      session: pair.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
    ).run().timeout(const Duration(seconds: 20));

    expect(result.outcome, TransferOutcome.completed, reason: '${result.code}');
    expect(utf8.decode(store.bytesOf('a.txt')!), 'old');
    expect(utf8.decode(store.bytesOf('a (1).txt')!), 'new');
    expect(utf8.decode(store.bytesOf('noext')!), 'old-noext');
    expect(utf8.decode(store.bytesOf('noext (1)')!), 'new-noext');
    expect(utf8.decode(store.bytesOf('.bashrc')!), 'old-dot');
    expect(utf8.decode(store.bytesOf('.bashrc (1)')!), 'new-dot');
    expect(numberedName('photo.jpg', 1), 'photo (1).jpg');
    expect(numberedName('noext', 1), 'noext (1)');
    expect(numberedName('.bashrc', 1), '.bashrc (1)');
  });

  test('TC-43 overwrite replaces only after the hash matches', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc43_');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/a.txt').writeAsString('new-body');

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(LocalFileSource(root.path));
    sender.bind(pair.server);
    final store = MemoryDestStore(rootName: shareRootName(root.path));
    store.seedFile('a.txt', utf8.encode('old-body'));

    final replaced = await Receiver(
      session: pair.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.overwrite,
      shareInfo: sender.shareInfo,
    ).run().timeout(const Duration(seconds: 20));
    expect(replaced.outcome, TransferOutcome.completed, reason: '${replaced.code}');
    expect(utf8.decode(store.bytesOf('a.txt')!), 'new-body');
    expect(store.paths, isNot(contains('a (1).txt')));

    final bad = await connectSessionPair();
    addTearDown(bad.close);
    final peer = ScriptedPeer(
      session: bad.server,
      files: {
        1: ScriptedFile(
          path: 'a.txt',
          bytes: Uint8List.fromList(utf8.encode('incoming')),
          wrongHashesRemaining: 2,
        ),
      },
    )..start();
    final kept = MemoryDestStore(rootName: 'Folder');
    kept.seedFile('a.txt', utf8.encode('keep-me'));
    final failed = await Receiver(
      session: bad.client,
      destStore: kept,
      conflictPolicy: ConflictPolicy.overwrite,
      shareInfo: ShareInfoMsg(
        shareId: peer.shareId,
        name: 'Folder',
        state: ShareState.ready,
        files: 1,
        bytes: 8,
      ),
    ).run().timeout(const Duration(seconds: 20));
    expect(failed.failures.single.code, FdErrorCode.FILE_HASH_MISMATCH);
    expect(utf8.decode(kept.bytesOf('a.txt')!), 'keep-me');
    expect(kept.paths.where((path) => path.contains('.fdtmp-')), isEmpty);
    expect(kept.paths, isNot(contains('a (1).txt')));
  });

  test('TC-44 file/directory name collisions get a numbered sibling', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc44_');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/x').create();
    await File('${root.path}/x/child.txt').writeAsString('child');
    await File('${root.path}/y').writeAsString('file-y');

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(LocalFileSource(root.path));
    sender.bind(pair.server);
    final store = MemoryDestStore(rootName: shareRootName(root.path));
    store.seedFile('x', utf8.encode('file-x'));
    await store.ensureDir('y');

    final result = await Receiver(
      session: pair.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
    ).run().timeout(const Duration(seconds: 20));

    expect(result.outcome, TransferOutcome.completed, reason: '${result.code} ${result.failures}');
    expect(utf8.decode(store.bytesOf('x')!), 'file-x');
    expect(store.isDir('x (1)'), isTrue);
    expect(utf8.decode(store.bytesOf('x (1)/child.txt')!), 'child');
    expect(store.isDir('y'), isTrue);
    expect(utf8.decode(store.bytesOf('y (1)')!), 'file-y');
  });

  test('TC-45 invalid paths and a failed directory fail descendants', () async {
    final bad = await connectSessionPair();
    addTearDown(bad.close);
    ScriptedPeer(
      session: bad.server,
      dirs: [
        const ManifestEntry(i: 1, p: 'a/../b', d: true, s: 0),
      ],
      files: {
        2: ScriptedFile(
          path: 'a/../b/c.txt',
          bytes: Uint8List.fromList([1]),
        ),
        3: ScriptedFile(
          path: 'ok.txt',
          bytes: Uint8List.fromList([2, 3]),
        ),
      },
    ).start();
    final store = MemoryDestStore(rootName: 'Folder');
    final result = await Receiver(
      session: bad.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: const ShareInfoMsg(
        name: 'Folder',
        state: ShareState.ready,
        files: 2,
        bytes: 3,
      ),
    ).run().timeout(const Duration(seconds: 15));
    expect(
      result.failures.map((f) => f.code),
      contains(FdErrorCode.DEST_INVALID_PATH),
    );
    expect(result.failures.map((f) => f.path), contains('a/../b/c.txt'));
    expect(store.bytesOf('ok.txt'), Uint8List.fromList([2, 3]));

    final root = await Directory.systemTemp.createTemp('fd_tc45_');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/boom').create();
    await File('${root.path}/boom/child.txt').writeAsString('nope');
    await File('${root.path}/keep.txt').writeAsString('yes');
    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(LocalFileSource(root.path));
    sender.bind(pair.server);
    final failing = _FailDirStore('boom');
    final child = await Receiver(
      session: pair.client,
      destStore: failing,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
    ).run().timeout(const Duration(seconds: 15));
    expect(
      child.failures.singleWhere((f) => f.path == 'boom/child.txt').code,
      FdErrorCode.FILE_WRITE_FAILED,
    );
    expect(child.ok, 1);
    expect(child.outcome, TransferOutcome.partial);
  });

  test('TC-46 hash mismatch retries once then partial, no temp', () async {
    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final bad = ScriptedFile(
      path: 'bad.bin',
      bytes: Uint8List.fromList(List<int>.generate(32, (i) => i)),
      wrongHashesRemaining: 2,
    );
    final peer = ScriptedPeer(
      session: pair.server,
      files: {
        1: bad,
        2: ScriptedFile(
          path: 'good.txt',
          bytes: Uint8List.fromList(utf8.encode('good')),
        ),
      },
    )..start();
    final store = MemoryDestStore(rootName: 'Folder');
    final result = await Receiver(
      session: pair.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: ShareInfoMsg(
        shareId: peer.shareId,
        name: 'Folder',
        state: ShareState.ready,
        files: 2,
        bytes: 36,
      ),
    ).run().timeout(const Duration(seconds: 20));

    expect(bad.requests, 2);
    expect(result.outcome, TransferOutcome.partial);
    expect(
      result.failures.single.code,
      FdErrorCode.FILE_HASH_MISMATCH,
    );
    expect(store.paths.where((path) => path.contains('.fdtmp-')), isEmpty);
    expect(store.paths, isNot(contains('bad.bin')));
    expect(utf8.decode(store.bytesOf('good.txt')!), 'good');
  });

  test('TC-47 a changed source file fails and the rest continue', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc47_');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/a-change.bin').writeAsString('0123456789');
    await File('${root.path}/b-ok.txt').writeAsString('ok');
    final source = LocalFileSource(root.path);
    final scanned = await source.scan();
    final shortId = scanned.entries.firstWhere((e) => e.p == 'a-change.bin').i;

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(_ShortReadSource(source, shortId));
    sender.bind(pair.server);
    final store = MemoryDestStore(rootName: shareRootName(root.path));
    final result = await Receiver(
      session: pair.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
    ).run().timeout(const Duration(seconds: 20));

    expect(result.outcome, TransferOutcome.partial);
    expect(
      result.failures.singleWhere((f) => f.path == 'a-change.bin').code,
      FdErrorCode.FILE_CHANGED,
    );
    expect(utf8.decode(store.bytesOf('b-ok.txt')!), 'ok');
  });

  test(
    'TC-48 manifest pages stay within 1000 entries and 512 KiB',
    () async {
      final root = await Directory.systemTemp.createTemp('fd_tc48_');
      addTearDown(() => root.delete(recursive: true));
      for (var i = 0; i < 2499; i++) {
        await File('${root.path}/f${i.toString().padLeft(4, '0')}.txt')
            .writeAsString('$i');
      }
      await File('${root.path}/${'p' * 180}.txt').writeAsString('long');

      final pair = await connectSessionPair();
      addTearDown(pair.close);
      final sender = Sender();
      await sender.setSource(LocalFileSource(root.path));
      sender.bind(pair.server);
      final pages = <ManifestPage>[];
      final done = Completer<void>();
      pair.client.messages.listen((message) {
        if (message is ManifestPage) {
          pages.add(message);
          if (message.last && !done.isCompleted) done.complete();
        }
      });
      await pair.client.send(const ManifestReq());
      await done.future.timeout(const Duration(seconds: 30));

      expect(pages, isNotEmpty);
      final paths = <String>[];
      for (final page in pages) {
        expect(page.entries.length, lessThanOrEqualTo(1000));
        expect(utf8.encode(jsonEncode(page.toJson())).length, lessThanOrEqualTo(512 * 1024));
        paths.addAll(page.entries.map((e) => e.p));
      }
      expect(paths, hasLength(2500));
      expect(paths.toSet(), hasLength(2500));
      expect(paths, contains('${'p' * 180}.txt'));
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test('TC-49 outcome table', () async {
    Future<TransferResult> run(Directory root, {bool poison = false}) async {
      final pair = await connectSessionPair();
      addTearDown(pair.close);
      final sender = Sender();
      final source = LocalFileSource(root.path);
      if (poison) {
        final scanned = await source.scan();
        await sender.setSource(_ShortReadSource(source, scanned.entries.first.i));
      } else {
        await sender.setSource(source);
      }
      sender.bind(pair.server);
      return Receiver(
        session: pair.client,
        destStore: MemoryDestStore(rootName: shareRootName(root.path)),
        conflictPolicy: ConflictPolicy.copy,
        shareInfo: sender.shareInfo,
      ).run().timeout(const Duration(seconds: 15));
    }

    final empty = await Directory.systemTemp.createTemp('fd_tc49e_');
    addTearDown(() => empty.delete(recursive: true));
    final emptyResult = await run(empty);
    expect(emptyResult.outcome, TransferOutcome.completed);
    expect(emptyResult.ok, 0);

    final ok = await Directory.systemTemp.createTemp('fd_tc49o_');
    addTearDown(() => ok.delete(recursive: true));
    await File('${ok.path}/a.txt').writeAsString('a');
    final okResult = await run(ok);
    expect(okResult.failed, 0);
    expect(okResult.outcome, TransferOutcome.completed);

    final mixed = await Directory.systemTemp.createTemp('fd_tc49m_');
    addTearDown(() => mixed.delete(recursive: true));
    await File('${mixed.path}/a.txt').writeAsString('0123456789');
    await File('${mixed.path}/b.txt').writeAsString('b');
    final mixedResult = await run(mixed, poison: true);
    expect(mixedResult.failed, greaterThan(0));
    expect(mixedResult.ok + mixedResult.skipped, greaterThan(0));
    expect(mixedResult.outcome, TransferOutcome.partial);

    final dead = await Directory.systemTemp.createTemp('fd_tc49d_');
    addTearDown(() => dead.delete(recursive: true));
    await File('${dead.path}/a.txt').writeAsString('0123456789');
    final deadResult = await run(dead, poison: true);
    expect(deadResult.failed, greaterThan(0));
    expect(deadResult.ok + deadResult.skipped, 0);
    expect(deadResult.outcome, TransferOutcome.failed);
    expect(deadResult.code, FdErrorCode.FILE_CHANGED);
  });

  test('TC-50 processed bytes include skip, fail and the current file', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc50_');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/a-same.txt').writeAsString('same');
    await File('${root.path}/z-fresh.txt').writeAsString('fresh-bytes');

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(_PauseAfterByte(LocalFileSource(root.path)));
    sender.bind(pair.server);
    final store = MemoryDestStore(rootName: shareRootName(root.path));
    store.seedFile('a-same.txt', utf8.encode('same'));
    final seen = <TransferProgress>[];
    final result = await Receiver(
      session: pair.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
      onProgress: seen.add,
    ).run().timeout(const Duration(seconds: 20));

    expect(result.outcome, TransferOutcome.completed, reason: '${result.code}');
    expect(result.skipped, 1);
    expect(result.ok, 1);
    expect(seen, isNotEmpty);
    expect(
      seen.any((progress) => progress.processedBytes >= 'same'.length),
      isTrue,
      reason: 'skipped bytes must be in processedBytes',
    );
    expect(
      seen.any((progress) => progress.currentReceived > 0),
      isTrue,
      reason: 'in-flight bytes must be in processedBytes',
    );

    final retry = await connectSessionPair();
    addTearDown(retry.close);
    final file = ScriptedFile(
      path: 'retry.bin',
      bytes: Uint8List.fromList(List<int>.generate(64, (i) => i + 1)),
      wrongHashesRemaining: 1,
    );
    ScriptedPeer(
      session: retry.server,
      files: {1: file},
      fileStartDelay: const Duration(milliseconds: 400),
      beforeEndDelay: const Duration(milliseconds: 400),
    ).start();
    final samples = <int>[];
    await Receiver(
      session: retry.client,
      destStore: MemoryDestStore(rootName: 'Folder'),
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: const ShareInfoMsg(
        name: 'Folder',
        state: ShareState.ready,
        files: 1,
        bytes: 64,
      ),
      onProgress: (progress) => samples.add(progress.currentReceived),
    ).run().timeout(const Duration(seconds: 15));
    expect(samples, contains(64));
    final after = samples.indexOf(64);
    expect(samples.skip(after + 1), contains(0));
  });

  test('TC-51 progress messages arrive about every 500 ms and end at the total', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc51_');
    addTearDown(() => root.delete(recursive: true));
    await _writeRepeating(File('${root.path}/slow.bin'), 8 * 1024 * 1024, 9);

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(
      _SlowSource(LocalFileSource(root.path), const Duration(milliseconds: 80)),
    );
    sender.bind(pair.server);
    final stamps = <DateTime>[];
    final amounts = <int>[];
    ProgressMsg? last;
    pair.server.messages.listen((message) {
      if (message is ProgressMsg) {
        stamps.add(DateTime.now());
        amounts.add(message.doneBytes);
        last = message;
      }
    });
    final result = await Receiver(
      session: pair.client,
      destStore: MemoryDestStore(rootName: shareRootName(root.path)),
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
    ).run().timeout(const Duration(seconds: 40));

    // §7.4.4: doneBytes is processedBytes, so it can hit the total while the
    // current file is not yet counted in doneFiles. Wait for the final
    // message, which must match on both fields.
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (DateTime.now().isBefore(deadline)) {
      final message = last;
      if (message != null &&
          message.doneBytes == result.totalBytes &&
          message.doneFiles == result.ok + result.skipped + result.failed) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(result.outcome, TransferOutcome.completed, reason: '${result.code}');
    expect(stamps.length, greaterThanOrEqualTo(3));
    for (var i = 1; i < stamps.length; i++) {
      final gap = stamps[i].difference(stamps[i - 1]);
      expect(
        gap.inMilliseconds,
        inInclusiveRange(300, 700),
        reason: 'gap $i = $gap',
      );
      expect(amounts[i], greaterThanOrEqualTo(amounts[i - 1]));
    }
    expect(last!.doneBytes, result.totalBytes);
    expect(last!.doneFiles, result.ok + result.skipped + result.failed);
  });

  test('TC-53 server socket drop is CONN_LOST and leaves no temp file', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc53_');
    addTearDown(() => root.delete(recursive: true));
    await _writeRepeating(File('${root.path}/big.bin'), 4 * 1024 * 1024, 1);

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(
      _SlowSource(LocalFileSource(root.path), const Duration(milliseconds: 20)),
    );
    sender.bind(pair.server);
    final store = MemoryDestStore(rootName: shareRootName(root.path));
    final receiver = Receiver(
      session: pair.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
      onProgress: (progress) {
        if (progress.currentReceived > 0) {
          unawaited(pair.serverSocket.close());
        }
      },
    );
    final result = await receiver.run().timeout(const Duration(seconds: 20));
    expect(result.outcome, TransferOutcome.failed);
    expect(result.code, FdErrorCode.CONN_LOST);
    expect(store.paths.where((path) => path.contains('.fdtmp-')), isEmpty);
  });

  test('TC-54 cancel stops chunks, deletes the temp file, and keeps the session', () async {
    final root = await Directory.systemTemp.createTemp('fd_tc54_');
    addTearDown(() => root.delete(recursive: true));
    await _writeRepeating(File('${root.path}/big.bin'), 4 * 1024 * 1024, 2);

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final sender = Sender();
    await sender.setSource(
      _SlowSource(LocalFileSource(root.path), const Duration(milliseconds: 15)),
    );
    sender.bind(pair.server);
    final store = MemoryDestStore(rootName: shareRootName(root.path));
    var chunksAfterAck = 0;
    var cancelSeen = false;
    var cancelledAck = false;
    pair.client.messages.listen((message) {
      if (cancelledAck && message is DataChunk) chunksAfterAck++;
      if (message is TransferCancelled) cancelledAck = true;
    });
    late final Receiver receiver;
    receiver = Receiver(
      session: pair.client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
      onProgress: (progress) {
        if (progress.currentReceived > 0 && !cancelSeen) {
          cancelSeen = true;
          receiver.cancel();
        }
      },
    );
    final result = await receiver.run().timeout(const Duration(seconds: 20));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(result.outcome, TransferOutcome.cancelled);
    expect(result.code, FdErrorCode.CANCELLED);
    expect(cancelledAck, isTrue);
    expect(chunksAfterAck, 0);
    expect(store.paths.where((path) => path.contains('.fdtmp-')), isEmpty);
    expect(pair.server.isClosed, isFalse);
    expect(sender.transferring, isFalse);
  });

  test(
    'TC-55 withheld acks keep unacked bytes within 16 MiB',
    () async {
      final root = await Directory.systemTemp.createTemp('fd_tc55_');
      await _writeRepeating(File('${root.path}/wide.bin'), 17 * 1024 * 1024, 4);

      final pair = await connectSessionPair();
      final sender = Sender();
      addTearDown(() async {
        sender.unbind();
        await pair.close();
        for (var i = 0; i < 20; i++) {
          try {
            if (await root.exists()) await root.delete(recursive: true);
            return;
          } on FileSystemException {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
      });
      await sender.setSource(LocalFileSource(root.path));
      sender.bind(pair.server);
      final entry = sender.scan!.entries.single;
      var received = 0;
      pair.client.messages.listen((message) {
        if (message is DataChunk) received += message.data.length;
      });
      await pair.client.send(FileReq(shareId: sender.shareId!, i: entry.i));

      var stable = -1;
      var stableTicks = 0;
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (received == stable && received > 0) {
          stableTicks++;
          if (stableTicks >= 5) break;
        } else {
          stable = received;
          stableTicks = 0;
        }
      }
      expect(received, lessThanOrEqualTo(16 * 1024 * 1024));
      expect(received, greaterThan(16 * 1024 * 1024 - chunkSize));
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
