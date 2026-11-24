import 'dart:typed_data';

import '../protocol/error_codes.dart';
import '../util/bytes.dart';

class PairUri {
  const PairUri({
    required this.deviceId,
    required this.name,
    required this.publicKey,
    required this.token,
    required this.port,
    required this.hosts,
    this.version = 2,
  });

  final String deviceId;
  final String name;
  final Uint8List publicKey;
  final Uint8List token;
  final int port;
  final List<String> hosts;
  final int version;

  String encode() => 'fd1://pair?v=$version'
      '&id=$deviceId'
      '&n=${Uri.encodeComponent(name)}'
      '&k=${b64urlEncode(publicKey)}'
      '&t=${b64urlEncode(token)}'
      '&p=$port'
      '&h=${hosts.join(',')}';

  static PairUri parse(String raw) {
    final Uri uri;
    try {
      uri = Uri.parse(raw);
    } on FormatException {
      throw const FdError(FdErrorCode.QR_INVALID);
    }
    if (uri.scheme != 'fd1' || uri.host != 'pair') {
      throw const FdError(FdErrorCode.QR_INVALID);
    }
    final q = uri.queryParameters;
    // §18.7: v2 reads both; a v1 peer then fails the hello with PROTO_VERSION.
    if (q['v'] != '1' && q['v'] != '2') {
      throw const FdError(FdErrorCode.QR_INVALID);
    }

    final id = q['id'];
    final name = q['n'];
    final port = int.tryParse(q['p'] ?? '');
    final hosts = (q['h'] ?? '').split(',').where((h) => h.isNotEmpty).toList();

    Uint8List publicKey;
    Uint8List token;
    try {
      publicKey = b64urlDecode(q['k'] ?? '');
      token = b64urlDecode(q['t'] ?? '');
    } on FormatException {
      throw const FdError(FdErrorCode.QR_INVALID);
    }
    if (id == null ||
        id.isEmpty ||
        name == null ||
        port == null ||
        port < 1 ||
        port > 65535 ||
        publicKey.length != 32 ||
        token.length != 16 ||
        hosts.isEmpty) {
      throw const FdError(FdErrorCode.QR_INVALID);
    }
    return PairUri(
      deviceId: id,
      name: name,
      publicKey: publicKey,
      token: token,
      port: port,
      hosts: hosts,
      version: q['v'] == '1' ? 1 : 2,
    );
  }

  @override
  String toString() => 'PairUri($deviceId, $name, $hosts:$port)';
}
