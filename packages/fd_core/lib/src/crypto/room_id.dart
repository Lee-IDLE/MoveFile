import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import '../protocol/error_codes.dart';
import '../util/bytes.dart';
import 'identity.dart';

const String _trustedSalt = 'fd2-room';
const String _trustedInfo = 'fd2 trusted room id';
const String _pairSalt = 'fd2-pair-room';
const String _pairInfo = 'fd2 pair room id';

/// §18.2: `b64url(HKDF-SHA256(DH(static, static), "fd2-room", ...))`.
Future<String> trustedRoomId(
  SimpleKeyPair myStatic,
  SimplePublicKey peerStatic,
) async {
  final secret = await X25519().sharedSecretKey(
    keyPair: myStatic,
    remotePublicKey: peerStatic,
  );
  final ikm = Uint8List.fromList(await secret.extractBytes());
  if (ikm.every((b) => b == 0)) {
    throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
  }
  return _derive(ikm, _trustedSalt, _trustedInfo);
}

/// Convenience for callers that only hold the peer's raw public key.
Future<String> trustedRoomIdOf(Identity me, Uint8List peerStaticPub) async =>
    trustedRoomId(
      await me.keyPair(),
      SimplePublicKey(peerStaticPub, type: KeyPairType.x25519),
    );

/// §18.2: pair rooms derive from the one-time QR token.
Future<String> pairRoomId(Uint8List token) =>
    _derive(token, _pairSalt, _pairInfo);

Future<String> _derive(Uint8List ikm, String salt, String info) async {
  final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final derived = await hkdf.deriveKey(
    secretKey: SecretKey(ikm),
    nonce: utf8.encode(salt),
    info: utf8.encode(info),
  );
  return b64urlEncode(await derived.extractBytes());
}

/// §18.5.4: 4-digit code both screens show for a remote pairing approval.
String confirmCode(Uint8List transcriptHash) {
  final digest = crypto.sha256
      .convert([...utf8.encode('fd2-confirm'), ...transcriptHash])
      .bytes;
  final value = (digest[0] << 8 | digest[1]) % 10000;
  return value.toString().padLeft(4, '0');
}
