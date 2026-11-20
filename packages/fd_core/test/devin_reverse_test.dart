// Self-check for the release-extension work (§17). New file, not part of the
// existing test suite.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/memory_dest_store.dart';
import 'support/scripted_peer.dart';
import 'support/session_pair.dart';

class _Rig {
  _Rig(this.http, this.server, this.client, this.sender);

  final HttpServer http;
  final SecureSession server;
  final SecureSession client;
  final Sender sender;

  Future<void> close() async {
    try {
      await client.close();
    } catch (_) {}
    try {
      await server.close();
    } catch (_) {}
    await http.close(force: true);
  }
}

class _SlowSource implements FileSource, KindedSource {
  _SlowSource(this.inner);

  final FileSource inner;

  @override
  ShareKind get kind => kindOf(inner);

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() => inner.scan();

  @override
  Future<String> sha256(int id) => inner.sha256(id);

  @override
  Stream<Uint8List> openRead(int id) async* {
    await for (final chunk in inner.openRead(id)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      yield chunk;
    }
  }
}

Future<_Rig> _startRig(FileSource source) async {
  final serverIdentity = Identity.generate();
  final clientIdentity = Identity.generate();
  final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = Completer<WebSocket>();
  http.listen((request) async {
    final ws = await WebSocketTransformer.upgrade(request);
    if (!accepted.isCompleted) accepted.complete(ws);
  });

  final clientWs = await WebSocket.connect('ws://127.0.0.1:${http.port}/fd');
  final serverWs = await accepted.future;

  final sender = Sender(announceShareInfo: false, requireOffer: true);
  await sender.setSource(source);

  final serverFuture = SecureSession.accept(
    transport: WsTransport(serverWs),
    identity: serverIdentity,
  );
  final clientFuture = SecureSession.connect(
    transport: WsTransport(clientWs),
    identity: clientIdentity,
    serverStaticPub: await serverIdentity.publicKey(),
  );
  final server = await serverFuture;
  final client = await clientFuture;
  sender.bind(client);

  server.messages.listen((message) async {
    if (message is AuthMsg) {
      server.markAuthenticated();
      await server.send(AuthOk(
        deviceId: await serverIdentity.deviceId(),
        deviceName: 'PC',
        hosts: const ['127.0.0.1'],
        port: http.port,
      ));
    }
  });
  final ack = client.messages.firstWhere((m) => m is AuthOk).timeout(
        const Duration(seconds: 5),
      );
  await client.send(AuthMsg(
    mode: 'pair',
    token: randomBytes(16),
    deviceName: 'test',
  ));
  await ack;
  client.markAuthenticated();

  return _Rig(http, server, client, sender);
}

Future<TransferResult> _runReceiver(
  _Rig rig, {
  required DestStore store,
  required ShareKind kind,
  bool cancelAfterFirstProgress = false,
}) async {
  final offer = Completer<SendOffer>();
  final sub = rig.server.messages.listen((message) {
    if (message is SendOffer && !offer.isCompleted) offer.complete(message);
  });
  rig.sender.openOffer();
  final info = rig.sender.shareInfo;
  await rig.client.send(SendOffer(
    shareId: info.shareId ?? '',
    kind: info.kind,
    name: info.name,
    files: info.files,
    dirs: info.dirs,
    bytes: info.bytes,
    excluded: info.excluded,
  ));
  final received = await offer.future.timeout(const Duration(seconds: 5));
  await sub.cancel();

  late final Receiver receiver;
  receiver = Receiver(
    session: rig.server,
    destStore: store,
    conflictPolicy: ConflictPolicy.copy,
    shareInfo: ShareInfoMsg(
      shareId: received.shareId,
      name: received.kind == ShareKind.folder ? received.name : null,
      state: ShareState.ready,
      files: received.files,
      dirs: received.dirs,
      bytes: received.bytes,
      excluded: received.excluded,
      kind: received.kind,
    ),
    cancelGraceCloses: false,
    onProgress: (progress) {
      if (cancelAfterFirstProgress && progress.currentReceived > 0) {
        receiver.cancel();
      }
    },
  );
  return receiver.run().timeout(const Duration(seconds: 20));
}

void main() {
  test('§17.3 files share lands in the root and re-sends are skipped', () async {
    final source = await Directory.systemTemp.createTemp('fd_dev_files_');
    final dest = await Directory.systemTemp.createTemp('fd_dev_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      await dest.delete(recursive: true);
    });
    final one = File('${source.path}/a.txt')..writeAsStringSync('hello');
    final empty = File('${source.path}/zero.bin')..writeAsBytesSync(const []);
    final korean = File('${source.path}/한글 이름.txt')..writeAsStringSync('k');

    final files = LocalFilesSource([one.path, empty.path, korean.path]);
    final scan = await files.scan();
    expect(scan.files, 3);
    expect(scan.dirs, 0);
    expect(files.kind, ShareKind.files);

    final rig = await _startRig(files);
    addTearDown(rig.close);

    final store = LocalDirDestStore(dest.path, windowsRules: false);
    final first = await _runReceiver(rig, store: store, kind: ShareKind.files);
    expect(first.outcome, TransferOutcome.completed, reason: '${first.code}');
    expect(first.ok, 3);
    expect(first.skipped, 0);

    expect(File('${dest.path}/a.txt').existsSync(), isTrue);
    expect(File('${dest.path}/zero.bin').existsSync(), isTrue);
    expect(File('${dest.path}/한글 이름.txt').existsSync(), isTrue);
    expect(Directory('${dest.path}/fd_dev_files_').existsSync(), isFalse);
    expect(File('${dest.path}/a.txt').readAsStringSync(), 'hello');

    final second = await _runReceiver(rig, store: store, kind: ShareKind.files);
    expect(second.outcome, TransferOutcome.completed, reason: '${second.code}');
    expect(second.ok, 0);
    expect(second.skipped, 3);
  });

  test('§17.3 folder share keeps the tree under <root>/<name>', () async {
    final source = await Directory.systemTemp.createTemp('fd_dev_tree_');
    final dest = await Directory.systemTemp.createTemp('fd_dev_tree_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      await dest.delete(recursive: true);
    });
    File('${source.path}/a.txt').writeAsStringSync('a');
    File('${source.path}/empty.bin').writeAsBytesSync(const []);
    Directory('${source.path}/sub').createSync();
    File('${source.path}/sub/한글.txt').writeAsStringSync('nested');
    Directory('${source.path}/sub/empty dir').createSync();

    final rig = await _startRig(LocalFileSource(source.path));
    addTearDown(rig.close);

    final store = LocalDirDestStore(dest.path, windowsRules: false);
    final result = await _runReceiver(rig, store: store, kind: ShareKind.folder);
    expect(result.outcome, TransferOutcome.completed, reason: '${result.code}');
    expect(result.ok, 3);

    final root = Directory('${dest.path}/${rig.sender.shareInfo.name}');
    expect(root.existsSync(), isTrue);
    expect(File('${root.path}/a.txt').readAsStringSync(), 'a');
    expect(File('${root.path}/sub/한글.txt').readAsStringSync(), 'nested');
    expect(Directory('${root.path}/sub/empty dir').existsSync(), isTrue);
  });

  test('§17.6 cancel leaves no temp file and keeps the session', () async {
    final source = await Directory.systemTemp.createTemp('fd_dev_cancel_');
    final dest = await Directory.systemTemp.createTemp('fd_dev_cancel_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      await dest.delete(recursive: true);
    });
    final chunk = Uint8List(1024 * 1024);
    final file = File('${source.path}/big.bin').openSync(mode: FileMode.write);
    for (var i = 0; i < 8; i++) {
      file.writeFromSync(chunk);
    }
    file.closeSync();

    final rig = await _startRig(_SlowSource(LocalFileSource(source.path)));
    addTearDown(rig.close);

    final store = LocalDirDestStore(dest.path, windowsRules: false);
    final result = await _runReceiver(
      rig,
      store: store,
      kind: ShareKind.folder,
      cancelAfterFirstProgress: true,
    );
    expect(result.outcome, TransferOutcome.cancelled, reason: '${result.code}');
    expect(result.code, FdErrorCode.CANCELLED);
    expect(rig.client.isClosed, isFalse);

    final leftovers = dest
        .listSync(recursive: true)
        .where((entity) => entity.path.contains('.fdtmp-'))
        .toList();
    expect(leftovers, isEmpty);
  });

  test('§17.2 transfer_end carries at most 50 failures', () async {
    final pair = await connectSessionPair();
    addTearDown(pair.close);
    final files = <int, ScriptedFile>{};
    for (var i = 1; i <= 55; i++) {
      files[i] = ScriptedFile(
        path: 'f$i.bin',
        bytes: Uint8List.fromList([i, i, i, i]),
        wrongHashesRemaining: 2,
      );
    }
    final peer = ScriptedPeer(session: pair.server, files: files)..start();
    TransferEnd? end;
    pair.server.messages.listen((message) {
      if (message is TransferEnd) end = message;
    });
    final result = await Receiver(
      session: pair.client,
      destStore: MemoryDestStore(rootName: 'Folder'),
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: ShareInfoMsg(
        shareId: peer.shareId,
        name: 'Folder',
        state: ShareState.ready,
        files: files.length,
      ),
    ).run().timeout(const Duration(seconds: 30));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(result.failed, 55);
    expect(end, isNotNull);
    expect(end!.failures.length, 50);
    expect(end!.failures.first.path, 'f1.bin');
    expect(end!.failures.first.code, FdErrorCode.FILE_HASH_MISMATCH);
  });

  test('§17.2 new messages round trip and kind defaults to folder', () {
    final offer = SendOffer(
      shareId: 'abc',
      kind: ShareKind.files,
      name: null,
      files: 3,
      dirs: 0,
      bytes: 42,
      excluded: 1,
    );
    final decoded = decodeControlJson(
      jsonDecode(jsonEncode(offer.toJson())) as Map<String, dynamic>,
    );
    expect(decoded, isA<SendOffer>());
    final typed = decoded as SendOffer;
    expect(typed.shareId, 'abc');
    expect(typed.kind, ShareKind.files);
    expect(typed.name, isNull);
    expect(typed.excluded, 1);

    expect(
      decodeControlJson({'type': 'cancel_req'}),
      isA<CancelReq>(),
    );

    final info = decodeControlJson({
      'type': 'share_info',
      'shareId': 's',
      'name': 'Folder',
      'state': 'ready',
      'files': 1,
      'dirs': 0,
      'bytes': 1,
      'excluded': 0,
    }) as ShareInfoMsg;
    expect(info.kind, ShareKind.folder);

    final page = decodeControlJson({
      'type': 'manifest_page',
      'shareId': 's',
      'page': 0,
      'entries': const [],
      'last': true,
    }) as ManifestPage;
    expect(page.kind, ShareKind.folder);

    final end = decodeControlJson({
      'type': 'transfer_end',
      'result': 'partial',
      'ok': 1,
      'skipped': 0,
      'failed': 2,
      'failures': [
        {'p': 'a.txt', 'code': 'FILE_WRITE_FAILED'},
      ],
    }) as TransferEnd;
    expect(end.failures.single.path, 'a.txt');
    expect(end.failures.single.code, FdErrorCode.FILE_WRITE_FAILED);
  });

  test('§17.6/§17.11 Windows name rules', () {
    expect(validateWindowsRelPath('a/b.txt'), isTrue);
    expect(validateWindowsRelPath('CON'), isFalse);
    expect(validateWindowsRelPath('sub/nul.txt'), isFalse);
    expect(validateWindowsRelPath('trailing.'), isFalse);
    expect(validateWindowsRelPath('trailing '), isFalse);
    expect(windowsSafeName(null), 'Phone_Folder');
    expect(windowsSafeName(''), 'Phone_Folder');
    expect(windowsSafeName('CON'), '_CON');
    expect(windowsSafeName('nul.txt'), '_nul.txt');
    expect(windowsSafeName('a:b'), 'a_b');
    expect(windowsSafeName('dots...'), 'dots');
  });

  test('§17.3 LocalFilesSource excludes bad entries and numbers duplicates',
      () async {
    final root = await Directory.systemTemp.createTemp('fd_dev_pick_');
    addTearDown(() => root.delete(recursive: true));
    final one = File('${root.path}/same.txt')..writeAsStringSync('1');
    final two = File('${root.path}/Same.txt')..writeAsStringSync('2');
    final bad = File('${root.path}/a:b.txt')..writeAsStringSync('3');
    final dir = Directory('${root.path}/folder')..createSync();
    final source = LocalFilesSource([one.path, two.path, bad.path, dir.path]);
    final scan = await source.scan();

    expect(scan.files, 2);
    expect(scan.excluded, 2);
    expect(scan.entries.map((e) => e.p).toSet(), {'Same.txt', 'same (1).txt'});
  });
}
