import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

import '../util/bytes.dart';

class Identity {
  Identity(this.privateSeed) : assert(privateSeed.length == 32);

  final Uint8List privateSeed;

  static Identity generate() => Identity(randomBytes(32));

  Future<SimpleKeyPair> keyPair() => X25519().newKeyPairFromSeed(privateSeed);

  Future<Uint8List> publicKey() async {
    final pair = await keyPair();
    return Uint8List.fromList((await pair.extractPublicKey()).bytes);
  }

  Future<String> deviceId() async => deviceIdOf(await publicKey());

  static String deviceIdOf(List<int> publicKey) =>
      hexEncode(sha256.convert(publicKey).bytes.sublist(0, 16));
}
