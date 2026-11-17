import 'package:fd_core/fd_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const String _identityKey = 'fd.identity.x25519.private';

Future<Identity> loadOrCreateIdentity() async {
  const storage = FlutterSecureStorage();
  final existing = await storage.read(key: _identityKey);
  if (existing != null) {
    final seed = b64urlDecodeSafe(existing);
    if (seed != null && seed.length == 32) return Identity(seed);
  }
  final identity = Identity.generate();
  await storage.write(key: _identityKey, value: b64urlEncode(identity.privateSeed));
  return identity;
}
