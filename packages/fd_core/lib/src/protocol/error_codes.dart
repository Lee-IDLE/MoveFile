// ignore_for_file: constant_identifier_names

/// Enum name is the wire string (§8).
enum FdErrorCode {
  NET_NO_WIFI,
  NET_DIFFERENT_NETWORK,
  NET_NO_INTERNET,
  NET_PC_OFFLINE,
  NET_UNREACHABLE,
  NET_NO_LAN,
  SERVER_BIND_FAILED,
  CONN_LOST,
  RELAY_UNAVAILABLE,
  RELAY_QUOTA,
  PAIR_REJECTED,
  PAIR_TIMEOUT,
  PROTO_VERSION,
  PROTO_BAD_FRAME,
  AUTH_TOKEN_INVALID,
  AUTH_UNKNOWN_DEVICE,
  AUTH_KEY_MISMATCH,
  AUTH_REVOKED,
  SESSION_BUSY,
  SHARE_NONE,
  SHARE_CHANGED,
  FILE_READ_FAILED,
  FILE_CHANGED,
  FILE_HASH_MISMATCH,
  FILE_WRITE_FAILED,
  DEST_NO_PERMISSION,
  DEST_NO_SPACE,
  DEST_INVALID_PATH,
  CAMERA_DENIED,
  QR_INVALID,
  CANCELLED,
  INTERNAL,
  RECV_BUSY,
  RECV_DIR_UNAVAILABLE,
  RECV_NO_RESPONSE,
  OFFER_EXPIRED,
}

class FdError implements Exception {
  const FdError(this.code, [this.message]);

  final FdErrorCode code;
  final String? message;

  @override
  String toString() =>
      'FdError(${code.name}${message == null ? '' : ': $message'})';
}

FdErrorCode? fdErrorCodeFromName(String? name) {
  for (final code in FdErrorCode.values) {
    if (code.name == name) return code;
  }
  return null;
}
