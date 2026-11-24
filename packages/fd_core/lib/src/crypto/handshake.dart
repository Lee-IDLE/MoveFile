import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import '../protocol/error_codes.dart';

class SessionKeys {
  const SessionKeys({required this.a2w, required this.w2a, required this.th});

  final Uint8List a2w;
  final Uint8List w2a;

  /// Handshake transcript hash, shared by both sides (§18.5.4 confirm code).
  final Uint8List th;
}

/// §6.3 key derivation. [isClient] is true on Android.
Future<SessionKeys> deriveSessionKeys({
  required bool isClient,
  required SimpleKeyPair localEphemeral,
  required SimpleKeyPair localStatic,
  required Uint8List localStaticPub,
  required Uint8List remoteEphemeralPub,
  required Uint8List remoteStaticPub,
}) async {
  final x25519 = X25519();
  final localEphemeralPub = Uint8List.fromList(
    (await localEphemeral.extractPublicKey()).bytes,
  );

  Future<Uint8List> dh(SimpleKeyPair pair, Uint8List remote) async {
    final secret = await x25519.sharedSecretKey(
      keyPair: pair,
      remotePublicKey: SimplePublicKey(remote, type: KeyPairType.x25519),
    );
    return Uint8List.fromList(await secret.extractBytes());
  }

  final dh1 = await dh(localEphemeral, remoteEphemeralPub);
  final dh2 = isClient
      ? await dh(localEphemeral, remoteStaticPub)
      : await dh(localStatic, remoteEphemeralPub);
  final dh3 = isClient
      ? await dh(localStatic, remoteEphemeralPub)
      : await dh(localEphemeral, remoteStaticPub);
  if (_allZero(dh1) || _allZero(dh2) || _allZero(dh3)) {
    throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
  }

  final eA = isClient ? localEphemeralPub : remoteEphemeralPub;
  final sA = isClient ? localStaticPub : remoteStaticPub;
  final eW = isClient ? remoteEphemeralPub : localEphemeralPub;
  final sW = isClient ? remoteStaticPub : localStaticPub;

  final transcript = BytesBuilder()
    ..add(utf8.encode('FD1-HS'))
    ..add(eA)
    ..add(sA)
    ..add(eW)
    ..add(sW);
  final th = crypto.sha256.convert(transcript.toBytes()).bytes;

  final ikm = BytesBuilder()
    ..add(dh1)
    ..add(dh2)
    ..add(dh3);

  final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 64);
  final derived = await hkdf.deriveKey(
    secretKey: SecretKey(ikm.toBytes()),
    nonce: th,
    info: utf8.encode('fd1 session keys'),
  );
  final okm = await derived.extractBytes();
  return SessionKeys(
    a2w: Uint8List.fromList(okm.sublist(0, 32)),
    w2a: Uint8List.fromList(okm.sublist(32, 64)),
    th: Uint8List.fromList(th),
  );
}

bool _allZero(List<int> bytes) => bytes.every((b) => b == 0);
