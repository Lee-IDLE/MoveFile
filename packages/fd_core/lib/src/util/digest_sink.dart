import 'package:crypto/crypto.dart' as crypto;

/// Minimal sink for `Hash.startChunkedConversion`.
class DigestSink implements Sink<crypto.Digest> {
  crypto.Digest? value;

  @override
  void add(crypto.Digest data) => value = data;

  @override
  void close() {}
}

String digestHex(DigestSink sink) => sink.value!.toString();
