import 'dart:typed_data';

abstract class Transport {
  Stream<Object> get incoming;
  void sendText(String text);
  void sendBinary(Uint8List bytes);
  Future<void> close([int code, String? reason]);
  Future<void> get done;

  /// WebSocket close code, available after [done] completes.
  int? get closeCode;
}
