import 'package:fd_core/fd_core.dart';

/// §8 Korean user-facing messages; §17.11-3 swaps some for phone → PC.
String errorText(FdErrorCode code, {TransferDirection? direction}) {
  if (direction == TransferDirection.phoneToPc) {
    switch (code) {
      case FdErrorCode.SHARE_NONE:
        return '보낼 항목을 읽을 수 없습니다. 휴대폰에서 다시 선택하세요.';
      case FdErrorCode.SHARE_CHANGED:
        return '보내는 중에 휴대폰의 항목이 바뀌었습니다. 다시 시도하세요.';
      case FdErrorCode.DEST_NO_SPACE:
        return 'PC의 여유 공간이 부족합니다.';
      case FdErrorCode.DEST_INVALID_PATH:
        return 'PC에서 쓸 수 없는 파일 이름입니다.';
      case FdErrorCode.FILE_READ_FAILED:
        return '휴대폰에서 파일을 읽을 수 없습니다.';
      case FdErrorCode.FILE_WRITE_FAILED:
        return 'PC에 파일을 저장할 수 없습니다.';
      default:
        break;
    }
  }
  switch (code) {
    case FdErrorCode.NET_NO_INTERNET:
      return '인터넷에 연결되어 있지 않습니다. WiFi나 모바일 데이터를 켠 뒤 다시 시도하세요.';
    case FdErrorCode.NET_PC_OFFLINE:
      return 'PC에 연결할 수 없습니다. PC에서 앱이 실행 중인지 확인하세요.';
    case FdErrorCode.RELAY_UNAVAILABLE:
      return '중계 서버에 연결할 수 없습니다. 잠시 후 다시 시도하세요.';
    case FdErrorCode.RELAY_QUOTA:
      return '오늘 중계 사용량을 모두 썼습니다. PC와 같은 WiFi에서 연결하거나 오전 9시 이후에 다시 시도하세요.';
    case FdErrorCode.PAIR_REJECTED:
      return 'PC에서 연결을 거부했습니다.';
    case FdErrorCode.PAIR_TIMEOUT:
      return 'PC에서 30초 안에 허용하지 않았습니다. QR을 다시 스캔하세요.';
    case FdErrorCode.NET_NO_WIFI:
      return '휴대폰이 WiFi에 연결되어 있지 않습니다. PC와 같은 WiFi에 연결한 뒤 다시 시도하세요.';
    case FdErrorCode.NET_DIFFERENT_NETWORK:
      return 'PC와 같은 WiFi에 연결되어 있지 않습니다. 휴대폰을 PC와 같은 WiFi에 연결한 뒤 다시 시도하세요.';
    case FdErrorCode.NET_UNREACHABLE:
      return 'PC에 연결할 수 없습니다. PC 앱이 실행 중인지, Windows 방화벽에서 \'개인 네트워크\'가 허용되어 있는지 확인하세요. 공유기의 AP 격리(게스트 WiFi)도 원인일 수 있습니다.';
    case FdErrorCode.NET_NO_LAN:
      return '네트워크에 연결되어 있지 않습니다.';
    case FdErrorCode.SERVER_BIND_FAILED:
      return '연결 대기를 시작할 수 없습니다(포트 47823~47829 사용 중).';
    case FdErrorCode.CONN_LOST:
      return '연결이 끊어졌습니다. 네트워크 연결을 확인한 뒤 다시 연결하세요.';
    case FdErrorCode.PROTO_VERSION:
      return '앱 버전이 맞지 않습니다. 상대 기기의 앱을 최신 버전으로 업데이트하세요.';
    case FdErrorCode.PROTO_BAD_FRAME:
      return '통신 오류가 발생했습니다. 다시 연결하세요.';
    case FdErrorCode.AUTH_TOKEN_INVALID:
      return 'QR 코드가 만료되었습니다. PC 화면의 새 QR을 다시 스캔하세요.';
    case FdErrorCode.AUTH_UNKNOWN_DEVICE:
      return '이 PC와의 연결 정보가 없습니다. QR을 다시 스캔하세요.';
    case FdErrorCode.AUTH_KEY_MISMATCH:
      return 'PC 정보가 바뀌었습니다. QR을 다시 스캔하세요.';
    case FdErrorCode.AUTH_REVOKED:
      return 'PC에서 이 기기의 연결을 해제했습니다.';
    case FdErrorCode.SESSION_BUSY:
      return 'PC가 다른 기기와 연결되어 있습니다.';
    case FdErrorCode.SHARE_NONE:
      return 'PC에서 보낼 폴더를 선택하세요.';
    case FdErrorCode.SHARE_CHANGED:
      return 'PC에서 폴더가 변경되었습니다. 다시 시도하세요.';
    case FdErrorCode.FILE_READ_FAILED:
      return '파일을 읽을 수 없습니다.';
    case FdErrorCode.FILE_CHANGED:
      return '전송 중 파일이 변경되었습니다.';
    case FdErrorCode.FILE_HASH_MISMATCH:
      return '파일 검증에 실패했습니다.';
    case FdErrorCode.FILE_WRITE_FAILED:
      return '파일을 저장할 수 없습니다.';
    case FdErrorCode.DEST_NO_PERMISSION:
      return '저장 위치에 접근할 권한이 없습니다. 저장 위치를 다시 선택하세요.';
    case FdErrorCode.DEST_NO_SPACE:
      return '여유 공간이 부족합니다.';
    case FdErrorCode.DEST_INVALID_PATH:
      return '사용할 수 없는 파일 이름입니다.';
    case FdErrorCode.CAMERA_DENIED:
      return '카메라 권한이 필요합니다.';
    case FdErrorCode.QR_INVALID:
      return 'FolderDownload QR 코드가 아닙니다.';
    case FdErrorCode.CANCELLED:
      return '전송을 취소했습니다.';
    case FdErrorCode.INTERNAL:
      return '알 수 없는 오류가 발생했습니다. 로그를 확인하세요.';
    case FdErrorCode.RECV_BUSY:
      return 'PC가 다른 전송을 처리하고 있습니다. 끝난 뒤 다시 시도하세요.';
    case FdErrorCode.RECV_DIR_UNAVAILABLE:
      return 'PC의 받는 위치를 사용할 수 없습니다. PC에서 받는 위치를 확인하세요.';
    case FdErrorCode.RECV_NO_RESPONSE:
      return 'PC가 응답하지 않습니다. 다시 시도하세요.';
    case FdErrorCode.OFFER_EXPIRED:
      return '휴대폰이 보내기 요청을 취소했습니다. 휴대폰에서 다시 보내세요.';
  }
}
