// 출시 확장 테스트 (설계서 §0.2 ⑭~㉒, §17 / 테스트설계서 §9).
// fd_core(L1/L2)monotonic분. 앱 위젯·SAF·컨트롤러는 app/test/tc_release_test.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/release_rig.dart';

String _hash(List<int> bytes) => crypto.sha256.convert(bytes).toString();

Future<Directory> _tree(String prefix) => Directory.systemTemp.createTemp(prefix);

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

Future<File> _write(String path, List<int> bytes) =>
    File(path).writeAsBytes(bytes);

List<String> _paths(Directory dir) => dir
    .listSync(recursive: true)
    .whereType<File>()
    .map((f) => f.path.substring(dir.path.length + 1))
    .map((p) => p.replaceAll(Platform.pathSeparator, '/'))
    .toList();

Future<void> _expectSameFiles(Directory src, Directory dst) async {
  final srcFiles = _paths(src).toSet();
  final dstFiles = _paths(dst).toSet();
  expect(dstFiles, srcFiles);
  for (final rel in srcFiles) {
    final a = await File('${src.path}${Platform.pathSeparator}'
            '${rel.replaceAll('/', Platform.pathSeparator)}')
        .readAsBytes();
    final b = await File('${dst.path}${Platform.pathSeparator}'
            '${rel.replaceAll('/', Platform.pathSeparator)}')
        .readAsBytes();
    expect(b.length, a.length, reason: rel);
    expect(_hash(b), _hash(a), reason: rel);
  }
}

/// 명시적 매니페스트를 내보내는 테스트 소스. 예약 이름 디렉터리처럼 실제 OS에서
/// 만들 수 없는 항목도 공개 API로 주입한다.
class _DeclaredSource implements FileSource, KindedSource {
  _DeclaredSource(this.entries, this.paths);

  final List<ManifestEntry> entries;
  final Map<int, String> paths;

  @override
  ShareKind get kind => ShareKind.files;

  @override
  String get rootName => '';

  @override
  Future<ScanResult> scan() async => ScanResult(
        rootName: rootName,
        entries: entries,
        files: entries.where((e) => !e.d).length,
        dirs: entries.where((e) => e.d).length,
        bytes: entries.fold<int>(0, (sum, e) => sum + e.s),
        excluded: 0,
      );

  @override
  Stream<Uint8List> openRead(int id) => openLocalFile(paths[id]!);

  @override
  Future<String> sha256(int id) => sha256LocalFile(paths[id]!);
}

/// Windows 예약 이름은 실제 OS에서 만들 수 없으므로, 안전한 파일을 만든 뒤
/// 매니페스트 경로만 바꿔 주는 테스트 소스(공개 API만 사용).
class _RenamedSource implements FileSource, KindedSource {
  _RenamedSource(this.inner, this.mapping);

  final FileSource inner;
  final Map<String, String> mapping;

  @override
  ShareKind get kind => ShareKind.files;

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() async {
    final scan = await inner.scan();
    return ScanResult(
      rootName: scan.rootName,
      entries: scan.entries
          .map((e) => ManifestEntry(
                i: e.i,
                p: mapping[e.p] ?? e.p,
                d: e.d,
                s: e.s,
                absPath: e.absPath,
              ))
          .toList(),
      files: scan.files,
      dirs: scan.dirs,
      bytes: scan.bytes,
      excluded: scan.excluded,
    );
  }

  @override
  Stream<Uint8List> openRead(int id) => inner.openRead(id);

  @override
  Future<String> sha256(int id) => inner.sha256(id);
}

/// 실제 SafFilesSource/SafTreeSource와 같은 모양의 소스: 매니페스트 엔트리에
/// 로컬 경로가 없고 바이트는 openRead(id)로만 읽는다(§17.5, §17.10).
/// 0바이트 파일도 그대로 스트리밍한다.
class _SafShapedSource implements FileSource, KindedSource {
  _SafShapedSource(this.files);

  final List<(String, List<int>)> files;

  @override
  ShareKind get kind => ShareKind.files;

  @override
  String get rootName => '';

  @override
  Future<ScanResult> scan() async {
    final entries = <ManifestEntry>[];
    var bytes = 0;
    for (var i = 0; i < files.length; i++) {
      final (name, data) = files[i];
      entries.add(ManifestEntry(i: i + 1, p: name, d: false, s: data.length));
      bytes += data.length;
    }
    return ScanResult(
      rootName: rootName,
      entries: entries,
      files: entries.length,
      dirs: 0,
      bytes: bytes,
      excluded: 0,
    );
  }

  @override
  Stream<Uint8List> openRead(int id) async* {
    final data = files[id - 1].$2;
    const chunk = 64 * 1024;
    for (var offset = 0; offset < data.length; offset += chunk) {
      final end = offset + chunk < data.length ? offset + chunk : data.length;
      yield Uint8List.fromList(data.sublist(offset, end));
    }
  }

  @override
  Future<String> sha256(int id) async => 'unused';
}

ShareInfoMsg _receiverInfo(SendOffer offer) => ShareInfoMsg(
      shareId: offer.shareId,
      name: offer.name,
      state: ShareState.ready,
      files: offer.files,
      dirs: offer.dirs,
      bytes: offer.bytes,
      excluded: offer.excluded,
      kind: offer.kind,
    );

void main() {
  test('TC-110 LocalFilesSource scan marks files kind and flat entries',
      () async {
    final dir = await _tree('fd_tc110_');
    addTearDown(() => _rm(dir));
    final b = await _write('${dir.path}/b.txt', utf8.encode('bb'));
    final empty = await _write('${dir.path}/empty.bin', const []);
    final korean = await _write('${dir.path}/한글.txt', utf8.encode('k'));

    final source = LocalFilesSource([b.path, empty.path, korean.path]);
    final scan = await source.scan();

    expect(kindOf(source), ShareKind.files);
    expect(scan.files, 3);
    expect(scan.dirs, 0);
    expect(scan.bytes, 3);
    expect(scan.excluded, 0);
    expect(scan.entries.map((e) => e.i).toList(), [1, 2, 3]);
    expect(scan.entries.every((e) => !e.d), isTrue);
    expect(scan.entries.every((e) => !e.p.contains('/')), isTrue);
    expect(scan.entries.map((e) => e.p).toList(),
        ['b.txt', 'empty.bin', '한글.txt']);
  });

  test('TC-111 LocalFilesSource excludes non-files but keeps Thumbs.db/desktop.ini',
      () async {
    final dir = await _tree('fd_tc111_');
    addTearDown(() => _rm(dir));
    final good = await _write('${dir.path}/a.txt', utf8.encode('a'));
    final sub = Directory('${dir.path}/sub')..createSync();
    final missing = '${dir.path}/does-not-exist';
    final scan = await LocalFilesSource([missing, sub.path, good.path]).scan();
    expect(scan.files, 1);
    expect(scan.excluded, 2);
    expect(scan.entries.map((e) => e.p).toList(), ['a.txt']);

    final thumb = await _write('${dir.path}/Thumbs.db', const [1]);
    final desktop = await _write('${dir.path}/desktop.ini', const [2]);
    final direct = await LocalFilesSource([thumb.path, desktop.path]).scan();
    expect(direct.files, 2, reason: 'I5: 직접 고른 제외 대상은 포함');
    expect(direct.excluded, 0);

    if (Platform.isWindows) {
      final linkPath = '${dir.path}/link.txt';
      try {
        await Link(linkPath).create(good.path);
        final linked = await LocalFilesSource([linkPath, good.path]).scan();
        expect(linked.files, 1);
        expect(linked.excluded, 1);
      } catch (_) {
        // 링크 생성 권한이 없으면 이 부분은 건너뛴다(TC-21과 같은 처리).
      }
    }

    final sender = Sender();
    await sender.setSource(LocalFilesSource([missing]));
    expect(sender.state, ShareState.error, reason: '§17.11-8 유효 파일 0개');
  });

  test('TC-112 LocalFilesSource resolves duplicate names with numberedName',
      () async {
    final dir = await _tree('fd_tc112_');
    addTearDown(() => _rm(dir));
    final paths = <String>[];
    for (final entry in [
      ('d1', 'a.txt'),
      ('d2', 'A.txt'),
      ('d3', 'a (1).txt'),
    ]) {
      final sub = Directory('${dir.path}/${entry.$1}')..createSync();
      paths.add('${sub.path}/${entry.$2}');
    }
    for (final path in paths) {
      await _write(path, utf8.encode('x'));
    }

    expect(numberedName('a.txt', 1), 'a (1).txt');
    expect(numberedName('noext', 2), 'noext (2)');
    expect(numberedName('.hidden', 3), '.hidden (3)');

    final scan = await LocalFilesSource(paths).scan();
    final names = scan.entries.map((e) => e.p).toList();
    expect(names.toSet().length, 3, reason: 'p는 서로 달라야 한다');
    expect(names.map((n) => n.toLowerCase()).toSet().length, 3);
    expect(names.where((n) => n.toLowerCase() == 'a (1).txt'), hasLength(1),
        reason: '원래 이름 a (1).txt와 겹치지 않아야 한다');
    // 이미 쓴 이름과 아직 처리하지 않은 원래 이름을 모두 피하므로 a (2).txt가 된다.
    expect(names, contains('a (2).txt'));
  });

  test('TC-114 forward kind=files copies into the receive base directly',
      () async {
    final src = await _tree('fd_tc114_src_');
    final dst = await _tree('fd_tc114_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final a = await _write('${src.path}/a.txt', utf8.encode('hello'));
    final zero = await _write('${src.path}/zero.bin', const []);
    final korean = await _write('${src.path}/한글.txt', utf8.encode('k'));

    final sender = await bindForwardSender(
        rig, LocalFilesSource([a.path, zero.path, korean.path]));
    final store = LocalDirDestStore(dst.path, windowsRules: false);
    final result = await makeReceiver(
      session: rig.phone,
      store: store,
      info: sender.shareInfo,
    ).run().timeout(const Duration(seconds: 30));

    expect(result.outcome, TransferOutcome.completed,
        reason: '${result.code?.name}');
    expect(result.ok, 3);
    expect(result.skipped, 0);
    expect(result.failed, 0);
    expect(Directory('${dst.path}/${src.path.split(Platform.pathSeparator).last}')
        .existsSync(), isFalse, reason: '새 루트 폴더를 만들지 않는다');
    await _expectSameFiles(src, dst);
    expect(_paths(dst).where((p) => p.contains('.fdtmp-')), isEmpty);
  });

  test('TC-115 re-sending the same selection skips every file', () async {
    final src = await _tree('fd_tc115_src_');
    final dst = await _tree('fd_tc115_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final a = await _write('${src.path}/a.txt', utf8.encode('hello'));
    final sender = await bindForwardSender(rig, LocalFilesSource([a.path]));
    final store = LocalDirDestStore(dst.path, windowsRules: false);
    final info = sender.shareInfo;

    final first = await makeReceiver(
            session: rig.phone, store: store, info: info)
        .run()
        .timeout(const Duration(seconds: 30));
    expect(first.outcome, TransferOutcome.completed);
    expect(first.ok, 1);
    final second = await makeReceiver(
            session: rig.phone, store: store, info: info)
        .run()
        .timeout(const Duration(seconds: 30));
    expect(second.outcome, TransferOutcome.completed);
    expect(second.ok, 0);
    expect(second.skipped, 1);
  });

  test('TC-116 root handling follows manifest_page.kind, not the constructor',
      () async {
    final src = await _tree('fd_tc116_src_');
    final dst = await _tree('fd_tc116_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final a = await _write('${src.path}/a.txt', utf8.encode('hello'));
    final sender = await bindForwardSender(rig, LocalFilesSource([a.path]));
    expect(sender.shareInfo.kind, ShareKind.files);

    final store = LocalDirDestStore(dst.path, windowsRules: false);
    final result = await makeReceiver(
      session: rig.phone,
      store: store,
      info: ShareInfoMsg(
        shareId: sender.shareId,
        name: 'ShouldNotAppear',
        state: ShareState.ready,
        kind: ShareKind.folder,
      ),
    ).run().timeout(const Duration(seconds: 30));

    expect(result.outcome, TransferOutcome.completed,
        reason: '${result.code?.name}');
    expect(File('${dst.path}/a.txt').existsSync(), isTrue);
    expect(Directory('${dst.path}/ShouldNotAppear').existsSync(), isFalse);
  });

  test('TC-130 reverse kind=folder copies the whole tree (core)', () async {
    final src = await _tree('fd_tc130_src_');
    final dst = await _tree('fd_tc130_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    await _write('${src.path}/root.txt', utf8.encode('root'));
    await _write('${src.path}/zero.bin', const []);
    await _write('${src.path}/한글.txt', utf8.encode('한글'));
    await Directory('${src.path}/sub').create();
    await _write('${src.path}/sub/nested.txt', utf8.encode('nested'));
    await Directory('${src.path}/sub/empty dir').create();
    final big = Uint8List(1024 * 1024);
    for (var i = 0; i < big.length; i++) {
      big[i] = i % 251;
    }
    final out = await File('${src.path}/big.bin').open(mode: FileMode.write);
    for (var i = 0; i < 20; i++) {
      await out.writeFrom(big);
    }
    await out.close();

    final winLog = MessageLog(rig.windows,
        where: (m) => m is SendOffer || m is ManifestPage);
    final phoneLog = MessageLog(rig.phone,
        where: (m) => m is TransferBegin || m is TransferEnd);
    final sender = await bindReverseSender(rig, LocalFileSource(src.path));
    final offer = await publishOffer(rig, sender);
    expect(offer.kind, ShareKind.folder);

    final result = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: _receiverInfo(offer),
      cancelGraceCloses: false,
    ).run().timeout(const Duration(seconds: 60));

    expect(result.outcome, TransferOutcome.completed,
        reason: '${result.code?.name}');
    expect(result.failed, 0);
    final root = '${dst.path}${Platform.pathSeparator}'
        '${src.path.split(Platform.pathSeparator).last}';
    await _expectSameFiles(src, Directory(root));
    expect(
        Directory('$root${Platform.pathSeparator}sub${Platform.pathSeparator}'
                'empty dir')
            .existsSync(),
        isTrue);
    expect(winLog.has((m) => m is SendOffer), isTrue);
    expect(winLog.has((m) => m is ManifestPage), isTrue);
    final winMessages = winLog.messages;
    expect(winMessages.indexWhere((m) => m is SendOffer),
        lessThan(winMessages.indexWhere((m) => m is ManifestPage)));
    expect(phoneLog.has((m) => m is TransferBegin), isTrue);
    expect(phoneLog.has((m) => m is TransferEnd), isTrue);
    final phoneMessages = phoneLog.messages;
    expect(phoneMessages.indexWhere((m) => m is TransferBegin),
        lessThan(phoneMessages.indexWhere((m) => m is TransferEnd)));
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('TC-131 re-sending the same folder skips every file', () async {
    final src = await _tree('fd_tc131_src_');
    final dst = await _tree('fd_tc131_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    await _write('${src.path}/a.txt', utf8.encode('a'));
    await Directory('${src.path}/sub').create();
    await _write('${src.path}/sub/b.txt', utf8.encode('b'));
    final sender = await bindReverseSender(rig, LocalFileSource(src.path));

    ShareInfoMsg infoFor(SendOffer offer) => _receiverInfo(offer);
    // 앱은 전송마다 새 Receiver/LocalDirDestStore를 만든다(§17.1).
    final firstOffer = await publishOffer(rig, sender);
    final first = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: infoFor(firstOffer),
    ).run().timeout(const Duration(seconds: 30));
    expect(first.outcome, TransferOutcome.completed);
    expect(first.ok, 2);

    final secondOffer = await publishOffer(rig, sender);
    final second = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: infoFor(secondOffer),
    ).run().timeout(const Duration(seconds: 30));
    expect(second.outcome, TransferOutcome.completed);
    final stored = _paths(dst).toList();
    expect(second.ok, 0,
        reason: '${second.outcome} ${second.code?.name} stored=$stored');
    expect(second.skipped, 2, reason: 'stored=$stored');
  });

  test('TC-132 validateWindowsRelPath and windowsSafeName', () async {
    for (final bad in ['CON', 'nul.txt', 'COM1', 'LPT9.log', 'a.', 'a ']) {
      expect(validateWindowsRelPath(bad), isFalse, reason: bad);
    }
    for (final good in ['CONSOLE', 'com10', 'note.txt', 'a/b.txt']) {
      expect(validateWindowsRelPath(good), isTrue, reason: good);
    }
    expect(windowsSafeName('CON'), '_CON');
    expect(windowsSafeName('nul.txt'), '_nul.txt');
    expect(windowsSafeName('a:b'), 'a_b');
    expect(windowsSafeName('abc. '), 'abc');
    expect(windowsSafeName(null), 'Phone_Folder');
    expect(windowsSafeName(''), 'Phone_Folder');
  });

  test('TC-133 reverse reserved names fail only their own entries', () async {
    final src = await _tree('fd_tc133_src_files_');
    final dst = await _tree('fd_tc133_dst_files_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final bad = await _write('${src.path}/safe.txt', utf8.encode('bad'));
    final good = await _write('${src.path}/good.txt', utf8.encode('good'));
    final sender = await bindReverseSender(
        rig, _RenamedSource(LocalFilesSource([bad.path, good.path]), {
      'safe.txt': 'nul.txt',
    }));
    final offer = await publishOffer(rig, sender);
    final result = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: true),
      info: _receiverInfo(offer),
    ).run().timeout(const Duration(seconds: 30));

    expect(result.outcome, TransferOutcome.partial);
    expect(result.ok, 1);
    expect(
      result.failures
          .where((f) => f.path == 'nul.txt' && f.code == FdErrorCode.DEST_INVALID_PATH),
      hasLength(1),
    );
    expect(File('${dst.path}/good.txt').readAsStringSync(), 'good');
    expect(File('${dst.path}/nul.txt').existsSync(), isFalse);
  });

  test('TC-133 reverse reserved directory fails its descendants too', () async {
    final src = await _tree('fd_tc133_src_dir_');
    final dst = await _tree('fd_tc133_dst_dir_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final child = await _write('${src.path}/child-real.txt', utf8.encode('child'));
    final ok = await _write('${src.path}/ok.txt', utf8.encode('ok'));
    final entries = <ManifestEntry>[
      ManifestEntry(i: 1, p: 'CON', d: true, s: 0),
      ManifestEntry(
          i: 2, p: 'CON/child.txt', d: false, s: 5, absPath: child.path),
      ManifestEntry(i: 3, p: 'ok.txt', d: false, s: 2, absPath: ok.path),
    ];
    final sender = await bindReverseSender(
        rig, _DeclaredSource(entries, {2: child.path, 3: ok.path}));
    final offer = await publishOffer(rig, sender);
    final result = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: true),
      info: _receiverInfo(offer),
    ).run().timeout(const Duration(seconds: 30));

    expect(result.outcome, TransferOutcome.partial);
    final failedPaths = result.failures.map((f) => f.path).toSet();
    expect(failedPaths, contains('CON'));
    expect(failedPaths, contains('CON/child.txt'));
    expect(File('${dst.path}/ok.txt').existsSync(), isTrue);
  });

  test('TC-136 closed offer rejects manifest_req with OFFER_EXPIRED', () async {
    final src = await _tree('fd_tc136a_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
    });
    final file = await _write('${src.path}/a.txt', utf8.encode('a'));
    final sender = await bindReverseSender(rig, LocalFilesSource([file.path]));
    //offer를 열었다가 닫은 뒤(= 수락 창이 지난 뒤) 늦게 온 manifest_req.
    await publishOffer(rig, sender);
    sender.closeOffer();
    // manifest_req는 R→S이므로 Windows가 보내고 폰 Sender가 받는다.
    // OFFER_EXPIRED는 폰 Sender가 보내고 Windows가 받는다.
    final errors = MessageLog(rig.windows, where: (m) => m is ErrorMsg);
    var closed = false;
    unawaited(rig.phone.closed.then((_) => closed = true));
    await rig.windows.send(const ManifestReq());
    await errors.wait(
      (m) => m is ErrorMsg && m.code == FdErrorCode.OFFER_EXPIRED,
      reason: 'OFFER_EXPIRED',
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(closed, isFalse, reason: '세션은 유지된다');
    expect(sender.state, ShareState.ready);
  });

  test('TC-136 blocked forward sender rejects manifest_req/transfer_begin',
      () async {
    final src = await _tree('fd_tc136b_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
    });
    final file = await _write('${src.path}/a.txt', utf8.encode('a'));
    final forward = await bindForwardSender(rig, LocalFilesSource([file.path]));
    forward.blocked = true;
    final errors = MessageLog(rig.phone, where: (m) => m is ErrorMsg);

    await rig.phone.send(const ManifestReq());
    await errors.wait(
      (m) => m is ErrorMsg && m.code == FdErrorCode.RECV_BUSY,
      reason: 'RECV_BUSY on manifest_req',
    );
    await rig.phone.send(const TransferBegin(shareId: 'x', files: 1, bytes: 1));
    await waitUntil(
      () => errors.messages
              .where((m) => m is ErrorMsg && m.code == FdErrorCode.RECV_BUSY)
              .length >=
          2,
      reason: 'RECV_BUSY on transfer_begin',
    );
  });

  test('TC-137 reverse kind=files lands directly in the receive base', () async {
    final dst = await _tree('fd_tc137_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(dst);
    });
    // SAF 소스는 로컬 경로가 없다. absPath를 붙이면 Sender의 early-fail을
    // 우회하게 되어 실기기에서 재현된 버그(모든 파일 FILE_READ_FAILED)를 놓친다.
    final sender = await bindReverseSender(
      rig,
      _SafShapedSource([
        ('a.txt', utf8.encode('hello')),
        ('zero.bin', const []),
      ]),
    );
    expect(sender.scan!.entries.every((e) => e.absPath == null), isTrue,
        reason: 'SAF 매니페스트에는 로컬 경로가 없다(§17.5)');
    final offer = await publishOffer(rig, sender);
    expect(offer.kind, ShareKind.files);
    expect(offer.name, isNull);

    final result = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: _receiverInfo(offer),
    ).run().timeout(const Duration(seconds: 30));

    expect(result.outcome, TransferOutcome.completed,
        reason: '${result.code?.name}');
    expect(result.ok, 2);
    expect(result.failed, 0);
    expect(File('${dst.path}/a.txt').readAsStringSync(), 'hello');
    expect(File('${dst.path}/zero.bin').lengthSync(), 0);
    expect(_paths(dst).toSet(), {'a.txt', 'zero.bin'},
        reason: '새 루트 폴더 없이 받는 위치 바로 아래에 저장된다');
  });

  test('TC-140 reverse Receiver sends progress every 500 ms', () async {
    final src = await _tree('fd_tc140_src_');
    final dst = await _tree('fd_tc140_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final chunk = Uint8List(512 * 1024);
    final out = await File('${src.path}/big.bin').open(mode: FileMode.write);
    for (var i = 0; i < 16; i++) {
      await out.writeFrom(chunk);
    }
    await out.close();

    final stamps = <DateTime>[];
    final subscription = rig.phone.messages.listen((message) {
      if (message is ProgressMsg) stamps.add(DateTime.now());
    });
    addTearDown(subscription.cancel);

    final sender = await bindReverseSender(
        rig, SlowReadSource(LocalFileSource(src.path), const Duration(milliseconds: 90)));
    final offer = await publishOffer(rig, sender);
    final result = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: _receiverInfo(offer),
    ).run().timeout(const Duration(seconds: 45));

    expect(result.outcome, TransferOutcome.completed);
    expect(stamps.length, greaterThanOrEqualTo(2), reason: '최소 2회 이상');
    for (var i = 1; i < stamps.length; i++) {
      // 사양의 500 ms 간격 + 200 ms 여유.
      expect(stamps[i].difference(stamps[i - 1]).inMilliseconds,
          lessThanOrEqualTo(1200));
    }
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('TC-144 cancel_req ends with cancelled and no temp file', () async {
    final src = await _tree('fd_tc144_src_');
    final dst = await _tree('fd_tc144_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final chunk = Uint8List(512 * 1024);
    final out = await File('${src.path}/big.bin').open(mode: FileMode.write);
    for (var i = 0; i < 12; i++) {
      await out.writeFrom(chunk);
    }
    await out.close();

    final sender = await bindReverseSender(
        rig, SlowReadSource(LocalFileSource(src.path), const Duration(milliseconds: 60)));
    final offer = await publishOffer(rig, sender);
    late final Receiver receiver;
    receiver = makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: _receiverInfo(offer),
      cancelGraceCloses: false,
      onProgress: (p) {
        if (p.currentReceived > 0) receiver.cancel();
      },
    );
    // transfer_cancelled는 Sender(폰)가 Windows로 보내므로 windows에서 관측한다.
    final ended = MessageLog(rig.windows, where: (m) => m is TransferCancelled);
    final started = DateTime.now();
    final result = await receiver.run().timeout(const Duration(seconds: 30));
    expect(result.outcome, TransferOutcome.cancelled);
    expect(DateTime.now().difference(started).inSeconds, lessThan(10));
    expect(ended.has((m) => m is TransferCancelled), isTrue);
    expect(
      _paths(dst).where((p) => p.contains('.fdtmp-')),
      isEmpty,
    );
  });

  test('TC-145 cancel during a slow hash emits transfer_cancelled within 1 s',
      () async {
    final src = await _tree('fd_tc145_src_');
    final dst = await _tree('fd_tc145_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final source = await _write('${src.path}/a.txt', utf8.encode('new'));
    // 같은 이름의 기존 파일이 있으면 Receiver가 file_hash_req를 보내므로
    // 송신 측의 느린 sha256이 실제로 수행된다(§17.11-2).
    await _write('${dst.path}/a.txt', utf8.encode('old'));
    final sender = await bindReverseSender(
        rig, SlowHashSource(LocalFilesSource([source.path]), const Duration(seconds: 3)));
    final offer = await publishOffer(rig, sender);
    final hashReqs = MessageLog(rig.phone, where: (m) => m is FileHashReq);
    final cancelled = MessageLog(rig.windows, where: (m) => m is TransferCancelled);
    final cancels = MessageLog(rig.phone, where: (m) => m is TransferCancel);
    final hashes = MessageLog(rig.windows, where: (m) => m is FileHashMsg);

    final receiver = makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: _receiverInfo(offer),
      cancelGraceCloses: false,
    );
    final run = receiver.run();
    await hashReqs.wait((m) => m is FileHashReq,
        timeout: const Duration(seconds: 10), reason: 'file_hash_req');
    final at = DateTime.now();
    receiver.cancel();
    await cancels.wait((m) => m is TransferCancel,
        timeout: const Duration(seconds: 2), reason: 'transfer_cancel');
    await cancelled.wait((m) => m is TransferCancelled,
        timeout: const Duration(seconds: 2), reason: 'transfer_cancelled');
    expect(DateTime.now().difference(at).inMilliseconds, lessThan(1200));
    final result = await run.timeout(const Duration(seconds: 20));
    expect(result.outcome, TransferOutcome.cancelled);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(hashes.messages, isEmpty, reason: '늦은 file_hash는 보내지 않는다');
  }, timeout: const Timeout(Duration(seconds: 45)));

  test('TC-146 cancelGraceCloses=false ends cancelled without bye', () async {
    final src = await _tree('fd_tc146_src_');
    final dst = await _tree('fd_tc146_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    await _write('${src.path}/a.txt', utf8.encode('a'));
    final sender = await bindReverseSender(
        rig, SlowReadSource(LocalFileSource(src.path), const Duration(milliseconds: 500)));
    final offer = await publishOffer(rig, sender);
    final ends = MessageLog(rig.phone, where: (m) => m is TransferEnd);
    var closed = false;
    unawaited(rig.windows.closed.then((_) => closed = true));

    final receiver = makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: _receiverInfo(offer),
      cancelGraceCloses: false,
    );
    final pages = MessageLog(rig.windows, where: (m) => m is ManifestPage);
    final run = receiver.run();
    // transfer_begin 전, 매니페스트 단계에서 취소한다.
    await pages.wait((m) => m is ManifestPage,
        timeout: const Duration(seconds: 10), reason: 'manifest_page');
    receiver.cancel();
    final result = await run.timeout(const Duration(seconds: 15));
    expect(result.outcome, TransferOutcome.cancelled, reason: 'failed 아님');
    await ends.wait(
      (m) => m is TransferEnd && m.result == TransferOutcome.cancelled,
      timeout: const Duration(seconds: 7),
      reason: 'transfer_end{cancelled}',
    );
    expect(closed, isFalse, reason: 'bye로 닫지 않는다');
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('TC-150 reverse conflict always copies (keeps original file)', () async {
    final src = await _tree('fd_tc150_src_');
    final dst = await _tree('fd_tc150_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final file = await _write('${src.path}/a.txt', utf8.encode('new'));
    await _write('${dst.path}/a.txt', utf8.encode('old'));
    final sender = await bindReverseSender(rig, LocalFilesSource([file.path]));
    final offer = await publishOffer(rig, sender);
    final result = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: _receiverInfo(offer),
      conflictPolicy: ConflictPolicy.copy,
    ).run().timeout(const Duration(seconds: 30));

    expect(result.outcome, TransferOutcome.completed);
    expect(result.ok, 1);
    expect(File('${dst.path}/a.txt').readAsStringSync(), 'old');
    expect(File('${dst.path}/a (1).txt').readAsStringSync(), 'new');
  });

  test('TC-151 local temp cleanup only removes the exact pattern', () async {
    final dst = await _tree('fd_tc151_');
    addTearDown(() => _rm(dst));
    await _write('${dst.path}/.fdtmp-12-a1b2c3', const [1]);
    await _write('${dst.path}/.fdtmp-note.txt', const [2]);
    await _write('${dst.path}/.fdtmp-3-nothex.txt', const [3]);
    await Directory('${dst.path}/.fdtmp-4-abcdef').create();

    final store = LocalDirDestStore(dst.path, windowsRules: false);
    await store.useBaseAsRoot();
    await store.stat('probe.txt'); // 첫 조회 시 정리

    expect(File('${dst.path}/.fdtmp-12-a1b2c3').existsSync(), isFalse);
    expect(File('${dst.path}/.fdtmp-note.txt').existsSync(), isTrue);
    expect(File('${dst.path}/.fdtmp-3-nothex.txt').existsSync(), isTrue);
    expect(Directory('${dst.path}/.fdtmp-4-abcdef').existsSync(), isTrue);
  });

  test('TC-160 send_offer/cancel_req round trip and failures cap at 50',
      () async {
    final offer = SendOffer(
      shareId: 'abc',
      kind: ShareKind.files,
      name: null,
      files: 2,
      dirs: 0,
      bytes: 7,
      excluded: 1,
    );
    final decodedOffer = decodeMessageFrame(encodeMessageFrame(offer));
    expect(decodedOffer, isA<SendOffer>());
    final roundTrip = decodedOffer as SendOffer;
    expect(roundTrip.shareId, offer.shareId);
    expect(roundTrip.kind, offer.kind);
    expect(roundTrip.name, offer.name);
    expect(roundTrip.files, offer.files);
    expect(roundTrip.bytes, offer.bytes);
    final decodedCancel = decodeMessageFrame(encodeMessageFrame(const CancelReq()));
    expect(decodedCancel, isA<CancelReq>());

    // 51개 실패를 실제 Receiver로 만들면 transfer_end.failures는 50개로 잘린다.
    final dst = await _tree('fd_tc160_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(dst);
    });
    final entries = <ManifestEntry>[
      for (var i = 0; i < 51; i++)
        ManifestEntry(i: i + 1, p: 'bad$i.', d: false, s: 1),
    ];
    final sender = await bindReverseSender(
        rig, _DeclaredSource(entries, const {}));
    final received = await publishOffer(rig, sender);
    final ends = MessageLog(rig.phone, where: (m) => m is TransferEnd);
    final result = await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: true),
      info: _receiverInfo(received),
    ).run().timeout(const Duration(seconds: 30));

    expect(result.failed, 51);
    await ends.wait((m) => m is TransferEnd, reason: 'transfer_end');
    final end = ends.messages.whereType<TransferEnd>().last;
    expect(end.failures, hasLength(50), reason: '최대 50개');
    expect(end.failed, 51);
    expect(end.failures.first.path, 'bad0.');
  }, timeout: const Timeout(Duration(seconds: 45)));

  test('TC-161 received files carry a Zone.Identifier on Windows', () async {
    if (!Platform.isWindows) return; // ADS 미지원 환경은 건너뜀
    final src = await _tree('fd_tc161_src_');
    final dst = await _tree('fd_tc161_dst_');
    final rig = await connectReleaseRig();
    addTearDown(() async {
      await rig.close();
      await _rm(src);
      await _rm(dst);
    });
    final file = await _write('${src.path}/a.exe', utf8.encode('MZ'));
    final sender = await bindReverseSender(rig, LocalFilesSource([file.path]));
    final offer = await publishOffer(rig, sender);
    await makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path,
          windowsRules: true, markDownloaded: true),
      info: _receiverInfo(offer),
    ).run().timeout(const Duration(seconds: 30));

    final ads = File('${dst.path}/a.exe:Zone.Identifier').readAsStringSync();
    expect(ads, contains('ZoneId=3'));
  }, skip: Platform.isWindows ? false : 'Windows 전용(ADS 미지원 환경)',
      timeout: const Timeout(Duration(seconds: 45)));

  test('TC-162 release log events are recorded without paths in INFO',
      () async {
    final logs = await _tree('fd_tc162_log_');
    final src = await _tree('fd_tc162_src_');
    final dst = await _tree('fd_tc162_dst_');
    addTearDown(() async {
      await _rm(logs);
      await _rm(src);
      await _rm(dst);
    });
    await FdLog.init(logs, minLevel: FdLevel.debug);
    final file = await _write('${src.path}/a.txt', utf8.encode('a'));
    final rig = await connectReleaseRig();
    addTearDown(rig.close);
    final sender = await bindReverseSender(rig, LocalFilesSource([file.path]));
    final offer = await publishOffer(rig, sender);
    final receiver = makeReceiver(
      session: rig.windows,
      store: LocalDirDestStore(dst.path, windowsRules: false),
      info: _receiverInfo(offer),
    );
    final run = receiver.run();
    receiver.cancel();
    await run.timeout(const Duration(seconds: 20));

    final text = File('${logs.path}/fd.log').readAsStringSync();
    final events = <String>[];
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final decoded = jsonDecode(line) as Map<String, dynamic>;
      events.add(decoded['ev'] as String);
      if (decoded['lvl'] == 'INFO') {
        expect(line, isNot(contains(src.path)), reason: 'INFO 경로 금지');
        expect(line, isNot(contains('content://')));
      }
    }
    // fd_core는 scan 이벤트만 남긴다. send_offer/recv_begin/cancel_req/
    // send_reject/share_selected/transfer_end.dir는 앱 컨트롤러 로그이며
    // app/test TC-162에서 확인한다.
    expect(events, contains('share_scanned'), reason: 'share_scanned 누락');
  }, timeout: const Timeout(Duration(seconds: 45)));
}
