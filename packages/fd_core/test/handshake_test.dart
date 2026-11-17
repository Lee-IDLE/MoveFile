import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

void main() {
  test('both sides derive the same directional keys', () async {
    final android = Identity.generate();
    final windows = Identity.generate();
    final androidEphemeral = await X25519().newKeyPair();
    final windowsEphemeral = await X25519().newKeyPair();
    final androidEphemeralPub =
        Uint8List.fromList((await androidEphemeral.extractPublicKey()).bytes);
    final windowsEphemeralPub =
        Uint8List.fromList((await windowsEphemeral.extractPublicKey()).bytes);
    final androidStaticPub = await android.publicKey();
    final windowsStaticPub = await windows.publicKey();

    final clientKeys = await deriveSessionKeys(
      isClient: true,
      localEphemeral: androidEphemeral,
      localStatic: await android.keyPair(),
      localStaticPub: androidStaticPub,
      remoteEphemeralPub: windowsEphemeralPub,
      remoteStaticPub: windowsStaticPub,
    );
    final serverKeys = await deriveSessionKeys(
      isClient: false,
      localEphemeral: windowsEphemeral,
      localStatic: await windows.keyPair(),
      localStaticPub: windowsStaticPub,
      remoteEphemeralPub: androidEphemeralPub,
      remoteStaticPub: androidStaticPub,
    );

    expect(clientKeys.a2w, serverKeys.a2w);
    expect(clientKeys.w2a, serverKeys.w2a);
    expect(clientKeys.a2w, isNot(clientKeys.w2a));
  });

  test('different static key means different session keys', () async {
    final android = Identity.generate();
    final windows = Identity.generate();
    final impostor = Identity.generate();
    final androidEphemeral = await X25519().newKeyPair();
    final windowsEphemeral = await X25519().newKeyPair();
    final windowsEphemeralPub =
        Uint8List.fromList((await windowsEphemeral.extractPublicKey()).bytes);

    final honest = await deriveSessionKeys(
      isClient: true,
      localEphemeral: androidEphemeral,
      localStatic: await android.keyPair(),
      localStaticPub: await android.publicKey(),
      remoteEphemeralPub: windowsEphemeralPub,
      remoteStaticPub: await windows.publicKey(),
    );
    final fake = await deriveSessionKeys(
      isClient: true,
      localEphemeral: androidEphemeral,
      localStatic: await android.keyPair(),
      localStaticPub: await android.publicKey(),
      remoteEphemeralPub: windowsEphemeralPub,
      remoteStaticPub: await impostor.publicKey(),
    );

    expect(honest.a2w, isNot(fake.a2w));
  });

  test('all-zero DH result is rejected (low-order point)', () async {
    final android = Identity.generate();
    final ephemeral = await X25519().newKeyPair();
    final windowsEphemeral = await X25519().newKeyPair();
    final windowsEphemeralPub =
        Uint8List.fromList((await windowsEphemeral.extractPublicKey()).bytes);

    await expectLater(
      deriveSessionKeys(
        isClient: true,
        localEphemeral: ephemeral,
        localStatic: await android.keyPair(),
        localStaticPub: await android.publicKey(),
        remoteEphemeralPub: windowsEphemeralPub,
        remoteStaticPub: Uint8List(32),
      ),
      throwsA(
        isA<FdError>()
            .having((e) => e.code, 'code', FdErrorCode.PROTO_BAD_FRAME),
      ),
    );
  });
}
