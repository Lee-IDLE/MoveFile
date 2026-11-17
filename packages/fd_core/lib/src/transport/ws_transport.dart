import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'transport.dart';

class WsTransport implements Transport {
  WsTransport(this.socket) {
    _subscription = socket.listen(
      (event) {
        if (event is String) {
          _controller.add(event);
        } else if (event is List<int>) {
          _controller.add(Uint8List.fromList(event));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _controller.addError(error, stackTrace);
        _complete();
      },
      onDone: _complete,
      cancelOnError: false,
    );
  }

  final WebSocket socket;
  final StreamController<Object> _controller = StreamController<Object>();
  final Completer<void> _done = Completer<void>();
  late final StreamSubscription<dynamic> _subscription;

  void _complete() {
    if (!_done.isCompleted) _done.complete();
    if (!_controller.isClosed) _controller.close();
  }

  @override
  Stream<Object> get incoming => _controller.stream;

  @override
  void sendText(String text) => socket.add(text);

  @override
  void sendBinary(Uint8List bytes) => socket.add(bytes);

  @override
  Future<void> close([int code = 1000, String? reason]) async {
    await socket.close(code, reason);
    await _subscription.cancel();
    _complete();
  }

  @override
  Future<void> get done => _done.future;

  @override
  int? get closeCode => socket.closeCode;
}
