import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/memory_dest_store.dart';

class _Rig {
  _Rig(this.http, this.serverWs, this.clientWs, this.server, this.client, this.sender);

  final HttpServer http;
  final WebSocket serverWs;
  final WebSocket clientWs;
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
    try {
      await clientWs.close();
    } catch (_) {}
    try {
      await serverWs.close();
    } catch (_) {}
    await http.close(force: true);
  }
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
      await Future<void>.delayed(const Duration(milliseconds: 10));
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
    if (request.uri.path != '/fd') {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    final ws = await WebSocketTransformer.upgrade(request);
    if (!accepted.isCompleted) accepted.complete(ws);
  });

  final clientWs = await WebSocket.connect('ws://127.0.0.1:${http.port}/fd');
  final serverWs = await accepted.future;

  final sender = Sender();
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

  sender.bind(server);
  server.messages.listen((message) async {
    if (message is AuthMsg) {
      server.markAuthenticated();
      await server.send(AuthOk(
        deviceId: await serverIdentity.deviceId(),
        deviceName: 'PC',
        hosts: const ['127.0.0.1'],
        port: http.port,
      ));
      await server.send(sender.shareInfo);
    }
  });

  final authResponse = client.messages
      .firstWhere((m) => m is AuthOk || m is ErrorMsg)
      .timeout(const Duration(seconds: 5));
  await client.send(AuthMsg(
    mode: 'pair',
    token: randomBytes(16),
    deviceName: 'test',
  ));
  final response = await authResponse;
  expect(response, isA<AuthOk>());
  client.markAuthenticated();

  return _Rig(http, serverWs, clientWs, server, client, sender);
}

Future<Directory> _makeSource() async {
  final root = await Directory.systemTemp.createTemp('fd_src_');
  await File('${root.path}/a.txt').writeAsString('hello');
  await File('${root.path}/empty.bin').writeAsBytes(const []);
  await File('${root.path}/한글 이름.txt').writeAsString('korean');
  await Directory('${root.path}/sub').create();
  await File('${root.path}/sub/nested.txt').writeAsString('nested content');
  await Directory('${root.path}/sub/empty dir').create();
  await File('${root.path}/Thumbs.db').writeAsBytes(const [1, 2, 3]);
  return root;
}

Future<Directory> _makeBigSource() async {
  final root = await Directory.systemTemp.createTemp('fd_big_');
  final chunk = Uint8List(1024 * 1024);
  for (var i = 0; i < chunk.length; i++) {
    chunk[i] = i % 251;
  }
  final file = await File('${root.path}/big.bin').open(mode: FileMode.write);
  for (var i = 0; i < 8; i++) {
    await file.writeFrom(chunk);
  }
  await file.close();
  return root;
}

Receiver _receiver(_Rig rig, MemoryDestStore store, ConflictPolicy policy) =>
    Receiver(
      session: rig.client,
      destStore: store,
      conflictPolicy: policy,
      shareInfo: rig.sender.shareInfo,
    );

void main() {
  test('copies full structure with matching paths and SHA-256', () async {
    final root = await _makeSource();
    final rig = await _startRig(LocalFileSource(root.path));
    addTearDown(() async {
      await rig.close();
      try {
        await root.delete(recursive: true);
      } catch (_) {}
    });

    final store = MemoryDestStore(rootName: shareRootName(root.path));
    final result =
        await _receiver(rig, store, ConflictPolicy.copy).run().timeout(
              const Duration(seconds: 30),
            );

    expect(result.outcome, TransferOutcome.completed, reason: result.code?.name);
    expect(result.ok, 4);
    expect(result.skipped, 0);
    expect(result.failed, 0);
    expect(
      store.paths,
      {
        'a.txt',
        'empty.bin',
        '한글 이름.txt',
        'sub',
        'sub/nested.txt',
        'sub/empty dir',
      },
    );
    expect(store.bytesOf('empty.bin'), isEmpty);
    expect(store.paths.where((p) => p.contains('.fdtmp-')), isEmpty);

    for (final rel in ['a.txt', 'empty.bin', '한글 이름.txt', 'sub/nested.txt']) {
      final file = File(
        '${root.path}${Platform.pathSeparator}'
        '${rel.replaceAll('/', Platform.pathSeparator)}',
      );
      final sourceHash =
          crypto.sha256.convert(await file.readAsBytes()).toString();
      expect(await store.sha256(rel), sourceHash, reason: rel);
      expect(store.bytesOf(rel)!.length, await file.length(), reason: rel);
    }
  });

  test('copies into LocalDirDestStore with matching paths and hashes', () async {
    final root = await _makeSource();
    final destRoot = await Directory.systemTemp.createTemp('fd_dst_');
    final rig = await _startRig(LocalFileSource(root.path));
    addTearDown(() async {
      await rig.close();
      for (final dir in [root, destRoot]) {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    });

    final result = await Receiver(
      session: rig.client,
      destStore: LocalDirDestStore(destRoot.path),
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: rig.sender.shareInfo,
    ).run().timeout(const Duration(seconds: 30));

    expect(result.outcome, TransferOutcome.completed, reason: result.code?.name);
    expect(result.ok, 4);

    final destBase =
        '${destRoot.path}${Platform.pathSeparator}${shareRootName(root.path)}';
    for (final rel in ['a.txt', 'empty.bin', '한글 이름.txt', 'sub/nested.txt']) {
      final sourcePath = '${root.path}${Platform.pathSeparator}'
          '${rel.replaceAll('/', Platform.pathSeparator)}';
      final destPath = '$destBase${Platform.pathSeparator}'
          '${rel.replaceAll('/', Platform.pathSeparator)}';
      final dest = File(destPath);
      expect(await dest.exists(), isTrue, reason: rel);
      expect(await dest.length(), await File(sourcePath).length(), reason: rel);
      expect(
        crypto.sha256.convert(await dest.readAsBytes()).toString(),
        crypto.sha256.convert(await File(sourcePath).readAsBytes()).toString(),
        reason: rel,
      );
    }
    expect(
      await Directory('$destBase${Platform.pathSeparator}sub'
              '${Platform.pathSeparator}empty dir')
          .exists(),
      isTrue,
    );
    await for (final entity in Directory(destBase).list(recursive: true)) {
      expect(entity.path.contains('.fdtmp-'), isFalse, reason: entity.path);
    }
  });

  test('conflict copy vs overwrite vs identical file', () async {
    final root = await _makeSource();
    final rig = await _startRig(LocalFileSource(root.path));
    addTearDown(() async {
      await rig.close();
      try {
        await root.delete(recursive: true);
      } catch (_) {}
    });

    final store = MemoryDestStore(rootName: shareRootName(root.path));
    store.seedFile('a.txt', utf8.encode('old'));

    final copyResult =
        await _receiver(rig, store, ConflictPolicy.copy).run().timeout(
              const Duration(seconds: 30),
            );
    expect(copyResult.outcome, TransferOutcome.completed);
    expect(copyResult.ok, 4);
    expect(utf8.decode(store.bytesOf('a.txt')!), 'old');
    expect(utf8.decode(store.bytesOf('a (1).txt')!), 'hello');

    store.seedFile('a.txt', utf8.encode('other'));
    final overwriteResult =
        await _receiver(rig, store, ConflictPolicy.overwrite).run().timeout(
              const Duration(seconds: 30),
            );
    expect(overwriteResult.outcome, TransferOutcome.completed);
    expect(overwriteResult.ok, 1);
    expect(overwriteResult.skipped, 3);
    expect(utf8.decode(store.bytesOf('a.txt')!), 'hello');

    final againResult =
        await _receiver(rig, store, ConflictPolicy.copy).run().timeout(
              const Duration(seconds: 30),
            );
    expect(againResult.outcome, TransferOutcome.completed);
    expect(againResult.ok, 0);
    expect(againResult.skipped, 4);
    expect(againResult.failed, 0);
  });

  test('empty source folder completes with no files', () async {
    final root = await Directory.systemTemp.createTemp('fd_empty_');
    final rig = await _startRig(LocalFileSource(root.path));
    addTearDown(() async {
      await rig.close();
      try {
        await root.delete(recursive: true);
      } catch (_) {}
    });

    final store = MemoryDestStore(rootName: shareRootName(root.path));
    final result =
        await _receiver(rig, store, ConflictPolicy.copy).run().timeout(
              const Duration(seconds: 30),
            );
    expect(result.outcome, TransferOutcome.completed);
    expect(result.ok, 0);
    expect(result.totalBytes, 0);
    expect(store.paths, isEmpty);
  });

  test('cancel mid-transfer leaves no temp file', () async {
    final root = await _makeBigSource();
    final rig = await _startRig(_SlowSource(LocalFileSource(root.path)));
    addTearDown(() async {
      await rig.close();
      try {
        await root.delete(recursive: true);
      } catch (_) {}
    });

    final store = MemoryDestStore(rootName: shareRootName(root.path));
    final receiver = _receiver(rig, store, ConflictPolicy.copy);
    receiver.onProgress = (progress) {
      if (progress.currentReceived > 0) receiver.cancel();
    };

    final result = await receiver.run().timeout(const Duration(seconds: 30));
    expect(result.outcome, TransferOutcome.cancelled);
    expect(store.paths.where((p) => p.contains('.fdtmp-')), isEmpty);
    expect(store.paths, isNot(contains('big.bin')));
  });

  test('disconnect mid-transfer fails with CONN_LOST and no temp file', () async {
    final root = await _makeBigSource();
    final rig = await _startRig(_SlowSource(LocalFileSource(root.path)));
    addTearDown(() async {
      await rig.close();
      try {
        await root.delete(recursive: true);
      } catch (_) {}
    });

    final store = MemoryDestStore(rootName: shareRootName(root.path));
    final receiver = _receiver(rig, store, ConflictPolicy.copy);
    var dropped = false;
    receiver.onProgress = (progress) {
      if (progress.currentReceived > 0 && !dropped) {
        dropped = true;
        unawaited(rig.client.close());
      }
    };

    final result = await receiver.run().timeout(const Duration(seconds: 30));
    expect(result.outcome, TransferOutcome.failed);
    expect(result.code, FdErrorCode.CONN_LOST);
    expect(store.paths.where((p) => p.contains('.fdtmp-')), isEmpty);
  });
}
