import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:fd_core/fd_core.dart';
import 'package:network_info_plus/network_info_plus.dart';

class ConnectionResult {
  const ConnectionResult({required this.session, required this.host});

  final SecureSession session;
  final String host;
}

/// `ClientController`가 테스트에서 연결 함수를 바꿔 끼울 수 있는 시그니처.
typedef HostConnector = Future<ConnectionResult> Function({
  required Identity identity,
  required List<String> hosts,
  required int port,
  required Uint8List serverPublicKey,
});

/// §7.6 parallel connect and failure classification.
Future<ConnectionResult> connectToHost({
  required Identity identity,
  required List<String> hosts,
  required int port,
  required Uint8List serverPublicKey,
  Future<WebSocket> Function(String url)? openSocket,
  Duration hostTimeout = const Duration(seconds: 5),
}) async {
  final phoneIp = await _wifiIp();
  final (socket, host) = await _connectFirst(
    hosts,
    port,
    phoneIp,
    openSocket ?? WebSocket.connect,
    hostTimeout,
  );
  try {
    final session = await SecureSession.connect(
      transport: WsTransport(socket),
      identity: identity,
      serverStaticPub: serverPublicKey,
    );
    return ConnectionResult(session: session, host: host);
  } catch (_) {
    try {
      await socket.close();
    } catch (_) {}
    rethrow;
  }
}

Future<String> androidDeviceName() async {
  try {
    final info = await DeviceInfoPlugin().androidInfo;
    return '${info.manufacturer} ${info.model}'.trim();
  } catch (_) {
    return 'Android';
  }
}

Future<String?> _wifiIp() async {
  try {
    return await NetworkInfo().getWifiIP();
  } catch (_) {
    return null;
  }
}

Future<(WebSocket, String)> _connectFirst(
  List<String> hosts,
  int port,
  String? phoneIp,
  Future<WebSocket> Function(String url) openSocket,
  Duration hostTimeout,
) async {
  final completer = Completer<(WebSocket, String)>();
  var failures = 0;

  void attempt(String host) {
    unawaited(() async {
      try {
        final socket =
            await openSocket('ws://$host:$port/fd').timeout(hostTimeout);
        if (completer.isCompleted) {
          unawaited(socket.close());
        } else {
          completer.complete((socket, host));
        }
      } catch (error) {
        // §16.3: 호스트별 실패 원인을 DEBUG 로그로 남긴다.
        FdLog.debug('net', 'connect_host_fail', {
          'host': host,
          'cls': _failureClass(error),
        });
        failures++;
        if (failures == hosts.length && !completer.isCompleted) {
          completer.completeError(FdError(_failureCode(phoneIp, hosts)));
        }
      }
    }());
  }

  if (hosts.isEmpty) {
    throw FdError(_failureCode(phoneIp, hosts));
  }
  hosts.forEach(attempt);
  return completer.future;
}

FdErrorCode _failureCode(String? phoneIp, List<String> hosts) {
  if (phoneIp == null) return FdErrorCode.NET_NO_WIFI;
  final subnet = _subnet(phoneIp);
  final sameSubnet = hosts.any((host) => _subnet(host) == subnet);
  if (!sameSubnet) return FdErrorCode.NET_DIFFERENT_NETWORK;
  return FdErrorCode.NET_UNREACHABLE;
}

String _failureClass(Object error) {
  if (error is TimeoutException) return 'timeout';
  if (error is SocketException) {
    final message =
        '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();
    return message.contains('refused') ? 'refused' : 'unreachable';
  }
  return 'other';
}

String _subnet(String ip) => ip.split('.').take(3).join('.');
