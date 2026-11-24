import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

final _roomRe = RegExp(r'^[A-Za-z0-9_-]{43}$');

Future<HttpServer> _serve(
  void Function(HttpRequest request) handler,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen(handler);
  return server;
}

Future<HttpServer> _errorServer(int status, [String? header]) => _serve(
      (request) async {
        request.response.statusCode = status;
        if (header != null) request.response.headers.set('x-fd-error', header);
        await request.response.close();
      },
    );

Future<FdError> _expectError(Future<Object?> future) async {
  try {
    await future;
    fail('expected an FdError');
  } on FdError catch (error) {
    return error;
  }
}

void main() {
  test('§18.2 room ids are symmetric, 43 chars and key dependent', () async {
    final a = Identity.generate();
    final b = Identity.generate();
    final c = Identity.generate();
    final aPub = await a.publicKey();
    final bPub = await b.publicKey();
    final cPub = await c.publicKey();

    final ab = await trustedRoomId(await a.keyPair(), SimplePublicKey(bPub, type: KeyPairType.x25519));
    final ba = await trustedRoomId(await b.keyPair(), SimplePublicKey(aPub, type: KeyPairType.x25519));
    final ac = await trustedRoomIdOf(a, cPub);
    expect(ab, ba);
    expect(ab, isNot(ac));
    expect(_roomRe.hasMatch(ab), isTrue, reason: ab);
  });

  test('§18.2 pair room ids derive from the token', () async {
    final token = randomBytes(16);
    final one = await pairRoomId(token);
    final two = await pairRoomId(token);
    final other = await pairRoomId(randomBytes(16));
    expect(one, two);
    expect(one, isNot(other));
    expect(_roomRe.hasMatch(one), isTrue);
  });

  test('§18.5.4 confirm code is 4 digits and deterministic', () async {
    final a = Identity.generate();
    final b = Identity.generate();
    final aPub = await a.publicKey();
    final bPub = await b.publicKey();
    final client = await deriveSessionKeys(
      isClient: true,
      localEphemeral: await _x25519().newKeyPair(),
      localStatic: await a.keyPair(),
      localStaticPub: aPub,
      remoteEphemeralPub: bPub,
      remoteStaticPub: bPub,
    );
    final code = confirmCode(client.th);
    expect(RegExp(r'^\d{4}$').hasMatch(code), isTrue, reason: code);
    expect(confirmCode(client.th), code);
  });

  test('§18.7 pair_pending and v2/v1 QR', () {
    final token = randomBytes(16);
    final uri = PairUri(
      deviceId: 'd' * 32,
      name: 'PC',
      publicKey: randomBytes(32),
      token: token,
      port: 47823,
      hosts: const ['192.168.0.2'],
    );
    final encoded = uri.encode();
    expect(encoded, startsWith('fd1://pair?v=2'));
    expect(PairUri.parse(encoded).token, token);
    expect(
      PairUri.parse(encoded.replaceFirst('v=2', 'v=1')).token,
      token,
    );
    expect(
      () => PairUri.parse(encoded.replaceFirst('v=2', 'v=3')),
      throwsA(isA<FdError>().having((e) => e.code, 'code', FdErrorCode.QR_INVALID)),
    );

    final decoded = decodeControlJson(
      PairPending(timeoutSec: 30).toJson().cast<String, dynamic>(),
    );
    expect(decoded, isA<PairPending>());
    expect((decoded as PairPending).timeoutSec, 30);
  });

  test('§18.4.4 status responses map to the spec codes', () async {
    final quota = await _errorServer(503, 'quota');
    addTearDown(() => quota.close(force: true));
    final quotaError = await _expectError(
      connectRelay(
        baseUrl: Uri.parse('ws://127.0.0.1:${quota.port}'),
        roomId: 'a' * 43,
        role: RelayRole.guest,
      ),
    );
    expect(quotaError.code, FdErrorCode.RELAY_QUOTA);

    final bare503 = await _errorServer(503);
    addTearDown(() => bare503.close(force: true));
    final bareError = await _expectError(
      connectRelay(
        baseUrl: Uri.parse('ws://127.0.0.1:${bare503.port}'),
        roomId: 'a' * 43,
        role: RelayRole.guest,
      ),
    );
    expect(bareError.code, FdErrorCode.RELAY_QUOTA);

    final limited = await _errorServer(429, 'rate_limited');
    addTearDown(() => limited.close(force: true));
    final limitedError = await _expectError(
      connectRelay(
        baseUrl: Uri.parse('ws://127.0.0.1:${limited.port}'),
        roomId: 'a' * 43,
        role: RelayRole.guest,
      ),
    );
    expect(limitedError.code, FdErrorCode.RELAY_UNAVAILABLE);

    final unavailable = await _errorServer(503, 'unavailable');
    addTearDown(() => unavailable.close(force: true));
    final unavailableError = await _expectError(
      connectRelay(
        baseUrl: Uri.parse('ws://127.0.0.1:${unavailable.port}'),
        roomId: 'a' * 43,
        role: RelayRole.guest,
      ),
    );
    expect(unavailableError.code, FdErrorCode.RELAY_UNAVAILABLE);
  });

  test('§18.4.1 connectRelay filters control texts and forwards frames', () async {
    final server = await _serve((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'relay': 'ready', 'peer': false}));
      Timer(const Duration(milliseconds: 50), () {
        socket.add(jsonEncode({'relay': 'peer_joined'}));
      });
      socket.listen((event) {
        if (event is String) socket.add('echo:$event');
      });
    });
    addTearDown(() => server.close(force: true));

    final transport = await connectRelay(
      baseUrl: Uri.parse('ws://127.0.0.1:${server.port}'),
      roomId: 'b' * 43,
      role: RelayRole.host,
    );
    addTearDown(transport.close);
    expect(transport.peerPresent, isFalse);
    await expectLater(
      transport.events,
      emitsInOrder([isA<RelayPeerJoined>()]),
    );

    transport.sendText('hi');
    final events = <Object>[];
    final sub = transport.incoming.listen(events.add);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await sub.cancel();
    expect(events, ['echo:hi']);
  });

  test('§18.16-4 FdLog strips relay room ids and masks the room key', () async {
    final dir = await Directory.systemTemp.createTemp('fd-relay-log');
    addTearDown(() => dir.delete(recursive: true));
    await FdLog.init(dir, minLevel: FdLevel.debug);
    final room = 'Z' * 43;
    FdLog.warn('relay', 'relay_fail', {
      'msg': 'SocketException: /v1/room/$room failed',
      'room': room,
    });
    final text = File('${dir.path}/fd.log').readAsStringSync();
    expect(text.contains(room), isFalse, reason: text);
    expect(text, contains('/v1/room/***'));
    expect(text, contains('"room":"***"'));
  });
}

X25519 _x25519() => X25519();
