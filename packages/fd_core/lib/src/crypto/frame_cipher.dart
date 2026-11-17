import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

const int directionAndroidToWindows = 1;
const int directionWindowsToAndroid = 2;

/// §6.4 AES-256-GCM frame cipher with strict per-direction counter.
class FrameCipher {
  FrameCipher({required List<int> key, required int direction})
      : _key = List<int>.unmodifiable(key),
        _direction = direction;

  final AesGcm _aead = AesGcm.with256bits();
  final List<int> _key;
  final int _direction;
  int _counter = 0;

  Uint8List _nonce(int counter) {
    final data = ByteData(12)
      ..setUint32(0, _direction)
      ..setUint64(4, counter);
    return data.buffer.asUint8List();
  }

  Future<Uint8List> seal(Uint8List plaintext) async {
    final counter = _counter++;
    final box = await _aead.encrypt(
      plaintext,
      secretKey: SecretKey(_key),
      nonce: _nonce(counter),
    );
    final mac = box.mac.bytes;
    final out = Uint8List(8 + box.cipherText.length + mac.length);
    ByteData.view(out.buffer).setUint64(0, counter);
    out.setRange(8, 8 + box.cipherText.length, box.cipherText);
    out.setRange(8 + box.cipherText.length, out.length, mac);
    return out;
  }

  Future<Uint8List?> open(Uint8List frame) async {
    if (frame.length < 8 + 16) return null;
    final counter = ByteData.sublistView(frame, 0, 8).getUint64(0);
    if (counter != _counter) return null;
    _counter++;
    try {
      final box = SecretBox(
        Uint8List.sublistView(frame, 8, frame.length - 16),
        nonce: _nonce(counter),
        mac: Mac(Uint8List.sublistView(frame, frame.length - 16)),
      );
      final plain = await _aead.decrypt(box, secretKey: SecretKey(_key));
      return Uint8List.fromList(plain);
    } catch (_) {
      return null;
    }
  }
}
