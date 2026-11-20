import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

import 'support/session_pair.dart';

/// §5.2: an `error` that arrived before the close decides the code, even when
/// the close is processed while earlier frames are still decoding.
void main() {
  test('error before close wins while frames are still decoding', () async {
    for (var round = 0; round < 3; round++) {
      final pair = await connectSessionPair();
      try {
        final big = Uint8List(chunkSize);
        for (var i = 0; i < 12; i++) {
          await pair.server.send(DataChunk(fileId: 1, offset: i, data: big));
        }
        await pair.server.send(
          const ErrorMsg(code: FdErrorCode.AUTH_TOKEN_INVALID),
        );
        await pair.server.close(code: 4001);
        final error = await pair.client.closed.timeout(
          const Duration(seconds: 20),
        );
        expect(error?.code, FdErrorCode.AUTH_TOKEN_INVALID);
      } finally {
        await pair.close();
      }
    }
  });
}
