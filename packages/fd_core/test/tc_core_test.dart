import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/session_pair.dart';

void main() {
  final publicKey = randomBytes(32);
  final token = randomBytes(16);

  PairUri sample() => PairUri(
        deviceId: 'a' * 32,
        name: '데스크톱 PC',
        publicKey: publicKey,
        token: token,
        port: 47823,
        hosts: ['192.168.0.12', '10.0.0.5', '172.16.0.2', '192.168.1.9'],
      );

  test('TC-01 PairUri round trip keeps k, t, h and v', () {
    final uri = sample();
    final parsed = PairUri.parse(uri.encode());
    expect(parsed.deviceId, uri.deviceId);
    expect(parsed.name, uri.name);
    expect(parsed.publicKey, publicKey);
    expect(parsed.publicKey, hasLength(32));
    expect(parsed.token, token);
    expect(parsed.token, hasLength(16));
    expect(parsed.port, 47823);
    expect(parsed.hosts, hasLength(4));
    expect(parsed.hosts, uri.hosts);
    expect(uri.encode(), startsWith('fd1://pair?v=2&'));
    expect(uri.encode(), contains('v=2'));
  });

  test('TC-02 invalid URI is QR_INVALID', () {
    final valid = sample().encode();
    final cases = <String>[
      'https://pair?v=1',
      'fd1://other?v=1',
      valid.replaceFirst('v=2', 'v=3'),
      valid.replaceFirst('v=2&', ''),
      valid.replaceFirst(
        'k=${b64urlEncode(publicKey)}',
        'k=${b64urlEncode(publicKey.sublist(0, 31))}',
      ),
      valid.replaceFirst('t=${b64urlEncode(token)}', 't='),
      valid.replaceFirst(RegExp(r'h=[^&]*'), 'h='),
    ];
    for (final raw in cases) {
      expect(
        () => PairUri.parse(raw),
        throwsA(isA<FdError>().having((e) => e.code, 'code', FdErrorCode.QR_INVALID)),
        reason: raw,
      );
    }
  });

  test('TC-10 both sides derive the same keys; a different sW changes them', () async {
    final android = Identity.generate();
    final windows = Identity.generate();
    final other = Identity.generate();
    final androidEphemeral = await X25519().newKeyPair();
    final windowsEphemeral = await X25519().newKeyPair();
    final androidEphPub =
        Uint8List.fromList((await androidEphemeral.extractPublicKey()).bytes);
    final windowsEphPub =
        Uint8List.fromList((await windowsEphemeral.extractPublicKey()).bytes);

    final client = await deriveSessionKeys(
      isClient: true,
      localEphemeral: androidEphemeral,
      localStatic: await android.keyPair(),
      localStaticPub: await android.publicKey(),
      remoteEphemeralPub: windowsEphPub,
      remoteStaticPub: await windows.publicKey(),
    );
    final server = await deriveSessionKeys(
      isClient: false,
      localEphemeral: windowsEphemeral,
      localStatic: await windows.keyPair(),
      localStaticPub: await windows.publicKey(),
      remoteEphemeralPub: androidEphPub,
      remoteStaticPub: await android.publicKey(),
    );
    expect(client.a2w, server.a2w);
    expect(client.w2a, server.w2a);

    final mismatched = await deriveSessionKeys(
      isClient: true,
      localEphemeral: androidEphemeral,
      localStatic: await android.keyPair(),
      localStaticPub: await android.publicKey(),
      remoteEphemeralPub: windowsEphPub,
      remoteStaticPub: await other.publicKey(),
    );
    expect(mismatched.a2w, isNot(client.a2w));
  });

  test('TC-11 replay, skipped counter and a bad tag are rejected', () async {
    final key = randomBytes(32);
    final sender = FrameCipher(key: key, direction: directionAndroidToWindows);
    final receiver = FrameCipher(key: key, direction: directionAndroidToWindows);
    final first = await sender.seal(Uint8List.fromList([1]));
    final second = await sender.seal(Uint8List.fromList([2]));
    final third = await sender.seal(Uint8List.fromList([3]));

    expect(await receiver.open(second), isNull, reason: 'skipped counter');
    expect(await receiver.open(first), Uint8List.fromList([1]));
    expect(await receiver.open(first), isNull, reason: 'replay');
    expect(await receiver.open(second), Uint8List.fromList([2]));

    final tampered = Uint8List.fromList(third);
    tampered[tampered.length - 1] ^= 0x01;
    expect(await receiver.open(tampered), isNull, reason: 'tag');
  });

  test('TC-18 close code table and hello v=2', () async {
    Future<FdError?> closeWith(int code, {FdErrorCode? prior}) async {
      final pair = await connectSessionPair();
      addTearDown(pair.close);
      if (prior != null) {
        await pair.server.send(ErrorMsg(code: prior));
      }
      await pair.server.close(code: code);
      return pair.client.closed.timeout(const Duration(seconds: 5));
    }

    expect(
      (await closeWith(4001, prior: FdErrorCode.AUTH_TOKEN_INVALID))?.code,
      FdErrorCode.AUTH_TOKEN_INVALID,
    );
    expect(
      (await closeWith(4001, prior: FdErrorCode.AUTH_UNKNOWN_DEVICE))?.code,
      FdErrorCode.AUTH_UNKNOWN_DEVICE,
    );
    expect((await closeWith(4001))?.code, FdErrorCode.AUTH_KEY_MISMATCH);
    expect(
      (await closeWith(4002, prior: FdErrorCode.PROTO_VERSION))?.code,
      FdErrorCode.PROTO_VERSION,
    );
    expect((await closeWith(4002))?.code, FdErrorCode.PROTO_BAD_FRAME);
    expect((await closeWith(4003))?.code, FdErrorCode.SESSION_BUSY);
    expect((await closeWith(4004))?.code, FdErrorCode.AUTH_REVOKED);
    expect(await closeWith(4005), isNull);
    expect(await closeWith(4000), isNull);
    expect((await closeWith(1011))?.code, FdErrorCode.CONN_LOST);
    expect((await closeWith(1001))?.code, FdErrorCode.CONN_LOST);

    final identity = Identity.generate();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      try {
        await SecureSession.accept(
          transport: WsTransport(socket),
          identity: identity,
        );
      } catch (_) {}
    });
    final socket = await WebSocket.connect('ws://127.0.0.1:${http.port}/fd');
    addTearDown(() => socket.close());
    final text = <String>[];
    socket.listen((event) {
      if (event is String) text.add(event);
    });
    for (final version in [1, 3]) {
      text.clear();
      final probe = await WebSocket.connect('ws://127.0.0.1:${http.port}/fd');
      addTearDown(() => probe.close());
      final seen = <String>[];
      probe.listen((event) {
        if (event is String) seen.add(event);
      });
      probe.add(jsonEncode({
        'type': 'hello',
        'v': version,
        'e': b64urlEncode(randomBytes(32)),
        's': b64urlEncode(randomBytes(32)),
      }));
      await probe.done.timeout(const Duration(seconds: 5));
      expect(probe.closeCode, 4002, reason: 'hello.v=$version');
      expect(seen.join(), contains('PROTO_VERSION'), reason: 'hello.v=$version');
    }
  });

  test('TC-22 root name rules', () {
    expect(shareRootName(r'D:\'), 'Drive_D');
    expect(shareRootName('D:/'), 'Drive_D');
    expect(shareRootName(r'D:\bad:name*'), 'bad_name_');
    expect(shareRootName(''), 'PC_Folder');
    expect(shareRootName('/'), 'PC_Folder');
  });

  test('TC-45 validateRelPath rejects the spec set', () {
    expect(validateRelPath('ok/file.txt'), isTrue);
    expect(validateRelPath('..'), isFalse);
    expect(validateRelPath('a/../b'), isFalse);
    expect(validateRelPath('/abs'), isFalse);
    expect(validateRelPath(r'a\b'), isFalse);
    expect(validateRelPath('a:b'), isFalse);
    expect(validateRelPath('a\u0001b'), isFalse);
    expect(validateRelPath('a' * 256), isFalse);
    expect(validateRelPath('a' * 255), isTrue);
  });

  test('TC-50 progress fraction', () {
    const withBytes = TransferProgress(
      totalFiles: 4,
      totalBytes: 1000,
      doneFiles: 1,
      skippedFiles: 1,
      failedFiles: 0,
      processedBytes: 250,
      currentReceived: 50,
      bps: 0,
    );
    expect(withBytes.fraction, 0.25);

    const emptyBytes = TransferProgress(
      totalFiles: 4,
      totalBytes: 0,
      doneFiles: 1,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 0,
      currentReceived: 0,
      bps: 0,
    );
    expect(emptyBytes.fraction, 0.25);

    const nothing = TransferProgress(
      totalFiles: 0,
      totalBytes: 0,
      doneFiles: 0,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 0,
      currentReceived: 0,
      bps: 0,
    );
    expect(nothing.fraction, 1);
  });

  test('TC-73 all-zero DH rejects the connection', () async {
    final identity = Identity.generate();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      try {
        await SecureSession.accept(
          transport: WsTransport(socket),
          identity: identity,
        );
      } catch (_) {}
    });
    final socket = await WebSocket.connect('ws://127.0.0.1:${http.port}/fd');
    addTearDown(() => socket.close());
    await expectLater(
      SecureSession.connect(
        transport: WsTransport(socket),
        identity: Identity.generate(),
        serverStaticPub: Uint8List(32),
      ),
      throwsA(
        isA<FdError>().having((e) => e.code, 'code', FdErrorCode.PROTO_BAD_FRAME),
      ),
    );
  });
}
