import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/fake_relay.dart';
import 'support/memory_dest_store.dart';
import 'support/session_pair.dart';

final RegExp _roomId = RegExp(r'^[A-Za-z0-9_-]{43}$');

Future<void> _until(bool Function() ready, {String reason = 'condition'}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('timed out waiting for $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
}

Future<String> _hkdf(Uint8List ikm, String salt, String info) async {
  final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final derived = await hkdf.deriveKey(
    secretKey: SecretKey(ikm),
    nonce: utf8.encode(salt),
    info: utf8.encode(info),
  );
  return b64urlEncode(await derived.extractBytes());
}

class _Tap implements Transport {
  _Tap(this.inner);

  final Transport inner;
  final List<int> binarySizes = <int>[];

  @override
  Stream<Object> get incoming => inner.incoming;

  @override
  void sendText(String text) => inner.sendText(text);

  @override
  void sendBinary(Uint8List bytes) {
    binarySizes.add(bytes.length);
    inner.sendBinary(bytes);
  }

  @override
  Future<void> close([int code = 1000, String? reason]) => inner.close(code, reason);

  @override
  Future<void> get done => inner.done;

  @override
  int? get closeCode => inner.closeCode;
}

class _CountingSource implements FileSource {
  _CountingSource(this.inner);

  final FileSource inner;
  final List<int> chunks = <int>[];

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() => inner.scan();

  @override
  Future<String> sha256(int id) => inner.sha256(id);

  @override
  Stream<Uint8List> openRead(int id) async* {
    await for (final chunk in inner.openRead(id)) {
      chunks.add(chunk.length);
      yield chunk;
    }
  }
}

Future<Directory> _tree() async {
  final root = await Directory.systemTemp.createTemp('fd_relay_src_');
  await File('${root.path}/a.txt').writeAsString('hello');
  await File('${root.path}/empty.bin').writeAsBytes(const []);
  await File('${root.path}/한글 이름.txt').writeAsString('한글');
  await Directory('${root.path}/sub').create();
  await Directory('${root.path}/sub/empty dir').create();
  await File('${root.path}/sub/nested.txt').writeAsString('nested');
  final big = Uint8List(300 * 1024);
  for (var i = 0; i < big.length; i++) {
    big[i] = i % 251;
  }
  await File('${root.path}/big.bin').writeAsBytes(big);
  return root;
}

Future<void> _expectHashes(Directory root, MemoryDestStore store, List<String> rels) async {
  for (final rel in rels) {
    final file = File(
      '${root.path}${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}',
    );
    expect(store.bytesOf(rel)!.length, await file.length(), reason: rel);
    expect(
      await store.sha256(rel),
      crypto.sha256.convert(await file.readAsBytes()).toString(),
      reason: rel,
    );
  }
}

void main() {
  test('TC-200 trustedRoomId matches on both sides and rejects a zero DH', () async {
    final android = Identity.generate();
    final windows = Identity.generate();
    final other = Identity.generate();
    final a = await trustedRoomId(
      await android.keyPair(),
      SimplePublicKey(await windows.publicKey(), type: KeyPairType.x25519),
    );
    final w = await trustedRoomId(
      await windows.keyPair(),
      SimplePublicKey(await android.publicKey(), type: KeyPairType.x25519),
    );
    expect(a, w);
    expect(a.length, 43);
    expect(_roomId.hasMatch(a), isTrue);
    final different = await trustedRoomId(
      await android.keyPair(),
      SimplePublicKey(await other.publicKey(), type: KeyPairType.x25519),
    );
    expect(different, isNot(a));
    expect(
      trustedRoomId(
        await android.keyPair(),
        SimplePublicKey(Uint8List(32), type: KeyPairType.x25519),
      ),
      throwsA(
        isA<FdError>().having((e) => e.code, 'code', FdErrorCode.PROTO_BAD_FRAME),
      ),
    );
  });

  test('TC-201 pairRoomId is stable, distinct, and not the trusted derivation', () async {
    final token = randomBytes(16);
    final other = randomBytes(16);
    final first = await pairRoomId(token);
    expect(await pairRoomId(token), first);
    expect(await pairRoomId(other), isNot(first));
    expect(first.length, 43);
    expect(_roomId.hasMatch(first), isTrue);

    final ikm = randomBytes(32);
    final asPair = await pairRoomId(ikm);
    final asTrusted = await _hkdf(ikm, 'fd2-room', 'fd2 trusted room id');
    final expectedPair = await _hkdf(ikm, 'fd2-pair-room', 'fd2 pair room id');
    expect(asPair, expectedPair);
    expect(asPair, isNot(asTrusted));
    expect(asPair.length, 43);
  });

  test('TC-202 relay control frames stay on events; connectRelay waits for ready', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final room = await pairRoomId(randomBytes(16));
    final alone = await connectRelay(
      baseUrl: relay.wsBase,
      roomId: room,
      role: RelayRole.host,
      timeout: const Duration(seconds: 2),
    );
    addTearDown(alone.close);
    expect(alone.peerPresent, isFalse);

    final events = <RelayEvent>[];
    final incoming = <Object>[];
    alone.events.listen(events.add);
    alone.incoming.listen(incoming.add);
    final guest = await connectRelay(
      baseUrl: relay.wsBase,
      roomId: room,
      role: RelayRole.guest,
      timeout: const Duration(seconds: 2),
    );
    addTearDown(guest.close);
    expect(guest.peerPresent, isTrue);
    await _until(() => events.any((e) => e is RelayPeerJoined), reason: 'peer_joined');
    guest.sendText(jsonEncode({'type': 'hello', 'v': 2}));
    guest.sendText(jsonEncode({'relay': 'unknown_kind'}));
    guest.sendBinary(Uint8List.fromList([1, 2, 3, 4]));
    await _until(
      () => incoming.length >= 2,
      reason: 'hello and binary',
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events.whereType<RelayPeerJoined>(), isNotEmpty);
    expect(incoming.whereType<String>().any((s) => s.contains('peer_joined')), isFalse);
    expect(incoming.whereType<String>().any((s) => s.contains('unknown_kind')), isFalse);
    expect(incoming.whereType<String>().single, contains('"type":"hello"'));
    expect(incoming.whereType<Uint8List>().single, Uint8List.fromList([1, 2, 3, 4]));
  });

  test('TC-203 upgrade headers, bad accept, and missing ready', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final room = 'a' * 43;
    final transport = await connectRelay(
      baseUrl: relay.wsBase,
      roomId: room,
      role: RelayRole.guest,
      timeout: const Duration(seconds: 2),
      random: Random(1),
    );
    addTearDown(transport.close);
    expect(relay.upgrades, isNotEmpty);
    final capture = relay.upgrades.last;
    expect(capture.uri.scheme, 'http');
    expect(capture.uri.path, '/v1/room/$room');
    expect(capture.uri.queryParameters['role'], 'guest');
    expect(capture['sec-websocket-version'], '13');
    expect(capture['sec-websocket-key'], isNotNull);
    expect(capture['sec-websocket-key']!.isNotEmpty, isTrue);
    expect(capture['sec-websocket-extensions'], anyOf(isNull, isEmpty));

    relay.corruptAccept = true;
    await expectLater(
      connectRelay(
        baseUrl: relay.wsBase,
        roomId: room,
        role: RelayRole.host,
        timeout: const Duration(seconds: 2),
      ),
      throwsA(
        isA<FdError>().having((e) => e.code, 'code', FdErrorCode.RELAY_UNAVAILABLE),
      ),
    );

    final stalled = await FakeRelay.start();
    addTearDown(stalled.close);
    stalled.stallReady = true;
    final watch = Stopwatch()..start();
    await expectLater(
      connectRelay(
        baseUrl: stalled.wsBase,
        roomId: room,
        role: RelayRole.guest,
        timeout: const Duration(milliseconds: 300),
      ),
      throwsA(
        isA<FdError>().having((e) => e.code, 'code', FdErrorCode.RELAY_UNAVAILABLE),
      ),
    );
    expect(watch.elapsed.inMilliseconds, lessThan(2000));
  });

  test('TC-210 forward copy over the fake relay keeps paths, hashes, and chunk bounds', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final root = await _tree();
    addTearDown(() => root.delete(recursive: true));
    final room = await pairRoomId(randomBytes(16));
    final windows = Identity.generate();
    final phone = Identity.generate();
    final host = _Tap(await connectRelay(
      baseUrl: relay.wsBase,
      roomId: room,
      role: RelayRole.host,
    ));
    addTearDown(host.close);
    final guest = await connectRelay(
      baseUrl: relay.wsBase,
      roomId: room,
      role: RelayRole.guest,
    );
    addTearDown(guest.close);
    final serverFuture = SecureSession.accept(
      transport: host,
      identity: windows,
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: const Duration(seconds: 30),
    );
    final clientFuture = SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: await windows.publicKey(),
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: const Duration(seconds: 30),
    );
    final server = await serverFuture;
    final client = await clientFuture;
    addTearDown(server.close);
    addTearDown(client.close);
    final source = _CountingSource(LocalFileSource(root.path));
    final sender = Sender();
    await sender.setSource(source);
    sender.bind(server);
    server.messages.listen((message) async {
      if (message is AuthMsg) {
        server.markAuthenticated();
        await server.send(AuthOk(
          deviceId: await windows.deviceId(),
          deviceName: 'PC',
          hosts: const ['127.0.0.1'],
          port: 1,
        ));
        await server.send(sender.shareInfo);
      }
    });
    final authed = client.messages.firstWhere((m) => m is AuthOk);
    await client.send(AuthMsg(mode: 'resume', deviceName: 'Phone'));
    expect(await authed.timeout(const Duration(seconds: 5)), isA<AuthOk>());
    client.markAuthenticated();
    final store = MemoryDestStore(rootName: source.rootName);
    final result = await Receiver(
      session: client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
    ).run().timeout(const Duration(seconds: 30));
    expect(result.outcome, TransferOutcome.completed, reason: result.code?.name);
    expect(
      store.paths,
      containsAll([
        'a.txt',
        'empty.bin',
        '한글 이름.txt',
        'sub',
        'sub/empty dir',
        'sub/nested.txt',
        'big.bin',
      ]),
    );
    await _expectHashes(root, store, [
      'a.txt',
      'empty.bin',
      '한글 이름.txt',
      'sub/nested.txt',
      'big.bin',
    ]);
    expect(source.chunks, isNotEmpty);
    expect(source.chunks.every((n) => n <= chunkSize), isTrue);
    expect(source.chunks.any((n) => n == chunkSize), isTrue, reason: '300 KiB file is split');
    expect(host.binarySizes, isNotEmpty);
    expect(host.binarySizes.every((n) => n <= 1024 * 1024), isTrue);
  });

  test('TC-212 reverse folder and three files land in LocalDirDestStore', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final folder = await Directory.systemTemp.createTemp('fd_rev_folder_');
    final files = await Directory.systemTemp.createTemp('fd_rev_files_');
    final dest = await Directory.systemTemp.createTemp('fd_rev_dest_');
    addTearDown(() async {
      for (final dir in [folder, files, dest]) {
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });
    await Directory('${folder.path}/nested').create();
    await File('${folder.path}/nested/a.txt').writeAsString('folder-a');
    await File('${files.path}/1.txt').writeAsString('one');
    await File('${files.path}/2.txt').writeAsString('two');
    await File('${files.path}/3.txt').writeAsString('three');

    Future<void> runOnce(FileSource source) async {
      final room = await pairRoomId(randomBytes(16));
      final windows = Identity.generate();
      final phone = Identity.generate();
      final host = await connectRelay(
        baseUrl: relay.wsBase,
        roomId: room,
        role: RelayRole.host,
      );
      final guest = await connectRelay(
        baseUrl: relay.wsBase,
        roomId: room,
        role: RelayRole.guest,
      );
      final serverFuture = SecureSession.accept(
        transport: host,
        identity: windows,
        pingInterval: const Duration(hours: 1),
      );
      final clientFuture = SecureSession.connect(
        transport: guest,
        identity: phone,
        serverStaticPub: await windows.publicKey(),
        pingInterval: const Duration(hours: 1),
      );
      final server = await serverFuture;
      final client = await clientFuture;
      server.markAuthenticated();
      client.markAuthenticated();
      final sender = Sender(announceShareInfo: false, requireOffer: true);
      await sender.setSource(source);
      sender.bind(client);
      final incoming = server.messages.firstWhere((m) => m is SendOffer);
      sender.openOffer();
      await client.send(SendOffer(
        shareId: sender.shareInfo.shareId ?? '',
        kind: sender.shareInfo.kind,
        name: sender.shareInfo.name,
        files: sender.shareInfo.files,
        dirs: sender.shareInfo.dirs,
        bytes: sender.shareInfo.bytes,
        excluded: sender.shareInfo.excluded,
      ));
      final got = await incoming.timeout(const Duration(seconds: 5)) as SendOffer;
      final result = await Receiver(
        session: server,
        destStore: LocalDirDestStore(dest.path, windowsRules: false),
        conflictPolicy: ConflictPolicy.copy,
        shareInfo: ShareInfoMsg(
          shareId: got.shareId,
          name: got.name,
          state: ShareState.ready,
          files: got.files,
          dirs: got.dirs,
          bytes: got.bytes,
          excluded: got.excluded,
          kind: got.kind,
        ),
        cancelGraceCloses: false,
      ).run().timeout(const Duration(seconds: 20));
      expect(result.outcome, TransferOutcome.completed, reason: result.code?.name);
      await server.close();
      await client.close();
    }

    await runOnce(LocalFileSource(folder.path));
    await runOnce(LocalFilesSource([
      '${files.path}/1.txt',
      '${files.path}/2.txt',
      '${files.path}/3.txt',
    ]));

    final folderRoot = shareRootName(folder.path);
    final nested = File(
      '${dest.path}${Platform.pathSeparator}$folderRoot'
      '${Platform.pathSeparator}nested${Platform.pathSeparator}a.txt',
    );
    expect(await nested.exists(), isTrue);
    expect(await nested.readAsString(), 'folder-a');
    for (final name in ['1.txt', '2.txt', '3.txt']) {
      final saved = File('${dest.path}${Platform.pathSeparator}$name');
      expect(await saved.exists(), isTrue, reason: name);
      expect(
        crypto.sha256.convert(await saved.readAsBytes()).toString(),
        crypto.sha256.convert(await File('${files.path}/$name').readAsBytes()).toString(),
        reason: name,
      );
    }
  });

  test('TC-226 confirm codes match the spec formula and both transcripts', () async {
    final transcript = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
    final digest = crypto.sha256.convert([
      ...utf8.encode('fd2-confirm'),
      ...transcript,
    ]).bytes;
    final expected = ((digest[0] << 8 | digest[1]) % 10000).toString().padLeft(4, '0');
    expect(confirmCode(transcript), expected);
    expect(confirmCode(transcript).length, 4);
    expect(confirmCode(Uint8List(32)), hasLength(4));

    final pair = await connectSessionPair();
    addTearDown(pair.close);
    expect(pair.server.transcriptHash, pair.client.transcriptHash);
    expect(pair.server.transcriptHash, isNot(Uint8List(0)));
    expect(confirmCode(pair.server.transcriptHash), confirmCode(pair.client.transcriptHash));
  });

  test('TC-230 a silent guest becomes CONN_LOST within the scaled 13s watchdog', () async {
    const scale = 10;
    final timeout = Duration(milliseconds: 13000 ~/ scale);
    final tick = Duration(milliseconds: 500 ~/ scale);
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final root = await Directory.systemTemp.createTemp('fd_silent_');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/a.txt').writeAsBytes(Uint8List(64 * 1024));
    final room = await pairRoomId(randomBytes(16));
    final windows = Identity.generate();
    final phone = Identity.generate();
    final host = await connectRelay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.host);
    final guest = await connectRelay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final serverFuture = SecureSession.accept(
      transport: host,
      identity: windows,
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: timeout,
      watchdogTick: tick,
    );
    final clientFuture = SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: await windows.publicKey(),
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: const Duration(seconds: 30),
      watchdogTick: tick,
    );
    final server = await serverFuture;
    final client = await clientFuture;
    final source = LocalFileSource(root.path);
    final sender = Sender();
    await sender.setSource(source);
    sender.bind(server);
    server.messages.listen((message) async {
      if (message is AuthMsg) {
        server.markAuthenticated();
        await server.send(AuthOk(
          deviceId: await windows.deviceId(),
          deviceName: 'PC',
          hosts: const ['127.0.0.1'],
          port: 1,
        ));
        await server.send(sender.shareInfo);
      }
    });
    final authed = client.messages.firstWhere((m) => m is AuthOk);
    await client.send(AuthMsg(mode: 'resume', deviceName: 'Phone'));
    await authed.timeout(const Duration(seconds: 5));
    client.markAuthenticated();
    final dest = await Directory.systemTemp.createTemp('fd_silent_dst_');
    addTearDown(() => dest.delete(recursive: true));
    final store = LocalDirDestStore(dest.path, windowsRules: false);
    final running = Receiver(
      session: client,
      destStore: store,
      conflictPolicy: ConflictPolicy.copy,
      shareInfo: sender.shareInfo,
    ).run();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    relay.dropFrom.add('guest');
    final silentAt = DateTime.now();
    final error = await server.closed.timeout(timeout + tick + const Duration(seconds: 2));
    final elapsed = DateTime.now().difference(silentAt);
    expect(error?.code, FdErrorCode.CONN_LOST);
    expect(elapsed.inMilliseconds, greaterThanOrEqualTo(timeout.inMilliseconds - tick.inMilliseconds));
    expect(
      elapsed.inMilliseconds,
      lessThanOrEqualTo(timeout.inMilliseconds + tick.inMilliseconds + 400),
    );
    try {
      await running.timeout(const Duration(seconds: 5));
    } catch (_) {}
    await for (final entity in Directory(dest.path).list(recursive: true)) {
      expect(entity.path.contains('.fdtmp-'), isFalse, reason: entity.path);
    }
  });

  test('TC-231 a code-less guest drop closes the host with 4104 immediately', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final room = await pairRoomId(randomBytes(16));
    final windows = Identity.generate();
    final phone = Identity.generate();
    final host = await connectRelay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.host);
    final guest = await connectRelay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final serverFuture = SecureSession.accept(
      transport: host,
      identity: windows,
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: const Duration(seconds: 30),
    );
    final clientFuture = SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: await windows.publicKey(),
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: const Duration(seconds: 30),
    );
    final server = await serverFuture;
    final client = await clientFuture;
    server.markAuthenticated();
    client.markAuthenticated();
    final started = DateTime.now();
    expect(relay.socketsIn(room), 2, reason: 'rooms=${relay.roomIds}');
    relay.abort(room, 'guest');
    final error = await server.closed.timeout(const Duration(seconds: 3));
    expect(error?.code, FdErrorCode.CONN_LOST);
    expect(host.closeCode, 4104);
    expect(DateTime.now().difference(started).inMilliseconds, lessThan(1000));
  });

  test('TC-240 connectRelay maps failures and logs relay_fail stage', () async {
    final logDir = await Directory.systemTemp.createTemp('fd_relay_log_');
    addTearDown(() => logDir.delete(recursive: true));
    await FdLog.init(logDir, minLevel: FdLevel.debug);

    Future<FdError> fail(Future<RelayTransport> Function() run) async {
      try {
        final transport = await run();
        await transport.close();
        throw StateError('expected FdError');
      } on FdError catch (error) {
        return error;
      }
    }

    String? stageOf(String needle) {
      final lines = FdLog.logFile!.readAsLinesSync();
      for (final line in lines.reversed) {
        final json = jsonDecode(line) as Map<String, dynamic>;
        if (json['ev'] != 'relay_fail') continue;
        final data = json['data'];
        if (data is Map && '$data'.contains(needle)) {
          return data['stage'] as String?;
        }
      }
      final last = lines.reversed
          .map((line) => jsonDecode(line) as Map<String, dynamic>)
          .firstWhere((json) => json['ev'] == 'relay_fail');
      return (last['data'] as Map)['stage'] as String?;
    }

    final reset = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    reset.listen((socket) => socket.destroy());
    addTearDown(reset.close);
    final socketError = await fail(() => connectRelay(
          baseUrl: Uri.parse('ws://127.0.0.1:${reset.port}'),
          roomId: 'b' * 43,
          role: RelayRole.guest,
          timeout: const Duration(seconds: 3),
          httpClientFactory: HttpClient.new,
        ));
    expect(
      socketError.code,
      FdErrorCode.NET_NO_INTERNET,
      reason: FdLog.logFile?.readAsStringSync(),
    );
    expect(stageOf('socket') ?? stageOf('dns'), anyOf('socket', 'dns'));

    final dns = await fail(() => connectRelay(
          baseUrl: Uri.parse('ws://fd-no-such-host.invalid'),
          roomId: 'b' * 43,
          role: RelayRole.guest,
          timeout: const Duration(seconds: 3),
          httpClientFactory: HttpClient.new,
        ));
    expect(dns.code, FdErrorCode.NET_NO_INTERNET);
    expect(stageOf('dns'), 'dns');

    final plain = await FakeRelay.start();
    addTearDown(plain.close);
    final tls = await fail(() => connectRelay(
          baseUrl: Uri.parse('wss://127.0.0.1:${plain.port}'),
          roomId: 'c' * 43,
          role: RelayRole.guest,
          timeout: const Duration(seconds: 3),
          httpClientFactory: HttpClient.new,
        ));
    expect(tls.code, FdErrorCode.NET_NO_INTERNET);
    expect(stageOf('tls'), 'tls');

    Future<void> expectStatus(int status, String? header, FdErrorCode code, String stage) async {
      final relay = await FakeRelay.start();
      addTearDown(relay.close);
      relay.forcedStatus = status;
      relay.forcedError = header;
      relay.omitErrorHeader = header == null;
      final error = await fail(() => connectRelay(
            baseUrl: relay.wsBase,
            roomId: 'd' * 43,
            role: RelayRole.guest,
            timeout: const Duration(seconds: 2),
            httpClientFactory: HttpClient.new,
          ));
      expect(error.code, code, reason: '$status $header');
      expect(stageOf(stage), stage, reason: '$status $header');
    }

    await expectStatus(503, 'quota', FdErrorCode.RELAY_QUOTA, 'http');
    await expectStatus(429, null, FdErrorCode.RELAY_QUOTA, 'http');
    await expectStatus(503, null, FdErrorCode.RELAY_QUOTA, 'http');
    await expectStatus(429, 'rate_limited', FdErrorCode.RELAY_UNAVAILABLE, 'http');
    await expectStatus(503, 'unavailable', FdErrorCode.RELAY_UNAVAILABLE, 'http');
    await expectStatus(500, null, FdErrorCode.RELAY_UNAVAILABLE, 'http');

    final bad = await FakeRelay.start();
    addTearDown(bad.close);
    bad.corruptAccept = true;
    final upgrade = await fail(() => connectRelay(
          baseUrl: bad.wsBase,
          roomId: 'e' * 43,
          role: RelayRole.host,
          timeout: const Duration(seconds: 2),
          httpClientFactory: HttpClient.new,
        ));
    expect(upgrade.code, FdErrorCode.RELAY_UNAVAILABLE);
    expect(stageOf('upgrade'), 'upgrade');

    final stalled = await FakeRelay.start();
    addTearDown(stalled.close);
    stalled.stallReady = true;
    final timeout = await fail(() => connectRelay(
          baseUrl: stalled.wsBase,
          roomId: 'f' * 43,
          role: RelayRole.guest,
          timeout: const Duration(milliseconds: 250),
          httpClientFactory: HttpClient.new,
        ));
    expect(timeout.code, FdErrorCode.RELAY_UNAVAILABLE);
    expect(stageOf('timeout'), 'timeout');
  });

  test('TC-253 v2 peers complete the handshake', () async {
    expect(kProtocolVersion, 2);
    final pair = await connectSessionPair();
    addTearDown(pair.close);
    expect(pair.server.transcriptHash, isNotEmpty);
    expect(pair.client.transcriptHash, pair.server.transcriptHash);
  });

  test('TC-280 watchdog fires after 13s scaled, not at 12.5s, within one tick', () async {
    const scale = 10;
    final timeout = Duration(milliseconds: 13000 ~/ scale);
    final tick = Duration(milliseconds: 500 ~/ scale);
    final aliveAt = Duration(milliseconds: 12500 ~/ scale);
    final identity = Identity.generate();
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final room = await pairRoomId(randomBytes(16));
    final host = await connectRelay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.host);
    final guest = await connectRelay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final watchedFuture = SecureSession.accept(
      transport: host,
      identity: identity,
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: timeout,
      watchdogTick: tick,
    );
    final otherFuture = SecureSession.connect(
      transport: guest,
      identity: Identity.generate(),
      serverStaticPub: await identity.publicKey(),
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: const Duration(seconds: 30),
    );
    final watched = await watchedFuture;
    final other = await otherFuture;
    watched.markAuthenticated();
    other.markAuthenticated();
    relay.dropFrom.add('guest');
    final started = DateTime.now();
    await Future<void>.delayed(aliveAt);
    expect(watched.isClosed, isFalse, reason: 'still alive at scaled 12.5s');
    final error = await watched.closed.timeout(timeout);
    final elapsed = DateTime.now().difference(started);
    expect(error?.code, FdErrorCode.CONN_LOST);
    expect(elapsed.inMilliseconds, greaterThanOrEqualTo(timeout.inMilliseconds - 20));
    expect(
      elapsed.inMilliseconds,
      lessThanOrEqualTo(timeout.inMilliseconds + tick.inMilliseconds + 400),
      reason: 'detection delay exceeds one watchdog tick',
    );
  });

}

