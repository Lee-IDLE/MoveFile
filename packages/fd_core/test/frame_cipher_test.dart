import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

void main() {
  final key = randomBytes(32);

  test('seal/open round trip between directions', () async {
    final sender = FrameCipher(key: key, direction: directionAndroidToWindows);
    final receiver = FrameCipher(key: key, direction: directionAndroidToWindows);
    final plain = Uint8List.fromList(List<int>.generate(1000, (i) => i % 256));

    final frame = await sender.seal(plain);
    final opened = await receiver.open(frame);
    expect(opened, plain);
  });

  test('counter must match exactly', () async {
    final sender = FrameCipher(key: key, direction: directionWindowsToAndroid);
    final receiver = FrameCipher(key: key, direction: directionWindowsToAndroid);

    final first = await sender.seal(Uint8List.fromList([1, 2, 3]));
    final second = await sender.seal(Uint8List.fromList([4, 5, 6]));

    expect(await receiver.open(first), isNotNull);
    expect(await receiver.open(first), isNull, reason: 'replay rejected');
    expect(await receiver.open(second), isNotNull);
  });

  test('tampered frame is rejected', () async {
    final sender = FrameCipher(key: key, direction: directionAndroidToWindows);
    final receiver = FrameCipher(key: key, direction: directionAndroidToWindows);
    final frame = await sender.seal(Uint8List.fromList([9, 9, 9, 9]));
    final tampered = Uint8List.fromList(frame);
    tampered[10] ^= 0xff;
    expect(await receiver.open(tampered), isNull);
  });

  test('wrong direction nonce is rejected', () async {
    final sender = FrameCipher(key: key, direction: directionAndroidToWindows);
    final receiver = FrameCipher(key: key, direction: directionWindowsToAndroid);
    final frame = await sender.seal(Uint8List.fromList([7]));
    expect(await receiver.open(frame), isNull);
  });
}
