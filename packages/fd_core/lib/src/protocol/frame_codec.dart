import 'dart:convert';
import 'dart:typed_data';

import '../protocol/error_codes.dart';
import '../protocol/messages.dart';

const int chunkSize = 256 * 1024;

Uint8List encodeMessageFrame(Message message) {
  if (message is DataChunk) {
    final header = ByteData(12)
      ..setUint32(0, message.fileId)
      ..setUint64(4, message.offset);
    final builder = BytesBuilder(copy: false)
      ..addByte(0x02)
      ..add(header.buffer.asUint8List())
      ..add(message.data);
    return builder.toBytes();
  }
  final json = utf8.encode(jsonEncode(message.toJson()));
  final out = Uint8List(json.length + 1);
  out[0] = 0x01;
  out.setRange(1, out.length, json);
  return out;
}

Message decodeMessageFrame(Uint8List bytes) {
  if (bytes.isEmpty) throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
  switch (bytes[0]) {
    case 0x01:
      try {
        final decoded = jsonDecode(utf8.decode(bytes.sublist(1)));
        if (decoded is! Map<String, dynamic>) {
          throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
        }
        return decodeControlJson(decoded);
      } on FormatException {
        throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
      }
    case 0x02:
      if (bytes.length < 14) throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
      final header = ByteData.sublistView(bytes, 1, 13);
      final fileId = header.getUint32(0);
      final offset = header.getUint64(4);
      final data = Uint8List.sublistView(bytes, 13);
      if (data.isEmpty || data.length > chunkSize) {
        throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
      }
      return DataChunk(fileId: fileId, offset: offset, data: data);
    default:
      throw const FdError(FdErrorCode.PROTO_BAD_FRAME);
  }
}
