# FolderDownload 설계서 (1차)

작성일: 2026-11-16 · 입력 문서: `00-결정사항.md`, `FolderDownload_기획서.md`, `FolderDownload_디자인.md`

이 문서와 `FolderDownload_디자인.md`를 함께 읽으면 1차, 출시 전 확장(§17), 2차 중계(§18)를 구현할 수 있다. **2차 작업자는 §18부터 읽는다.** §18과 앞 절이 다르면 §18을 따른다. 화면 배치, 토큰 값, 위젯 사양, 문구 형식은 **디자인 문서가 기준**이다. 동작(버튼 활성 조건, 내비게이션, 상태 전이)은 이 문서 §4.1과 §7.7이 기준이다. 2차와 3차는 "확장 지점"만 정의한다.

## 0. 필수 통과 목록 (인수 기준)

| # | 항목 | 통과 조건 |
|---|---|---|
| ① | Windows 실행 시 QR 표시 | 앱을 시작하고 3초 안에 W1에 QR, 만료 카운트다운, `IP:포트`가 표시된다. QR을 디코딩하면 §5.1 형식이다 |
| ② | QR 스캔 → 페어링, 양쪽 연결 상태 | A2에서 QR을 인식하고 10초 안에 A4로 이동한다. A4 상단에 "연결됨"과 PC 이름, W1 상단에 "연결됨: <기기명>"이 표시되고 신뢰 기기 카드에 해당 기기가 나타난다 |
| ③ | Windows 폴더 선택 | [폴더 선택] → 폴더 선택 창 → 경로와 통계가 표시되고, A4의 PC 폴더 카드가 같은 이름과 통계로 갱신된다 |
| ④ | Android 저장 폴더 선택 | [저장 위치 선택] → SAF 선택 창 → A4에 label, 저장 경로, 여유 공간이 표시된다 |
| ⑤ | 전체 구조 복사 | 하위 폴더, 빈 폴더, 0바이트 파일, 한글 파일명을 포함한 소스를 받은 뒤 `<저장 위치>/<폴더명>/` 아래의 상대경로 집합이 소스와 같고, 모든 파일의 크기와 SHA-256이 일치한다 |
| ⑥ | 진행률과 끊김 오류 | 전송 중에 A5와 W1에 진행률(%), 파일 수, 바이트, 속도가 1초 안의 간격으로 갱신된다. 전송 중에 Windows 앱을 종료하거나 네트워크를 끊으면 15초 안에 A6에 `CONN_LOST`의 사용자 문구(§8: "연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요.")가 표시되고, 임시 파일(`.fdtmp-*`)이 남지 않는다. 휴대폰 쪽을 끊으면(예: 폰 WiFi 끄기) 15초(+1초 허용) 안에 W1에 같은 문구의 배너가 표시된다. 화면에는 오류 코드 이름이 아니라 문구가 보인다 |
| ⑦ | 다른 네트워크 실패 메시지 | 휴대폰을 다른 네트워크(예: 모바일 데이터만 켬, 또는 다른 WiFi)에 둔 상태에서 연결을 시도하면 약 5초 뒤 A3에 `NET_DIFFERENT_NETWORK` 또는 `NET_NO_WIFI`의 사용자 문구(§8: "PC와 같은 WiFi에 연결되어 있지 않습니다. …" 또는 "휴대폰이 WiFi에 연결되어 있지 않습니다. …")가 표시된다. 화면에는 오류 코드 이름이 아니라 문구가 보인다 |

### 0.1 1차 보강 필수 통과 (2026-11-18, 결정 H1~H7)

①~⑦은 회귀 항목으로 계속 통과해야 한다. 상세 명세는 §16.

| # | 항목 | 통과 조건 |
|---|---|---|
| ⑧ | 오류 보기 화면과 복사 | Android 앱바 메뉴(⋮)와 Windows 상단 [오류 보기]로 E1 화면이 열린다. 보고서에 앱 버전, OS, 최근 로그가 보인다. 오른쪽 위 [복사]를 누르면 "복사했습니다"가 뜨고 클립보드 내용이 화면의 보고서와 같다. 안내 문구에 "이메일"과 "자동으로 전송되지 않습니다"가 있다. Android 메뉴에 "로그 공유"가 더 이상 없다 |
| ⑨ | 보고서 가림 | 연결·전송을 한 번 한 뒤 복사한 보고서에 PC와 폰의 IPv4 전체 주소(예: `192.168.0.10`), PC 이름, 보낸 폴더나 파일의 전체 경로, `content://` URI가 없다. 대신 `192.168.x.x`, `PC-1`, `…/<이름>` 형태로 보인다 |
| ⑩ | 예상하지 못한 오류 기록 | (debug 빌드) A7의 개발자 항목 [Dart 오류 발생]을 누르면 앱이 계속 동작하고 E1 보고서의 최근 오류에 그 오류(`crash`)가 나타난다. [네이티브 크래시 발생]을 누르면 앱이 종료되고, 다시 실행하면 A1에 "지난번에 앱이 비정상 종료되었습니다" 배너가 뜨며 [오류 보기]의 최근 오류에 `native_crash`와 예외 이름이 보인다. Windows도 [Dart 오류 발생]으로 같은 기록이 확인된다 |
| ⑪ | 신뢰 기기 재연결 | 한 번 페어링한 뒤 (a) A4에서 뒤로 → 연결 끊기, (b) Windows 앱 종료 후 다시 실행 각각에 대해, A1에서 그 PC를 탭하면 QR 없이 10초 안에 A4 "연결됨"이 된다. 각각 3회 연속 성공 |
| ⑫ | W1 상태 갱신 | A4가 "연결됨"이 된 뒤 2초 안에 W1 상단이 "연결됨: <기기명>"이 된다(3회 연속). A4에서 연결을 끊으면 2초 안에 "대기 중"으로 돌아간다 |
| ⑬ | 기억된 저장 위치 여유 공간 | 저장 위치를 고른 뒤 앱을 완전히 종료하고 다시 연결하면, A4의 저장 위치 카드에 같은 위치와 여유 공간 숫자(예: `48.1 GB`)가 2초 안에 보인다. `-`로 남지 않는다 |

### 0.2 출시 전 확장 필수 통과 (2026-11-19, 결정 I1~I15, 사용자 확정 2026-11-20)

①~⑬은 회귀 항목으로 계속 통과해야 한다. 상세 명세는 §17. 공통 판정 규칙: "N개"는 제외 규칙(§17.5, §17.11-8)을 적용한 **뒤의 유효 개수**다. "상대경로 집합이 같다"는 송신 측에서 제외된 항목("제외 n개"로 표시된 것)을 뺀 집합끼리 비교한다. 검증용 소스에는 제외 대상 이름을 넣지 않는다. 이 표는 2026-11-20 사용자가 확정했다.

| # | 항목 | 통과 조건 |
|---|---|---|
| ⑭ | Windows 파일 여러 개 선택 | W1 "보낼 항목" 카드의 [파일 선택] → Windows 파일 열기 창에서 3개 이상 선택 → 카드에 "선택한 파일 N개"와 `파일 N개 · <용량>`이 표시되고, 2초 안에 A4 가져오기 탭의 PC 항목 카드가 같은 개수와 용량으로 갱신된다 |
| ⑮ | 선택 파일 가져오기 | ⑭ 상태에서 A4 [가져오기] → 끝나면 A6 "가져오기 완료". 선택한 파일이 `<저장 위치>/` **바로 아래**에 있고(새 폴더가 생기지 않음) 각 파일의 크기와 SHA-256이 원본과 같다. 0바이트 파일과 한글 파일명을 포함한다. 같은 선택으로 한 번 더 가져오면 모두 "건너뜀"이다 |
| ⑯ | Windows 받는 위치 | W1 "받는 위치" 카드에 기본값 `…\Downloads\FolderDownload`가 보이고, [변경]으로 다른 폴더를 고르면 경로가 바뀌며 앱을 다시 시작해도 유지된다. [열기]는 탐색기로 그 폴더를 연다 |
| ⑰ | 휴대폰 폴더 보내기 | A4 [보내기] 탭 → [폴더 선택] → SAF 창에서 폴더 선택 → 카드에 폴더 이름과 `파일 N개 · <용량> · 폴더 N개`가 보인다 → [보내기] → A5 진행 → A6 "보내기 완료". PC `<받는 위치>/<폴더명>/` 아래 상대경로 집합이 휴대폰 폴더와 같고(하위 폴더, 빈 폴더, 0바이트 파일, 한글 파일명 포함) 모든 파일의 크기와 SHA-256이 일치한다. 같은 폴더를 다시 보내면 모두 "건너뜀"이다 |
| ⑱ | 휴대폰 파일 여러 개 보내기 | A4 [보내기] 탭 → [파일 선택] → 3개 이상 선택 → 카드에 "선택한 파일 N개" → [보내기] → A6 "보내기 완료". 파일이 PC `<받는 위치>/` 바로 아래에 있고 크기와 SHA-256이 일치한다 |
| ⑲ | 보내기 진행률과 끊김 | 휴대폰→PC 전송 중 A5와 W1 전송 카드에 진행률(%), 파일 수, 바이트, 속도가 1초 안의 간격으로 갱신되고, W1 전송 카드에 "휴대폰 → PC"가 보인다. 전송 중 Windows 앱을 종료하거나 네트워크를 끊으면 15초 안에 A6에 `CONN_LOST` 문구가 보인다. 휴대폰 WiFi를 끄면 15초(+1초 허용) 안에 W1에 같은 문구가 보이고, PC 받는 위치 아래에 `.fdtmp-*` 파일이 남지 않는다 |
| ⑳ | 보내기 취소 | 휴대폰→PC 전송 중 A5 [취소] → 확인 → 10초 안에 A6 "전송을 취소했습니다", W1 전송 카드에 "휴대폰에서 전송을 취소했습니다". PC에 `.fdtmp-*` 파일이 남지 않고, 이미 받은 파일은 그대로 남는다 |
| ㉑ | PC 쪽 같은 이름 충돌 | PC 받는 위치에 같은 이름이지만 내용이 다른 파일이 있을 때 휴대폰에서 그 이름의 파일을 보내면, 기존 파일은 바뀌지 않고 새 파일이 `이름 (1).확장자`로 저장되며 SHA-256이 휴대폰 원본과 같다(결정 I8) |
| ㉒ | 받기 거절 문구 | PC 받는 위치를 쓸 수 없는 경로(예: 빼낸 USB 드라이브의 폴더)로 바꾼 뒤 휴대폰에서 [보내기]를 누르면, A4에 머문 채로 3초 안에 스낵바 "PC의 받는 위치를 사용할 수 없습니다. PC에서 받는 위치를 확인하세요."가 보이고 연결은 "연결됨"으로 유지된다 |

---

## 1. 기능 목록

| ID | 기능 | 구현 위치 | 필수 통과 |
|---|---|---|---|
| F1 | 페어링 QR 생성, 표시, 5분 자동 갱신 | `app/lib/windows/server_controller.dart`, `fd_core/protocol/pair_uri.dart` | ① |
| F2 | QR 스캔 → 핸드셰이크 → 페어링 | `app/lib/android/screens/scan_screen.dart`, `fd_core/session/secure_session.dart` | ② |
| F3 | 연결 상태 표시 | 양쪽 컨트롤러의 `ConnState` | ② ⑥ |
| F4 | 신뢰 기기 목록, 재연결, 해제 | `app/lib/common/trusted_store.dart` | ② |
| F5 | 공유 폴더 선택, 스캔, `share_info` 전파 | `server_controller.dart`, `fd_core/share/scanner.dart` | ③ |
| F6 | 저장 폴더 선택(SAF) | `app/lib/android/saf_channel.dart`, `SafPlugin.kt` | ④ |
| F7 | 매니페스트와 파일 스트리밍 | `fd_core/transfer/sender.dart`, `receiver.dart` | ⑤ |
| F8 | SHA-256 검증, 1회 재전송 | `receiver.dart` | ⑤ |
| F9 | 충돌 처리 | `receiver.dart` | ⑤ |
| F10 | 진행률 | `fd_core/transfer/progress.dart`, `progress` 메시지 | ⑥ |
| F11 | 끊김 감지(15초)와 임시 파일 정리 | `secure_session.dart`, `receiver.dart` | ⑥ |
| F12 | 연결 실패 원인 판정 | `app/lib/android/connector.dart` | ⑦ |
| F13 | 결과 요약 | `TransferResult` | ⑤ |
| F14 | 로그 | `fd_core/log/log.dart` | — |
| F15 | 화면 꺼짐 방지 | `wakelock_plus` | ⑥ |
| F16 | 오류 보기 화면(E1), 공유용 보고서, 복사, 메일 열기 | `app/lib/common/error_report.dart`, `app/lib/common/screens/error_screen.dart`, `app/lib/common/support_config.dart` | ⑧ ⑨ |
| F17 | 예상하지 못한 오류 기록, Android 네이티브 크래시 파일 | `app/lib/common/crash_capture.dart`, `CrashRecorder.kt` | ⑩ |
| F18 | 신뢰 기기 재연결 보강, 연결 단계별 로그 | `connector.dart`, `client_controller.dart`, `server_controller.dart` | ⑪ |
| F19 | W1 상태 즉시 갱신 | `server_controller.dart`, W1 화면 | ⑫ |
| F20 | 기억된 저장 위치 여유 공간 | `client_controller.dart`, `SafPlugin.kt` | ⑬ |
| F21 | Windows 파일 여러 개 선택과 공유 종류(`kind`) 전파 | `fd_core/transfer/local_files_source.dart`, `server_controller.dart`, W1 | ⑭ |
| F22 | 선택 파일을 저장 위치 바로 아래에 받기 | `receiver.dart`, `DestStore.useBaseAsRoot`, `saf_dest_store.dart` | ⑮ |
| F23 | Windows 받는 위치 설정 | `settings_store.dart`, `server_controller.dart`, W1 | ⑯ |
| F24 | Android 보낼 폴더·파일 선택과 스캔 | `app/lib/android/saf_file_source.dart`, `SafPlugin.kt`, A4 보내기 탭 | ⑰ ⑱ |
| F25 | 휴대폰 → PC 전송(`send_offer`, Windows 수신) | `client_controller.dart`, `server_controller.dart`, `local_dir_dest_store.dart` | ⑰ ⑱ ⑲ |
| F26 | 휴대폰 → PC 취소(`cancel_req`) | `client_controller.dart`, `server_controller.dart` | ⑳ |
| F27 | `transfer_end` 실패 목록 전달과 표시 | `messages.dart`, `receiver.dart`, A6, W1 | ⑮ ⑰ ⑱ |

---

## 2. 기술 스택과 의존성

- Flutter 안정 채널(현재 설치 버전), Dart 3.x. 상태 관리는 `ChangeNotifier` + `ListenableBuilder`이며 별도 상태 관리 패키지는 쓰지 않는다.
- `packages/fd_core` (순수 Dart, Flutter 의존 없음)
  - `cryptography: ^2.7.0` (X25519, HKDF, AES-GCM, 난수)
  - `crypto: ^3.0.3` (SHA-256 증분 계산)
  - `unorm_dart: ^0.3.0` (NFC 정규화)
  - dev: `test`
- `app/` (Flutter)
  - `fd_core` (path 의존)
  - `cryptography_flutter: ^2.3.2` (Android에서 AES-GCM 네이티브 가속. `main()`에서 `FlutterCryptography.enable()` 호출)
  - `qr_flutter: ^4.1.0` (Windows QR 표시)
  - `mobile_scanner: ^6.0.0` 이상 (Android QR 스캔)
  - `file_picker: ^8.0.0` 이상 (Windows 폴더 선택 `getDirectoryPath`)
  - `flutter_secure_storage: ^9.2.0` 이상
  - `path_provider`, `wakelock_plus`, `network_info_plus`, `device_info_plus`, `share_plus`

버전 규칙: 구현 시점에 `flutter pub add <패키지>`(또는 `dart pub add`)로 받은 버전을 caret 제약으로 고정한다. 위 숫자는 예상 메이저 버전이다. pub이 더 높은 메이저를 고르면 그 버전을 쓰고 해당 API에 맞춘다. 메이저 버전 상한은 caret이 정한다.

---

## 3. 디렉토리 구조

```
FolderDownload/
├─ docs/
├─ packages/
│  └─ fd_core/
│     ├─ pubspec.yaml
│     ├─ lib/fd_core.dart                 # 공개 export
│     ├─ lib/src/
│     │  ├─ crypto/identity.dart          # Identity(정적 X25519 키쌍, deviceId)
│     │  ├─ crypto/handshake.dart         # 키 유도(§6.3)
│     │  ├─ crypto/frame_cipher.dart      # AES-256-GCM 프레임 암복호(§6.4)
│     │  ├─ protocol/pair_uri.dart        # QR URI 생성/파싱(§5.1)
│     │  ├─ protocol/messages.dart        # 제어 메시지 sealed class + JSON(§5.4)
│     │  ├─ protocol/frame_codec.dart     # 평문 내부 프레임 인코딩(§5.3)
│     │  ├─ protocol/error_codes.dart     # FdError, FdErrorCode(§8)
│     │  ├─ transport/transport.dart      # abstract Transport(§10)
│     │  ├─ transport/ws_transport.dart   # dart:io WebSocket 구현
│     │  ├─ session/secure_session.dart   # 핸드셰이크 + 암호화 + ping/감시(§6)
│     │  ├─ share/rel_path.dart           # 상대경로 정규화와 검증(§7.3)
│     │  ├─ share/scanner.dart            # 폴더 스캔 → ManifestEntry 목록
│     │  ├─ transfer/file_source.dart     # abstract FileSource + LocalFileSource(dart:io)
│     │  ├─ transfer/dest_store.dart      # abstract DestStore(§9.2)
│     │  ├─ transfer/local_dir_dest_store.dart # dart:io DestStore(테스트용, 3차 Windows 수신용)
│     │  ├─ transfer/sender.dart          # 매니페스트/파일 요청 응답(송신 측)
│     │  ├─ transfer/receiver.dart        # pull 구동(수신 측)
│     │  ├─ transfer/progress.dart        # TransferProgress, TransferResult
│     │  ├─ util/units.dart               # 용량/속도 포맷
│     │  └─ log/log.dart                  # JSONL 순환 로거(§11)
│     └─ test/
│        ├─ pair_uri_test.dart
│        ├─ handshake_test.dart
│        ├─ frame_cipher_test.dart
│        ├─ rel_path_test.dart
│        ├─ scanner_test.dart
│        ├─ loopback_transfer_test.dart   # 실제 WebSocket 루프백 + MemoryDestStore
│        └─ support/memory_dest_store.dart
└─ app/
   ├─ pubspec.yaml
   ├─ lib/
   │  ├─ main.dart                        # Platform.isWindows → WindowsApp, isAndroid → AndroidApp
   │  ├─ ui/theme.dart                    # AppTokens(ThemeExtension), light/dark ThemeData
   │  ├─ ui/widgets/section_card.dart
   │  ├─ ui/widgets/status_dot.dart
   │  ├─ ui/widgets/transfer_progress_view.dart
   │  ├─ ui/widgets/info_banner.dart
   │  ├─ ui/widgets/key_value_row.dart
   │  ├─ ui/widgets/empty_state.dart
   │  ├─ ui/error_text.dart               # FdErrorCode → 한국어 문구
   │  ├─ common/identity_store.dart       # secure storage에서 Identity 로드/생성
   │  ├─ common/json_store.dart           # 앱 지원 폴더 JSON 읽기/쓰기(원자적 저장)
   │  ├─ common/trusted_store.dart        # 신뢰 기기 CRUD
   │  ├─ common/settings_store.dart
   │  ├─ windows/windows_app.dart
   │  ├─ windows/server_controller.dart   # HttpServer, 토큰, 세션, 공유 폴더 상태
   │  ├─ windows/net_candidates.dart      # IP 후보 선정(§7.5)
   │  ├─ windows/main_screen.dart         # W1
   │  ├─ android/android_app.dart
   │  ├─ android/client_controller.dart   # 연결, 세션, 전송 상태
   │  ├─ android/connector.dart           # 병렬 연결과 실패 원인 판정(§7.6)
   │  ├─ android/saf_channel.dart         # MethodChannel 래퍼
   │  ├─ android/saf_dest_store.dart      # DestStore 구현
   │  └─ android/screens/{home,scan,connecting,ready,transfer,result,settings}_screen.dart
   ├─ android/app/src/main/kotlin/com/folderdownload/app/
   │  ├─ MainActivity.kt                  # SafPlugin 등록
   │  └─ SafPlugin.kt                     # §9.3
   ├─ windows/
   └─ test/                                # 위젯 테스트(문구, 상태 표시)
```

---

## 4. 화면 목록

| ID | 플랫폼 | 화면 | 진입 조건 | 주요 상태 | 디자인 |
|---|---|---|---|---|---|
| W1 | Windows | 메인(단일 페이지) | 앱 실행 | 서버 상태, QR, 보낼 항목(폴더 또는 파일), 받는 위치, 전송(방향 표시), 신뢰 기기 | 디자인 §3, §17.7 |
| A1 | Android | 홈(기기 목록) | 앱 실행 | 신뢰 기기 없음/있음 | 디자인 §4 A1 |
| A2 | Android | QR 스캔 | A1에서 [QR 스캔] | 카메라 권한, 인식 | A2 |
| A3 | Android | 연결 중 / 실패 | QR 인식 또는 기기 탭 | connecting, failed(code) | A3 |
| A4 | Android | 연결됨(전송 준비) | 인증 성공 | [가져오기 \| 보내기] 전환. 가져오기: share_info, 저장 위치, 여유 공간. 보내기: 보낼 항목 선택과 요약(§17.7) | A4 |
| A5 | Android | 전송 중 | [가져오기] 또는 [보내기] | 진행률(방향별 제목, §17.7) | A5 |
| A6 | Android | 결과 | 전송 종료 | completed/partial/failed/cancelled | A6 |
| A7 | Android | 설정 | A1/A4 앱바 메뉴 "설정" | 같은 이름 파일 처리: `같은 이름 사본 저장`(기본) / `같은 이름 덮어쓰기`. debug 빌드에만 개발자 섹션 | A7 |
| E1 | 양쪽 | 오류 보기 | Android 앱바 메뉴 "오류 보기", A3 실패·A6 실패/일부 실패의 [오류 보기], 비정상 종료 배너의 [오류 보기]. Windows W1 상단 [오류 보기] | 보고서 생성 중 / 표시 | 디자인 §4 E1 |

### 4.1 내비게이션과 버튼 동작

Android 내비게이션(`Navigator`):

| 출발 | 동작 | 도착 | 방식 |
|---|---|---|---|
| A1 | [QR 스캔] / FAB | A2 | push |
| A1 | 기기 항목 탭 | A3(resume) | push |
| A1 | 기기 항목 길게 누름 → [신뢰 해제] 확인 | A1 | 목록 갱신 |
| A2 | QR 인식 성공 | A3(pair) | pushReplacement |
| A2 | 뒤로 | A1 | pop |
| A3 | 연결 성공 | A4 | pushReplacement |
| A3(실패) | [다시 시도] | A3 | 같은 대상으로 재시도 |
| A3(실패) | [QR 다시 스캔] | A2 | pushReplacement |
| A3 | 뒤로 | A1 | pop(연결 시도 중이면 취소) |
| A4 | 뒤로 | 확인 대화상자 "PC와 연결을 끊을까요?" → `bye` → A1 | pop |
| A4 | 연결 끊김(`CONN_LOST`, `AUTH_REVOKED` 등) | A3(실패, 코드) | pushReplacement |
| A4 | [가져오기] | A5 | push |
| A5 | 뒤로 / [취소] | 확인 대화상자 "전송을 취소할까요?" → 취소(§7.4.3) → A6(cancelled) | pushReplacement |
| A5 | 전송 종료(모든 결과) | A6 | pushReplacement |
| A6 | [완료] | 세션이 살아 있으면 A4, 아니면 A1 | pop / popUntil(first) |
| A6 | [다시 시도] | 세션이 살아 있으면 A5(새 전송), 아니면 A3(resume) | pushReplacement |

A4 버튼 활성 조건:
- [저장 위치 선택/변경]: 항상 활성.
- [가져오기]: `share_info.state == "ready"`, 저장 위치가 선택되고 권한이 유효함, 연결 상태가 `connected`. 이 세 가지가 모두 참일 때만 활성화된다.
- 여유 공간 < `share_info.bytes`이면 InfoBanner(warning)만 표시하고 [가져오기]는 막지 않는다(이미 받은 파일은 건너뛰므로 실제 필요량은 더 작을 수 있음). 실제로 공간이 부족해지면 `DEST_NO_SPACE`로 중단한다.

W1 버튼 활성 조건:
- [폴더 선택]/[변경]: 서버 상태가 `transferring`이 아니고 스캔 중이 아닐 때.
- 신뢰 기기 [해제]: 항상 활성(확인 대화상자). 연결 중인 기기를 해제하면 §6.8에 따른다.
- [로그]: 항상 활성.
- Windows에는 1차에서 [연결 끊기]와 [전송 취소] 버튼이 없다. 전송 중에 앱을 종료해도 확인을 받지 않는다(Android 쪽에서 `CONN_LOST`로 처리됨).
- QR은 연결 여부와 상관없이 항상 표시한다(다른 기기 추가용. 단, 동시 세션은 §6.7을 따름).

Windows 방화벽 배너: `settings.firewallBannerDismissed == false`일 때 W1 상단에 InfoBanner(info) "Windows 방화벽 창이 뜨면 '개인 네트워크'를 허용하세요. 휴대폰에서 연결되지 않으면 방화벽 설정을 확인하세요." + [닫기]. [닫기]를 누르면 `true`로 저장한다.

Android 앱바 메뉴(⋮): "설정"(A7, push), "오류 보기"(E1, push), "정보(버전, 이 기기 ID 앞 8자)". "로그 공유"는 없앴다(결정 H6). A5(전송 중)에서는 설정과 오류 보기 메뉴를 숨긴다.

E1 내비게이션: Android는 push, 뒤로 → 이전 화면. Windows는 `Navigator.push`로 전체 화면 페이지, 앱바 뒤로 → W1. E1을 여는 동안 연결과 전송 상태는 바뀌지 않는다.

---

## 5. API 명세 (기기 간 프로토콜 v1)

HTTP REST API는 없다. Windows가 WebSocket 서버를 열고 Android가 접속한다.

### 5.1 페어링 QR URI

```
fd1://pair?v=1&id=<serverDeviceId>&n=<urlencoded PC 이름>&k=<b64url(serverStaticPub 32B)>&t=<b64url(token 16B)>&p=<port>&h=<ip1>,<ip2>,...
```

- `b64url`은 패딩 없는 base64url이다.
- `h`는 IPv4 후보 1~4개이고 쉼표로 구분한다.
- 파싱 실패, `v != 1`, `k`가 32바이트가 아님, `t`가 16바이트가 아님, `h`가 비어 있음 → `QR_INVALID`.
- QR 오류 정정 수준은 M이다.

### 5.2 연결

- URL: `ws://<ip>:<port>/fd`. 다른 경로로 들어온 요청은 404로 응답한다.
- 서버 바인드 주소는 `InternetAddress.anyIPv4`이다. 포트는 47823이고, 실패하면 47824~47829를 차례로 시도하며, 모두 실패하면 W1에 오류 `SERVER_BIND_FAILED`를 표시한다.
- 핸드셰이크 메시지 2개는 **텍스트 프레임(JSON 평문)** 이고, 그 뒤의 모든 메시지는 **바이너리 프레임(암호문)** 이다.
- 단일 WebSocket 메시지의 최대 크기는 1 MiB이다. 초과하면 `PROTO_BAD_FRAME`으로 연결을 닫는다.

WebSocket close code:

| 코드 | 의미 |
|---|---|
| 4000 | 정상 종료(bye) |
| 4001 | 인증 실패(`AUTH_*`) |
| 4002 | 프로토콜 오류(`PROTO_*`) |
| 4003 | 다른 세션이 활성 상태(`SESSION_BUSY`) |
| 4004 | 신뢰 해제됨(`AUTH_REVOKED`) |
| 4005 | 같은 기기의 새 세션으로 교체됨(§6.7) |

수신 측이 close를 `FdErrorCode`로 바꾸는 규칙(양쪽 공통):

| close code | close 직전에 받은 `error`/`hello_err` | 결과 |
|---|---|---|
| 4000 | — | 오류 아님. 단, 전송 중(A5)에 받으면 `CONN_LOST` |
| 4001 | 있음 | 그 `code` |
| 4001 | 없음 | `AUTH_KEY_MISMATCH` |
| 4002 | 있음(`PROTO_VERSION` 등) | 그 `code` |
| 4002 | 없음 | `PROTO_BAD_FRAME` |
| 4003 | — | `SESSION_BUSY` |
| 4004 | — | `AUTH_REVOKED` |
| 4005 | — | 오류 아님(교체된 옛 세션이므로 조용히 종료) |
| 그 외 / 코드 없음 / 소켓 오류 / 감시 타임아웃 | — | `CONN_LOST` |

- 인증 전 연결(업그레이드는 됐지만 `auth_ok` 전인 연결)이 이미 4개면, 새 요청은 WebSocket 업그레이드 전에 HTTP 503으로 거절한다. 클라이언트에서는 `NET_UNREACHABLE`로 보인다.

### 5.3 암호화 프레임 구조

바이너리 WebSocket 메시지 하나:

```
[ counter: 8B big-endian ][ AES-256-GCM ciphertext ][ tag: 16B ]
```

복호한 평문 내부 구조:

```
kind(1B) = 0x01 → 제어 메시지:  [0x01][UTF-8 JSON]
kind(1B) = 0x02 → 데이터 청크:  [0x02][fileId u32 BE][offset u64 BE][data 1..262144 B]
```

청크 크기는 256 KiB(262,144 B)이고, 파일의 마지막 청크만 더 작을 수 있다.

### 5.4 제어 메시지

모든 제어 메시지는 `{"type": "..."}`을 포함한다. 방향은 W = Windows(송신 측, 서버), A = Android(수신 측, 클라이언트)이다. 휴대폰 → PC 전송에서는 송신·수신 역할이 바뀐다. 그때의 방향 규칙과 추가 메시지는 §17.2가 기준이다.

**핸드셰이크 (평문 텍스트 프레임)**

| type | 방향 | 필드 | 설명 |
|---|---|---|---|
| `hello` | A→W | `v:int=1`, `e:b64url(32B)`, `s:b64url(32B)` | 임시 공개키 e, 정적 공개키 s |
| `hello_ack` | W→A | `v:int=1`, `e:b64url(32B)` | 서버 임시 공개키 |
| `hello_err` | W→A | `code:string` | `PROTO_VERSION`. 보낸 직후 close 4002 |

`hello.v != 1`이면 Windows는 `hello_err PROTO_VERSION` + close 4002로 응답한다. `hello_ack.v != 1`이면 Android가 close 4002를 보내고 `PROTO_VERSION`으로 처리한다.

**인증 (암호화, 첫 번째 메시지)**

| type | 방향 | 필드 |
|---|---|---|
| `auth` | A→W | `mode:"pair"\|"resume"`, `token?:b64url`(pair일 때 필수), `deviceName:string` |
| `auth_ok` | W→A | `deviceId:string`, `deviceName:string`, `hosts:[string]`(현재 IP 후보 §7.5), `port:int` |
| `error` | W→A | `code`, `msg` → 직후 close 4001 |

**세션 유지**

| type | 방향 | 필드 |
|---|---|---|
| `ping` | 양방향 | `ts:int`(ms epoch) |
| `pong` | 양방향 | `ts:int`(받은 ping의 ts) |
| `bye` | 양방향 | `reason?:string` → 직후 close 4000 |

**공유와 전송**

| type | 방향 | 필드 | 설명 |
|---|---|---|---|
| `share_info` | W→A | `shareId:string(uuid v4)\|null`, `name:string\|null`, `state:"none"\|"scanning"\|"ready"\|"error"`, `files:int`, `dirs:int`, `bytes:int`, `excluded:int` | `auth_ok` 직후 1회, 이후 상태가 바뀔 때마다 보냄. `excluded`는 스캔에서 제외된 항목 수(링크, 제외 이름, 경로 규칙 위반, 읽기 거부 폴더) |
| `manifest_req` | A→W | — | Windows는 **요청을 받을 때마다 현재 폴더를 다시 스캔**한다(§7.1). `share_info(scanning)` → 스캔 → 새 `shareId`로 `share_info(ready)` → `manifest_page`들. 공유 폴더가 없거나 스캔이 실패하면 `error SHARE_NONE` |
| `manifest_page` | W→A | `shareId`, `page:int`(0부터), `entries:[{i:int, p:string, d:bool, s:int}]`, `last:bool` | 페이지당 최대 1000개, **그리고** 직렬화한 JSON이 512 KiB 이하가 되도록 자른다. `i`는 1부터 시작하는 고유 id, `p`는 상대경로(§7.3), `d`는 디렉터리 여부, `s`는 크기(디렉터리는 0). 순서는 §7.1 |
| `transfer_begin` | A→W | `shareId`, `files:int`, `bytes:int` | 송신 측이 `transferring` 상태로 바뀜(폴더 변경 잠금). `shareId`가 현재 스냅샷과 다르면 `error SHARE_CHANGED` |
| `file_hash_req` | A→W | `shareId`, `i` | 충돌 판정용 |
| `file_hash` | W→A | `i`, `sha256:hex` | 읽기 실패 시 `file_error` |
| `file_req` | A→W | `shareId`, `i` | `shareId` 불일치 → `error SHARE_CHANGED` |
| `file_start` | W→A | `i`, `s:int` | 이어서 데이터 청크들이 옴 |
| `file_end` | W→A | `i`, `sha256:hex` | 송신하며 계산한 해시 |
| `file_error` | W→A | `i`, `code:"FILE_READ_FAILED"\|"FILE_CHANGED"`, `msg` | 해당 파일만 실패 |
| `ack` | A→W | `i`, `o:int`(해당 파일에서 수신하고 저장까지 마친 바이트 수) | 4 MiB마다, 그리고 파일 끝에서 보냄 |
| `progress` | A→W | `doneFiles`, `doneBytes`, `skippedFiles`, `failedFiles`, `totalFiles`, `totalBytes`, `current:string\|null`, `bps:int` | 500 ms마다. Windows 진행률 표시용 |
| `transfer_end` | A→W | `result:"completed"\|"partial"\|"cancelled"\|"failed"`, `ok`, `skipped`, `failed`, `code?:string`(failed일 때 원인) | 송신 측이 `connected`로 돌아가고 폴더 잠금을 해제 |
| `transfer_cancel` | A→W | — | 송신 측은 진행 중인 파일 송신과 해시 계산을 즉시 멈추고, ack 대기를 풀고, 대기 중인 요청을 버린 뒤 `transfer_cancelled`를 보냄 |
| `transfer_cancelled` | W→A | — | 이 메시지 이후에는 이전 요청에 대한 청크나 `file_*`가 오지 않음을 보장 |
| `error` | W→A | `code`, `msg` | 아래 표 참고 |

`error` 메시지 처리(1차에서는 W→A만 보낸다. Android가 Windows에 오류를 알릴 때는 `transfer_end`의 `code`를 쓴다):

| code | 보내는 시점 | 세션 |
|---|---|---|
| `AUTH_TOKEN_INVALID`, `AUTH_UNKNOWN_DEVICE` | `auth` 판정 실패 | 직후 close 4001 |
| `SESSION_BUSY` | `auth` 시점에 다른 기기가 활성 상태 | 직후 close 4003 |
| `AUTH_REVOKED` | 신뢰 해제 | 직후 close 4004 |
| `PROTO_BAD_FRAME` | 알 수 없는 type, 필수 필드 누락, JSON 파싱 실패 | 직후 close 4002 |
| `SHARE_NONE` | 공유 폴더가 없거나 스캔에 실패했는데 `manifest_req`가 옴 | **유지**. Android는 A4로 돌아가 안내 |
| `SHARE_CHANGED` | `transfer_begin`/`file_req`/`file_hash_req`의 `shareId` 불일치 | **유지**. Android는 전송을 `failed(SHARE_CHANGED)`로 끝냄 |

### 5.5 흐름 제어 (송신 측)

- 송신 측은 파일마다 `sent - acked ≤ 16 MiB`를 유지한다. 초과하면 다음 `ack`가 올 때까지 읽기를 멈춘다.
- 동시에 처리하는 파일 요청은 1개다. 수신 측은 `file_end` 또는 `file_error`를 받은 뒤에 다음 `file_req`를 보낸다.

### 5.6 전체 시퀀스 (1차)

```
A                                   W
|-- WS connect ws://ip:port/fd ---->|
|-- hello{v,e,s} (text) ----------->|  W: v가 다르면 hello_err PROTO_VERSION
|<-------- hello_ack{v,e} (text) ---|
|   (양쪽 키 유도 §6.3)              |
|== auth{mode,token?,deviceName} ==>|  W: §6.5 검사(활성 세션 검사 포함)
|<== auth_ok ========================|
|<== share_info =====================|
|== ping/pong (5초마다, 양방향) =====|
|                                   |  (W에서 폴더 선택 → share_info 갱신)
|== manifest_req ==================>|  W: 다시 스캔
|<== share_info(scanning→ready) =====|
|<== manifest_page × N ==============|
|== transfer_begin =================>|
|  각 엔트리 e에 대해 (§9.1):        |
|   [충돌 시] file_hash_req ========>|
|   <======== file_hash =============|
|   file_req{i} ===================>|
|   <== file_start, chunk…, file_end |
|   ack (4 MiB마다) ================>|
|== progress (500 ms) ==============>|
|== transfer_end ===================>|
```

---

## 6. 인증 흐름과 보안 설계

### 6.1 신원(Identity)

- 각 기기는 처음 실행할 때 정적 X25519 키쌍을 생성한다.
- 비밀키 32바이트를 b64url로 인코딩해 `flutter_secure_storage`의 키 `fd.identity.x25519.private`에 저장한다. 공개키는 비밀키에서 매번 계산한다.
- `deviceId` = hex(SHA-256(staticPub)[0:16]), 소문자 32자.

### 6.2 페어링 토큰 (Windows)

- 128비트 CSPRNG(`Random.secure()`)로 생성한다. 유효 기간은 생성 후 5분이다.
- 서버는 **현재 토큰 1개만** 유효하게 둔다. 5분이 지나거나 사용되면 즉시 새 토큰을 만들고 QR을 갱신한다.
- 비교는 상수 시간으로 한다(바이트 XOR 누적).

### 6.3 키 유도

입력: Android 임시키 eA, 정적키 sA, Windows 임시키 eW, 정적키 sW. 임시키는 연결마다 새로 만든다.

```
dh1 = X25519(eA_priv, eW_pub)   = X25519(eW_priv, eA_pub)
dh2 = X25519(eA_priv, sW_pub)   = X25519(sW_priv, eA_pub)
dh3 = X25519(sA_priv, eW_pub)   = X25519(eW_priv, sA_pub)
th  = SHA-256( "FD1-HS" || eA_pub || sA_pub || eW_pub || sW_pub )
okm = HKDF-SHA256(ikm = dh1||dh2||dh3, salt = th, info = "fd1 session keys", length = 64)
k_a2w = okm[0:32]   # Android → Windows 방향 키
k_w2a = okm[32:64]  # Windows → Android 방향 키
```

- Android는 sW_pub를 QR(pair) 또는 신뢰 기기 저장소(resume)에서 가져온다. 서버를 사칭하는 쪽은 sW_priv가 없으므로 dh2를 계산할 수 없고, 따라서 첫 암호 메시지를 복호할 수 없다.
- Windows는 sA_pub를 `hello.s`에서 받는다. 클라이언트는 sA_priv가 있어야 dh3를 계산할 수 있다.
- 어떤 DH 결과든 전부 0이면 `PROTO_BAD_FRAME`으로 연결을 닫는다(저차수 점 방어).

### 6.4 프레임 암호화

- 알고리즘은 AES-256-GCM, AAD는 없다.
- nonce(12B) = 방향 접두사 4B(`0x00000001` = A→W, `0x00000002` = W→A) || counter 8B BE.
- counter는 방향마다 0부터 시작해 메시지마다 1씩 증가한다. 수신 측은 기대값과 정확히 같은 counter만 받는다. 다르거나 복호에 실패하면 `PROTO_BAD_FRAME`(인증 이전이면 `AUTH_KEY_MISMATCH`)으로 처리하고 close 4002(인증 이전이면 4001)로 닫는다.

### 6.5 인증 판정 (Windows, `auth` 수신 시)

1. 첫 암호 메시지 복호 실패 → close 4001. 로그 `AUTH_KEY_MISMATCH`(Android가 다른 sW를 가정함).
2. `mode == "pair"`: `token`이 현재 토큰과 같고 만료 전이면 → 토큰 폐기 + 새 토큰 생성 → 신뢰 목록에 `{deviceId(sA), name, publicKey(sA), pairedAt=now, lastSeenAt=now}`를 추가(이미 있으면 `name`과 `lastSeenAt`만 갱신하고 `pairedAt`은 유지). 아니면 `error AUTH_TOKEN_INVALID` + close 4001.
3. `mode == "resume"`: sA가 신뢰 목록에 있으면 통과. 없으면 `error AUTH_UNKNOWN_DEVICE` + close 4001.
4. 활성 세션 검사(§6.7)를 원자적으로 수행한다. Dart 이벤트 루프는 단일 스레드이므로, 검사와 활성 세션 등록 사이에 `await`를 두지 않는다.
5. 통과 → `auth_ok`, `share_info`를 보내고 세션을 활성화. `lastSeenAt`을 갱신.

Android 쪽 `auth` 응답 처리:
- `auth_ok` → 신뢰 목록에 서버를 저장하거나 갱신. `name`, `publicKey`, `lastSeenAt`을 쓰고, `port = auth_ok.port`, `hosts` = [실제로 연결에 성공한 IP] + `auth_ok.hosts`(중복 제거, 최대 4개). pair 모드에서 QR의 `id`와 `auth_ok.deviceId`가 다르면 `AUTH_KEY_MISMATCH`로 처리.
- `error` 또는 close 4001 → 해당 코드로 A3 실패 화면. 코드 없이 4001을 받으면 `AUTH_KEY_MISMATCH`.

### 6.6 세션 감시

- 양쪽 모두 5초마다 `ping`을 보낸다.
- 마지막 프레임 수신 후 15초가 지나면 `CONN_LOST`로 판단하고 소켓을 닫는다. 소켓 `done`이나 오류가 발생해도 즉시 `CONN_LOST`로 처리한다(정상 `bye`/4000 제외).

### 6.7 동시 세션

- Windows는 활성(인증 완료) 세션을 최대 1개 둔다. 검사는 `hello` 시점이 아니라 **`auth` 판정 시점**에 한다.
  - 활성 세션이 없으면 → 새 세션을 활성화.
  - 활성 세션의 deviceId가 새 세션과 **같으면** → 옛 세션을 close 4005로 닫고(진행 중이던 전송은 송신 측에서 종료) 새 세션으로 교체. 네트워크가 잠깐 끊긴 뒤 바로 재접속하는 경우를 위한 규칙이다.
  - 다르면 → `error SESSION_BUSY` + close 4003.
- 인증 전 연결은 동시에 최대 4개까지 받는다(초과하면 §5.2에 따라 HTTP 503). 10초 안에 인증하지 못하면 close 4001로 닫는다.

### 6.8 신뢰 해제

- Windows에서 해제 → 목록에서 삭제. 해당 기기가 연결 중이면 `error AUTH_REVOKED` + close 4004, Windows 상태는 `listening`(배너 없음). Android는 이 서버를 신뢰 목록에서 삭제하고 A3 실패(`AUTH_REVOKED`)를 표시.
- Android에서 해제 → 로컬 목록에서만 삭제. 연결 중이면 `bye` 후 종료. Windows는 정상 `bye`/4000을 받으면 `listening`으로 돌아가고 배너를 띄우지 않는다.

### 6.9 경로와 파일 보안

- Android는 경로를 요청하지 않고 매니페스트의 **id**로만 요청한다. Windows는 `Map<int, String absolutePath>`로 조회하므로 경로 조작이 원천적으로 불가능하다.
- 스캔할 때 링크(심볼릭 링크, 정션)는 `Link` 타입으로 보고되므로 제외한다. `followLinks: false`.
- 제외 이름(대소문자 무시): `Thumbs.db`, `desktop.ini`.
- Android는 받은 모든 `p`를 §7.3 규칙으로 다시 검증하고, 위반한 엔트리는 실패(`DEST_INVALID_PATH`)로 처리한다.

### 6.10 위협과 대응 요약

| 위협 | 대응 |
|---|---|
| 같은 WiFi의 도청 | E2E AES-GCM |
| 가짜 PC(MITM) | QR에 sW_pub 고정, dh2 |
| QR 사진 유출 후 재사용 | 1회용 5분 토큰 |
| 페어링하지 않은 기기의 접속 | resume는 신뢰 목록만 허용, pair는 토큰 필요 |
| 선택 폴더 밖 파일 유출 | id 기반 요청, 링크 제외 |
| 재전송 공격 | 엄격한 counter |
| 로그를 통한 유출 | 마스킹(§11) |
| 페어링한 휴대폰이 보낸 파일(실행 파일 포함) | 받는 위치 밖 쓰기 불가(상대경로·`validateWindowsRelPath` 검증), 덮어쓰기 금지(I8), MOTW 표시(§17.11-12) |

---

## 7. 핵심 로직 상세

### 7.1 Windows 폴더 스캔 (`scanner.dart`)

- 입력: 루트 절대경로. 출력: `List<ManifestEntry{int i, String p, bool d, int s, String absPath}>`, 통계 `{files, dirs, bytes}`.
- 각 디렉터리는 `Directory.list(followLinks:false)`로 읽는다. 순회 순서는 아래 "순서" 규칙을 따른다.
- 루트 자체는 엔트리에 넣지 않는다(루트 이름은 `share_info.name`).
- 하위 디렉터리를 읽지 못하면(접근 거부) 건너뛰고 WARN 로그를 남긴다.
- 스캔은 `Isolate.run`에서 실행한다. 진행 중에는 `share_info.state = "scanning"`, 완료되면 `"ready"`와 새 `shareId`, 루트 자체를 읽지 못하면 `"error"`.
- 스캔 결과(매니페스트)는 메모리에 보관한다. `manifest_req`가 오면 이 스냅샷을 페이징해서 보낸다.

검토 반영으로 확정한 세부 규칙:
- **순서**: 전위(pre-order) DFS. 각 디렉터리 안에서는 **파일 먼저, 그다음 하위 디렉터리**. 각각 이름순(NFC 후 소문자 비교, 같으면 원문 코드포인트 비교)으로 정렬한다. 디렉터리 엔트리는 항상 그 자손보다 먼저 온다.
- **스캔 시점**: (1) 폴더를 선택했을 때, (2) 앱 시작 시 `lastSharePath`를 복원할 때, (3) **`manifest_req`를 받을 때마다**. 스캔할 때마다 새 `shareId`(uuid v4)를 만들고 `Map<int, absPath>`를 교체한다. `transferring` 상태에서는 폴더 선택이 잠겨 있고, 같은 세션의 다음 `manifest_req`는 전송이 끝난 뒤에만 온다. 따라서 전송 중에는 스냅샷이 바뀌지 않는다.
- **동시 스캔**: 스캔에는 세대 번호를 붙인다. 진행 중에 폴더를 다시 선택하면 이전 스캔 결과는 버린다(세대가 다르면 무시).
- **루트 이름**(`share_info.name`): `p.basename(root)`. 드라이브 루트(`D:\`)면 `Drive_D`. 이 이름에 §7.3 세그먼트 규칙을 적용하고, 금지 문자는 `_`로 바꾼다. 결과가 비면 `PC_Folder`.
- **경로 길이**: 상대경로의 UTF-8 길이가 1024바이트를 넘거나 §7.3을 위반하면 해당 항목(디렉터리면 하위 전체)을 제외하고 `excluded`를 1 증가시키며 WARN 로그를 남긴다.
- **긴 경로(Windows)**: 절대경로가 260자 이상이면 열 때 `\\?\` 접두사를 붙인다(UNC는 `\\?\UNC\`).

### 7.2 Windows 파일 송신 (`sender.dart`)

- `file_req{i}` 수신 → 엔트리 조회(없거나 디렉터리면 `file_error FILE_READ_FAILED`).
- 파일을 열고 현재 크기가 매니페스트 `s`와 다르면 `file_error FILE_CHANGED`.
- `file_start{i,s}` → 256 KiB씩 읽어 청크를 보내면서 SHA-256을 갱신 → `file_end{i, sha256}`. 읽기 예외가 나면 `file_error FILE_READ_FAILED`.
- 보낸 바이트 수가 `s`와 다르면(도중에 파일이 잘림) `file_error FILE_CHANGED`.
- `transfer_cancel` 수신 → 현재 파일 읽기와 해시 계산을 중단하고, ack 대기 `Completer`를 완료시켜 루프를 빠져나오고, 큐에 쌓인 요청을 비운 뒤 `transfer_cancelled`를 보낸다. 상태는 `connected`.
- 세션이 끊기면(close, `CONN_LOST`) 진행 중인 송신을 즉시 중단하고 파일 핸들을 닫는다.
- `file_hash_req{i}` → 파일 전체를 읽어 SHA-256 계산 → `file_hash`.

### 7.3 상대경로 규칙 (`rel_path.dart`)

- 구분자는 `/`. Windows 쪽은 `\`를 `/`로 바꾼 뒤 NFC로 정규화한다.
- 유효 조건: 비어 있지 않음. `/`로 시작하지 않음. 세그먼트에 `""`, `.`, `..`이 없음. 문자 `\0`, `\\`, `:`, `*`, `?`, `"`, `<`, `>`, `|`, 제어문자(0x00–0x1F)가 없음. 세그먼트 길이 ≤ 255바이트(UTF-8).
- `validateRelPath(String) → bool`, `normalizeFromWindows(String root, String abs) → String`.

### 7.4 Android 수신 (`receiver.dart`)

`Receiver.run(session, destStore, shareInfo) → Future<TransferResult>`:

#### 7.4.1 절차

1. `manifest_req` → `manifest_page`를 `last == true`까지 누적한다. 매니페스트의 `shareId`를 이후 모든 요청에 쓴다. `error SHARE_NONE`이면 전송을 시작하지 않고 A4로 돌아간다.
2. 여유 공간은 A4 표시용으로만 쓰고 시작을 막지 않는다(§4.1).
3. 루트 이름 = `share_info.name`. §7.3 세그먼트 규칙에 맞지 않으면 `PC_Folder`. `destStore.ensureRoot(name)`: 같은 이름의 **디렉터리**가 있으면 재사용하고, 같은 이름의 **파일**이 있으면 `uniqueName`으로 새 디렉터리를 만든다.
4. `transfer_begin{shareId, files, bytes}`를 보낸다. `error SHARE_CHANGED`를 받으면 결과 `failed(SHARE_CHANGED)`.
5. 디렉터리 경로 매핑 `Map<String srcDirRel, String destDirRel>`을 둔다(루트 = `""` → `""`). 엔트리의 대상 경로 = `매핑[부모] + "/" + 이름`.
6. 엔트리를 순서대로 처리한다.
   - **경로 검증**: `validateRelPath(p)`가 거짓이면 그 엔트리는 실패(`DEST_INVALID_PATH`)다. 디렉터리라면 그 자손 파일도 모두 같은 코드로 실패 처리한다. 이하 같음.
   - **디렉터리**: `stat(대상)`의 결과에 따라 처리한다.
     - 없음 → `ensureDir`.
     - 디렉터리 → 재사용.
     - 파일 → `uniqueName`으로 새 디렉터리를 만들고 매핑을 그 이름으로 둔다.
     - `ensureDir`에서 예외 → 그 디렉터리와 자손 파일을 모두 실패(`FILE_WRITE_FAILED`)로 처리한다.
   - **파일**:
     1. `existing = stat(대상)`.
     2. `existing`이 디렉터리 → 대상 = `uniqueName(대상)`.
     3. `existing`이 파일이고 크기가 같으면 → `file_hash_req` → 로컬 `sha256(대상)`과 비교. 같으면 **skipped**. 다르거나 로컬 해시 읽기가 실패하면 → 충돌 처리(아래). `file_error`가 오면 이 파일을 **failed(code)**로 처리하고 다음 엔트리로 넘어간다.
     4. `existing`이 파일이고 크기가 다르면 → 충돌 처리.
     - **충돌 처리**(설정 `conflictPolicy`, §12.4): `copy`(기본값) → 대상 = `uniqueName(대상)`. `overwrite` → 대상은 그대로 두고 `replaceExisting = true`로 표시한다. 전송 시작 시점의 설정값을 전송이 끝날 때까지 사용한다(`Receiver` 생성자 인자 `ConflictPolicy`).
     5. 임시 파일 = 같은 디렉터리의 `.fdtmp-<i>-<6자 랜덤 hex>`. 이 이름으로 `openWrite`.
     6. `file_req{shareId, i}` → `file_start` → 청크마다 `fileId == i`이고 offset이 연속인지 확인한다(아니면 `PROTO_BAD_FRAME`으로 세션 종료). write와 증분 SHA-256을 수행하고, 저장한 바이트가 4 MiB를 넘을 때마다 `ack`.
     7. `file_end` → close → 해시 비교. 일치하면: `replaceExisting`이면 먼저 `delete(대상)`(검증된 새 파일이 준비된 뒤에만 기존 파일을 지움), 그다음 `rename(임시 → 대상의 마지막 세그먼트)` → **ok**. 불일치하면 임시 파일을 삭제하고 5번부터 **1회** 재시도하며, 또 실패하면 **failed(`FILE_HASH_MISMATCH`)**.
     8. `file_error` → 임시 파일 삭제 → **failed(code)**.
     9. 쓰기나 rename 예외 → 임시 파일 삭제 → **failed(`FILE_WRITE_FAILED`)**. 예외 코드가 `DEST_NO_PERMISSION` 또는 `DEST_NO_SPACE`이면 전송 전체를 **중단**한다(아래 결과 판정 참고).
7. 결과 판정과 종료:
   - 세션 오류(`CONN_LOST` 등) → 현재 임시 파일을 삭제(최선 노력) → `failed(code)`. 세션이 없으므로 `transfer_end`는 보내지 않는다.
   - 전체 중단(`DEST_NO_PERMISSION`, `DEST_NO_SPACE`, `SHARE_CHANGED`) → `transfer_end{result:"failed", code}`.
   - 취소 → §7.4.3.
   - 정상 종료: `failed == 0` → `completed`. `failed > 0`이고 `ok + skipped > 0` → `partial`. `failed > 0`이고 `ok + skipped == 0` → `failed`(code = 마지막 파일 오류 코드). `transfer_end`를 보낸다.
   - 파일이 0개인 소스(빈 폴더만 있거나 완전히 빈 경우)는 디렉터리만 만들고 `completed`.

#### 7.4.2 이름 규칙

- `uniqueName("a/b/photo.jpg")`: 같은 디렉터리에서 `photo (1).jpg`, `photo (2).jpg` … 중 존재하지 않는 첫 이름을 고른다. 확장자가 없거나 이름이 `.`으로 시작하면(`.bashrc`) 이름 끝에 ` (1)`을 붙인다. 확장자는 마지막 `.` 뒤의 문자열이다.
- 존재 여부 비교는 **NFC 정규화 후 대소문자를 무시**하고 한다(FAT/exFAT/sdcardfs 대응). `stat`도 같은 규칙으로 찾는다.
- 임시 파일 접두사 `.fdtmp-`로 시작하는 소스 파일도 그대로 받는다(임시 이름에 랜덤 값이 들어 있어 충돌하지 않음).
- **남은 임시 파일 정리**: `SafDestStore`가 어떤 디렉터리의 `childDocs`를 처음 조회할 때, 이름이 `.fdtmp-`로 시작하는 문서를 삭제한다. 강제 종료로 남은 파일은 다음 전송에서 그 디렉터리를 방문할 때 정리된다.

#### 7.4.3 취소

- 사용자가 취소하면 `transfer_cancel`을 보내고 **취소 중** 상태로 들어간다. 이 상태에서는 모든 청크와 `file_*`/`file_hash`를 버린다.
- `transfer_cancelled`를 받거나 5초가 지나면 → 현재 임시 파일을 삭제 → `transfer_end{result:"cancelled"}` → A6(cancelled). 5초 안에 `transfer_cancelled`가 오지 않으면 세션을 `bye`로 닫는다.
- 매니페스트를 받는 중에 취소하면 남은 페이지를 무시하고 `transfer_begin`을 보내지 않은 채 A4로 돌아간다.
- 평상시(취소 중이 아닐 때)에도, 현재 요청한 `i`가 아닌 `fileId`의 청크나 `file_*`가 오면 `PROTO_BAD_FRAME`이다.

#### 7.4.4 진행률

- `TransferProgress{totalFiles, totalBytes, doneFiles, skippedFiles, failedFiles, processedBytes, currentPath, currentReceived, bps}`.
- `processedBytes` = (ok + skipped + failed인 파일 크기의 합) + 현재 파일의 `currentReceived`. 해시 재시도를 하면 `currentReceived`를 0으로 되돌린다.
- 진행률(%) = `processedBytes / totalBytes`. `totalBytes == 0`이면 `doneFiles / totalFiles`, 둘 다 0이면 100%.
- `bps` = 최근 3초 동안 실제로 수신한 바이트의 이동평균. skip은 포함하지 않는다.
- 250 ms마다 UI에 알리고, 500 ms마다 `progress` 메시지를 보낸다(`doneBytes` 필드에는 `processedBytes`를 넣는다).

### 7.5 Windows IP 후보 (`net_candidates.dart`)

- `NetworkInterface.list(type: IPv4, includeLoopback: false)`.
- 사설 대역(10/8, 172.16/12, 192.168/16)만 고른다. 169.254/16은 제외한다.
- 인터페이스 이름에 `vEthernet`, `VirtualBox`, `VMware`, `Hyper-V`, `WSL`, `Docker`, `Loopback`, `Bluetooth`가 들어 있으면(대소문자 무시) 후순위로 둔다. 이름에 `Wi-Fi`, `WLAN`, `Wireless`가 들어 있으면 최우선이다.
- 최대 4개. 하나도 없으면 W1에 `NET_NO_LAN`("네트워크에 연결되어 있지 않습니다")을 표시하고 QR은 띄우지 않는다.
- 30초마다 다시 계산하고, 바뀌면 QR을 갱신한다. 이때 토큰은 유지하고 만료 시각도 바꾸지 않는다.
- PC 이름 = `Platform.localHostname`.

### 7.6 Android 연결과 실패 판정 (`connector.dart`)

1. `phoneIp = network_info_plus.getWifiIP()`. null이어도 **바로 실패하지 않는다**(휴대폰이 핫스팟을 켜고 PC가 거기에 붙은 경우를 위해).
2. 후보 `h`마다 `WebSocket.connect('ws://h:p/fd')`를 **병렬로** 시도하고, 각각 5초 타임아웃을 건다. 가장 먼저 성공한 연결을 쓰고 나머지는 닫는다.
3. 모두 실패하면:
   - `phoneIp == null` → `NET_NO_WIFI`.
   - `phoneIp`의 /24(앞 3옥텟)와 같은 후보가 하나도 없으면 → `NET_DIFFERENT_NETWORK`. 서브넷 마스크 대신 /24 고정 휴리스틱을 쓴다(가정용 공유기 대부분이 /24).
   - 그 외 → `NET_UNREACHABLE`.
- Android 기기 이름(`auth.deviceName`) = `device_info_plus`의 `"${manufacturer} ${model}"`(예: `samsung SM-S921N`).
4. 성공하면 핸드셰이크와 인증으로 넘어간다(핸드셰이크와 인증 단계 전체의 타임아웃은 10초, 초과하면 `NET_UNREACHABLE`).

resume 연결: 신뢰 기기에 저장된 `hosts`와 `port`로 위 과정을 그대로 수행한다. 실패 화면에 [QR 다시 스캔]을 제공한다(새 QR은 pair 모드로 처리하되, 같은 서버 키라면 목록을 갱신하는 것으로 끝남).

### 7.7 상태 머신

Windows `ServerState`:

| 현재 | 이벤트 | 다음 | 표시 |
|---|---|---|---|
| starting | 바인드 성공 | listening | QR |
| starting | 바인드 실패 | error(`SERVER_BIND_FAILED`) | 배너, QR 숨김 |
| listening | `auth_ok` | connected(device) | "연결됨: <기기명>" |
| connected | `transfer_begin` | transferring | 전송 카드 진행률, 폴더 변경 잠금 |
| transferring | `transfer_end` | connected | 전송 카드 결과 요약(성공·건너뜀·실패), 잠금 해제 |
| transferring | `transfer_cancel` 처리 완료 | connected | 전송 카드 "휴대폰에서 전송을 취소했습니다" |
| connected/transferring | `bye`/4000, 신뢰 해제, 4005 교체 | listening(교체 시에는 connected 유지) | 배너 없음 |
| connected/transferring | `CONN_LOST` | listening | 오류 배너 10초, 전송 중이었다면 전송 카드에 "연결 끊김" 결과 |

Android `ConnState`: `idle → connecting → connected → transferring → connected`, 그리고 `failed(code)`. 전환과 화면의 대응은 §4.1을 따른다.

Android 생명주기: 포그라운드 서비스를 쓰지 않는다(결정사항 C6). 전송 중에는 `WakelockPlus.enable()`로 화면을 켠 상태로 두고, A5에 경고 배너를 띄운다. 앱이 백그라운드로 가도 전송을 계속 시도하며, OS가 소켓을 끊으면 `CONN_LOST`로 처리한다.

---

## 8. 에러 코드

`FdErrorCode` enum 이름이 곧 와이어 문자열이다.

| 코드 | 발생 위치 | 사용자 문구(한국어) | 처리 |
|---|---|---|---|
| `NET_NO_WIFI` | A 연결 | 휴대폰이 WiFi에 연결되어 있지 않습니다. PC와 같은 WiFi에 연결한 뒤 다시 시도하세요. | A3 실패 |
| `NET_DIFFERENT_NETWORK` | A 연결 | PC와 같은 WiFi에 연결되어 있지 않습니다. 휴대폰을 PC와 같은 WiFi에 연결한 뒤 다시 시도하세요. | A3 실패 |
| `NET_UNREACHABLE` | A 연결 | PC에 연결할 수 없습니다. PC 앱이 실행 중인지, Windows 방화벽에서 '개인 네트워크'가 허용되어 있는지 확인하세요. 공유기의 AP 격리(게스트 WiFi)도 원인일 수 있습니다. | A3 실패 |
| `NET_NO_LAN` | W | 네트워크에 연결되어 있지 않습니다. | W1 배너, QR 숨김 |
| `SERVER_BIND_FAILED` | W | 연결 대기를 시작할 수 없습니다(포트 47823~47829 사용 중). | W1 배너 |
| `CONN_LOST` | 양쪽 | 연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요. | A: A3 또는 A6, W: 배너 |
| `PROTO_VERSION` | 양쪽 | 앱 버전이 맞지 않습니다. 두 기기의 앱을 최신 버전으로 업데이트하세요. | close 4002 |
| `PROTO_BAD_FRAME` | 양쪽 | 통신 오류가 발생했습니다. 다시 연결하세요. | close 4002 |
| `AUTH_TOKEN_INVALID` | W→A | QR 코드가 만료되었습니다. PC 화면의 새 QR을 다시 스캔하세요. | close 4001 |
| `AUTH_UNKNOWN_DEVICE` | W→A | 이 PC와의 연결 정보가 없습니다. QR을 다시 스캔하세요. | close 4001 |
| `AUTH_KEY_MISMATCH` | A | PC 정보가 바뀌었습니다. QR을 다시 스캔하세요. | close 4001 |
| `AUTH_REVOKED` | W→A | PC에서 이 기기의 연결을 해제했습니다. | close 4004, 신뢰 목록에서 삭제 |
| `SESSION_BUSY` | W→A | PC가 다른 기기와 연결되어 있습니다. | close 4003 |
| `SHARE_NONE` | A | PC에서 보낼 폴더를 선택하세요. | A4 안내 |
| `SHARE_CHANGED` | W→A | PC에서 폴더가 변경되었습니다. 다시 시도하세요. | `transfer_begin`/`file_req`/`file_hash_req`의 shareId 불일치. 세션 유지, 전송 failed |
| `FILE_READ_FAILED` | W→A | 파일을 읽을 수 없습니다. | 파일 실패 |
| `FILE_CHANGED` | W→A | 전송 중 파일이 변경되었습니다. | 파일 실패 |
| `FILE_HASH_MISMATCH` | A | 파일 검증에 실패했습니다. | 1회 재시도 후 파일 실패 |
| `FILE_WRITE_FAILED` | A | 파일을 저장할 수 없습니다. | 파일 실패 |
| `DEST_NO_PERMISSION` | A | 저장 위치에 접근할 권한이 없습니다. 저장 위치를 다시 선택하세요. | 전송 중단 |
| `DEST_NO_SPACE` | A | 여유 공간이 부족합니다. | A4 경고(시작은 허용), 전송 중 발생 시 전송 중단(failed) |
| `DEST_INVALID_PATH` | A | 사용할 수 없는 파일 이름입니다. | 파일 실패 |
| `CAMERA_DENIED` | A | 카메라 권한이 필요합니다. | A2 안내 |
| `QR_INVALID` | A | FolderDownload QR 코드가 아닙니다. | A2 하단 스낵바, 스캔 계속 |
| `CANCELLED` | A | 전송을 취소했습니다. | A6 |
| `INTERNAL` | 양쪽 | 알 수 없는 오류가 발생했습니다. 로그를 확인하세요. | 해당 화면 오류 |
| `RECV_BUSY` | W→A | PC가 다른 전송을 처리하고 있습니다. 끝난 뒤 다시 시도하세요. | `send_offer` 거절(§17.6). 세션 유지, A4에 스낵바 |
| `RECV_DIR_UNAVAILABLE` | W→A | PC의 받는 위치를 사용할 수 없습니다. PC에서 받는 위치를 확인하세요. | `send_offer` 거절 또는 받는 폴더 생성 실패(§17.6). 세션 유지, A4에 스낵바 |
| `RECV_NO_RESPONSE` | A | PC가 응답하지 않습니다. 다시 시도하세요. | `send_offer` 후 10초 안에 응답 없음(§17.6). A6 failed |
| `OFFER_EXPIRED` | A→W | 휴대폰이 보내기 요청을 취소했습니다. 휴대폰에서 다시 보내세요. | 닫힌 offer에 대한 `manifest_req` 거절(§17.11-1). 세션 유지, W1 전송 카드 결과 |

역방향에서는 일부 코드의 문구가 다르다(§17.11-3).

---

## 9. 저장소 인터페이스

### 9.1 엔트리 처리 순서

매니페스트 순서대로 처리한다(§7.1 전위 DFS). Android는 `상대경로 → docUri` 캐시를 메모리에 둔다.

### 9.2 `DestStore` (fd_core, abstract)

```dart
abstract class DestStore {
  Future<int> freeBytes();
  Future<String> ensureRoot(String rootName);          // 실제 사용한 루트 이름 반환. 이후 모든 경로는 root 기준
  Future<void> ensureDir(String rel);
  Future<DestStat?> stat(String rel);                  // DestStat{bool isDir, int size}. 없으면 null. 이름 비교는 §7.4.2
  Future<String> sha256(String rel);                   // hex
  Future<String> uniqueName(String rel);               // rel과 같은 디렉터리의 새 상대경로
  Future<DestWriter> openWrite(String rel);            // 존재하면 덮어써서 새로 만듦
  Future<void> rename(String fromRel, String toRel);   // 같은 디렉터리 안
  Future<void> delete(String rel);                     // 없으면 무시
}
abstract class DestWriter {
  Future<void> write(Uint8List data);
  Future<void> close();
}
```

예외는 `FdError(code)`로 던진다(`DEST_NO_PERMISSION`, `DEST_NO_SPACE`, `FILE_WRITE_FAILED`).

테스트용 구현은 `MemoryDestStore`(test/support), 3차 대비용은 `LocalDirDestStore`(dart:io, fd_core에 포함하며 Windows 쓰기와 테스트에 사용).

### 9.3 Android SAF 채널 (`SafPlugin.kt`, 채널명 `fd/saf`)

모든 메서드는 비동기이며 IO 디스패처에서 실행한다. 오류는 `PlatformException(code = FdErrorCode 이름)`으로 돌려준다.

| 메서드 | 인자 | 반환 | 구현 |
|---|---|---|---|
| `pickTree` | — | `{uri, label}` 또는 null | `ACTION_OPEN_DOCUMENT_TREE` → `takePersistableUriPermission(READ\|WRITE)`. label은 `DocumentsContract.getTreeDocumentId`에서 만든 사람이 읽을 수 있는 경로(`primary:Pictures` → `내장 저장공간/Pictures`) |
| `hasPermission` | `treeUri` | bool | `contentResolver.persistedUriPermissions`에 쓰기 권한이 있는지 |
| `childDocs` | `parentDocUri` | `[{name, uri, isDir, size}]` | `buildChildDocumentsUriUsingTree` 쿼리 |
| `createDir` | `parentDocUri, name` | `uri` | `DocumentsContract.createDocument(MIME_TYPE_DIR)` |
| `createFile` | `parentDocUri, name` | `{uri, name}` | MIME `application/octet-stream`. 반환된 실제 이름이 요청과 다르면 문서를 삭제하고 `FILE_WRITE_FAILED` |
| `openWrite` | `docUri` | `handle:int` | `openOutputStream(uri, "wt")`를 핸들 맵에 보관 |
| `write` | `handle, bytes` | — | `OutputStream.write`. `IOException`의 메시지가 ENOSPC이면 `DEST_NO_SPACE` |
| `closeWrite` | `handle` | — | flush + close |
| `sha256` | `docUri` | hex | `openInputStream` + `MessageDigest`, 1 MiB 버퍼 |
| `rename` | `docUri, newName` | `{uri, name}` | `DocumentsContract.renameDocument`. 결과의 실제 이름(`DISPLAY_NAME` 조회)이 요청과 다르면 `FILE_WRITE_FAILED`(Dart 측에서 임시 파일을 삭제) |
| `delete` | `docUri` | — | `DocumentsContract.deleteDocument`, 없으면 무시 |
| `freeBytes` | `treeUri` | int | 트리 루트에 임시 파일 `.fdtmp-space-<랜덤>`을 만들고 `openFileDescriptor("w")` → `Os.fstatvfs(fd)` → `f_bavail * f_frsize` → 삭제 |

`SecurityException`은 `DEST_NO_PERMISSION`으로 바꿔서 돌려준다.

`SafDestStore`(Dart)는 위 채널로 `DestStore`를 구현한다. 경로를 해석할 때는 세그먼트마다 `childDocs`를 조회하고 캐시를 쓴다. `uniqueName`은 부모 디렉터리의 `childDocs` 이름 집합으로 판정한다.

---

## 10. 전송 계층 추상화 (2차 확장 지점)

```dart
abstract class Transport {
  Stream<Object> get incoming;      // String(텍스트 프레임) 또는 Uint8List(바이너리)
  void sendText(String s);
  void sendBinary(Uint8List b);
  Future<void> close([int code, String? reason]);
  Future<void> get done;
}
```

- 1차: `WsTransport(WebSocket)`가 서버와 클라이언트 모두에 쓰인다.
- `SecureSession`은 `Transport`만 알고, 핸드셰이크 이후 `Stream<Message>`(제어 메시지와 데이터 청크)와 `send(Message)`를 제공한다.
- 2차(**§18로 대체**, 경로는 `/v1/room/<roomId>?role=…`): `RelayTransport`(wss://<worker>/room/<roomId>)를 추가할 뿐 `SecureSession` 이후 계층은 바꾸지 않는다. 방 ID와 입장 인증은 2차 설계에서 다룬다(결정사항 D6). 프레임 최대 크기 1 MiB는 DO 한도 안에 든다.
- 3차: 역할을 반대로 해서 `Sender`(Android, `SafFileSource`)와 `Receiver`(Windows, `LocalDirDestStore`)를 재사용한다. 이를 위해 `FileSource` 추상화를 둔다.

```dart
abstract class FileSource {
  String get rootName;
  Future<ScanResult> scan();                        // 새 스냅샷. ScanResult{entries, files, dirs, bytes, excluded}
  Stream<Uint8List> openRead(int id);               // 256 KiB 청크. 마지막 scan() 스냅샷 기준
  Future<String> sha256(int id);
}
```

`LocalFileSource(root)`는 `scanner.dart`의 함수 `scanDirectory(root) → ScanResult`를 호출하는 얇은 래퍼다(스캔 로직은 scanner.dart에만 둔다).

---

## 11. 로그 구조

- 위치: `<logDir>/fd.log`. `logDir`은 앱이 `getApplicationSupportDirectory()/logs`를 만들어 `FdLog.init(Directory logDir, {FdLevel minLevel})`로 주입한다(fd_core는 Flutter에 의존하지 않음).
- 순환: `fd.log`가 5 MiB를 넘으면 `fd.log.4` 삭제 → `.3→.4` … `fd.log→fd.log.1`. 전체 최대 5개, 25 MiB.
- 형식: JSON Lines, UTF-8. `ts`는 UTC ISO-8601(`DateTime.now().toUtc().toIso8601String()`, `Z` 접미사).

```json
{"ts":"2026-11-16T14:41:05.123Z","lvl":"INFO","tag":"session","ev":"auth_ok","data":{"peer":"3fa2…9c","mode":"pair"}}
```

- `lvl`: `DEBUG|INFO|WARN|ERROR`. release 빌드의 최소 레벨은 INFO, debug 빌드는 DEBUG.
- `tag`: `app|server|client|session|crypto|scan|transfer|saf|net`.
- `ev`: snake_case 이벤트명. 필수 이벤트는 `app_start`, `server_listen{port,hosts}`, `qr_rotate`, `conn_open{remote}`, `hello`, `auth_ok{mode}`, `auth_fail{code}`, `share_selected{files,bytes}`(경로는 DEBUG), `transfer_begin{files,bytes}`, `file_fail{i,code}`, `transfer_end{result,ok,skipped,failed,ms}`, `conn_lost{reason}`, `error{code,msg}`.
- 마스킹: `data`의 키가 `token`, `key`, `priv`, `secret`이면 값을 `"***"`로 바꾼다. 공개키와 deviceId는 앞 4자 + `…` + 뒤 2자만 남긴다. 파일 경로는 DEBUG 레벨에서만 기록한다.
- UI: Windows W1 상단 [로그] → `explorer.exe <logs 폴더>`. 양쪽 [오류 보기] → E1(§16.1). Android "로그 공유"는 없앴다(결정 H6).
- 1차 보강 이벤트(§16): `crash{kind,type,msg,stack}`(ERROR), `native_crash{type,msg,stack}`(ERROR), `connect_try{mode,hosts}`, `connect_host_fail{host,cls}`(DEBUG), `connect_fail{mode,stage,code}`(WARN), `session_replace`. 이미 위 필수 이벤트에 있는 `conn_open`과 `hello`도 실제로 기록해야 한다(1차 Windows 로그에 없었음).

---

## 12. DB 스키마 (로컬 저장 데이터)

DB 엔진은 쓰지 않는다. 모두 `getApplicationSupportDirectory()` 아래 JSON 파일이고, 원자적으로 저장한다(`.tmp`에 쓴 뒤 rename). 비밀키만 secure storage에 둔다. 모든 시각 필드는 UTC ISO-8601(`Z`)이며, 아래 예시의 값은 형식만 보여 준다.

### 12.1 secure storage

| 키 | 값 |
|---|---|
| `fd.identity.x25519.private` | b64url(32B) |

### 12.2 Windows `trusted_devices.json`

```json
{
  "version": 1,
  "devices": [
    {
      "deviceId": "3fa2…(32 hex)",
      "name": "SM-S921N",
      "publicKey": "b64url 32B",
      "pairedAt": "2026-11-16T23:40:00+09:00",
      "lastSeenAt": "2026-11-16T23:41:05+09:00"
    }
  ]
}
```

### 12.3 Android `trusted_hosts.json`

```json
{
  "version": 1,
  "hosts": [
    {
      "deviceId": "…",
      "name": "DESKTOP-ABC",
      "publicKey": "b64url 32B",
      "hosts": ["192.168.0.12"],
      "port": 47823,
      "pairedAt": "…",
      "lastSeenAt": "…"
    }
  ]
}
```

- 정렬: `lastSeenAt` 내림차순.
- 키: `deviceId`(공개키에서 파생되므로 같은 공개키 = 같은 기기).

### 12.4 `settings.json`

- Windows: `{"version":1,"lastSharePath":"D:\\Photos\\2026"|null,"firewallBannerDismissed":false}`. 시작할 때 `lastSharePath`가 있고 존재하면 자동으로 다시 선택하고 스캔한다.
- Android: `{"version":1,"lastTreeUri":"content://…"|null,"lastTreeLabel":"내장 저장공간/Pictures"|null,"conflictPolicy":"copy"|"overwrite"}`. `conflictPolicy` 기본값은 `"copy"`이고, 키가 없으면 `"copy"`로 간주한다. 사용 전에 `hasPermission`으로 확인하고, 권한이 없으면 null로 초기화한다.

`version`이 모르는 값이면 파일을 `.bak`으로 옮기고 빈 상태로 시작한다(WARN 로그).

---

## 13. 플랫폼 설정

### 13.1 Android (`app/android`)

- `applicationId` / `namespace`: `com.folderdownload.app`, `minSdk 26`.
- `AndroidManifest.xml` 권한: `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CAMERA`, `WAKE_LOCK`.
- `android:usesCleartextTraffic`는 설정하지 않는다(dart:io 소켓은 Network Security Config의 적용을 받지 않음).
- 화면 방향: 세로 고정(`android:screenOrientation="portrait"`).
- 서명: `android/key.properties`(git 제외)가 있으면 release 서명, 없으면 debug 키로 서명한다.

### 13.2 Windows (`app/windows`)

- 창 제목 `FolderDownload`. 크기는 `windows/runner/main.cpp`에서 1000×680. 최소 크기 880×600은 `WM_GETMINMAXINFO`로 처리한다.
- 서버는 앱 시작과 함께 리슨하고 앱을 종료하면 닫는다.
- 전송 중에는 `WakelockPlus.enable()`로 절전을 막는다.

---

## 14. 배포, 빌드 구성

| 항목 | 명령 / 산출물 |
|---|---|
| 의존성 | `cd packages/fd_core && dart pub get`, `cd app && flutter pub get` |
| 코어 테스트 | `cd packages/fd_core && dart test` |
| 앱 테스트 | `cd app && flutter test` |
| 정적 분석 | `dart analyze packages/fd_core`, `cd app && flutter analyze` (경고 0) |
| Windows 실행 | `cd app && flutter run -d windows` |
| Windows 배포 | `flutter build windows --release` → `app/build/windows/x64/runner/Release/`를 `FolderDownload-win-x64-<ver>.zip`으로 압축 |
| Android 실행 | `cd app && flutter run -d <device>` |
| Android 배포 | `flutter build apk --release` → `app/build/app/outputs/flutter-apk/app-release.apk` |
| 버전 | `app/pubspec.yaml`의 `version: 0.1.0+1`. 프로토콜 버전은 별도 상수 `kProtocolVersion = 1` |

`.gitignore`: `build/`, `.dart_tool/`, `android/key.properties`, `*.jks`.

---

## 15. 2차·3차 확장 지점 요약

| 단계 | 바뀌는 곳 | 바뀌지 않는 곳 |
|---|---|---|
| 2차 | **§18로 대체됨.** (옛 계획: 방 ID = 공개키 결합 HKDF + 서명 챌린지 → 결정 J1에 따라 공유 비밀 방 ID로 변경) | `SecureSession`, 메시지, `Sender`/`Receiver`, 저장소 |
| 3차 | **출시 전 확장(§17)으로 앞당겨 구현한다.** Android `SafTreeSource`/`SafFilesSource`(폴더 또는 파일 선택), Windows `LocalDirDestStore` + 받는 위치 UI, 방향 협상 메시지 `send_offer` 추가 | 프레임, 암호, 매니페스트/파일 메시지 |


---

## 16. 1차 보강: 오류 보고와 후속 개선 (결정 H1~H7)

### 16.1 오류 보기 화면 E1과 보고서

- 진입: §4, §4.1. 화면 배치와 문구는 디자인 §4 E1.
- 보고서 생성 함수(순수 Dart, Flutter 위젯 의존 없음, 테스트 대상). 위치 `app/lib/common/error_report.dart`:
  `String buildErrorReport({required ReportEnv env, required List<String> logLines, RedactContext ctx = const RedactContext()})`
  - `ReportEnv`: `appVersion`(예: `0.1.0+1`), `buildMode`(`debug|release|profile`), `os`(예: `Android 16`, `Windows 10.0.19045`), `deviceModel`(Android만, 예: `Xiaomi 2412DPC0AG`. Windows는 null), `generatedAt`(UTC).
  - `logLines`: 로그 파일(`fd.log`, 50줄이 안 되면 `fd.log.1`까지)의 마지막 줄들. 앱이 읽어서 넘긴다.
  - 형식(평문, UTF-8):

```
FolderDownload 오류 보고
앱: 0.1.0+1 (release)
OS: Android 16 · Xiaomi 2412DPC0AG
생성: 2026-11-18T12:00:00.000Z

[최근 오류]
2026-11-18T11:58:01.000Z ERROR crash StateError: FD test error
  #0 ...
(없으면 "없음")

[최근 로그 50줄]
{"ts":...}
...
```

  - [최근 오류]: 로그 줄 중 `lvl`이 `ERROR`이거나 `ev`가 `crash`, `native_crash`, `connect_fail`, `auth_fail`, `conn_lost`, `error`, `file_fail`인 줄의 최근 10개(오래된 것이 위, 새것이 아래). 각 줄은 `ts lvl ev 요약`이고, 스택이 있으면 다음 줄들에 두 칸 들여 최대 20줄.
  - [최근 로그 50줄]: 로그 마지막 50줄 원문(JSON Lines). JSON이 아닌 줄도 그대로 넣는다.
  - 전체 길이 상한 60,000자. 넘으면 [최근 로그]의 앞부분부터 줄인다.
  - 마지막에 보고서 전체에 `redactForReport`를 한 번 적용한다.
- 가림 함수 `String redactForReport(String text, {RedactContext ctx = const RedactContext()})` (결정 H4):
  - IPv4 `a.b.c.d` → `a.b.x.x`. `127.0.0.1`과 `0.0.0.0`은 그대로.
  - 이름: `RedactContext.pcNames`(Windows의 `Platform.localHostname`, Android 신뢰 호스트 이름들)와 `RedactContext.deviceNames`(Windows 신뢰 기기 이름들, Android 자기 기기 이름)를 받는다. 또한 로그 JSON의 `name`, `deviceName` 키 값도 이름으로 본다. 처음 나온 순서대로 PC 이름은 `PC-1`, `PC-2`…, 기기 이름은 `기기-1`, `기기-2`…로 바꾼다. 같은 이름은 같은 별칭. 대소문자까지 같은 부분만 바꾼다.
  - 경로: Windows 경로(`C:\…\name`, `\\server\share\…`), POSIX 경로(`/storage/…`, `/sdcard/…`, `/data/…`, `/home/…`, `/Users/…`), `content://…` URI → `…/<마지막 이름>`. URI는 퍼센트 인코딩을 풀고 마지막 `/` 또는 `:` 뒤의 이름만 남긴다. JSON 문자열 안의 이스케이프된 역슬래시(`\\`)도 경로로 처리한다.
  - 기존 마스킹(`***`, 축약 deviceId)은 그대로 둔다.
- 복사: 오른쪽 위 [복사] → `Clipboard.setData(ClipboardData(text: report))` → 스낵바 "복사했습니다". 복사 내용은 화면에 보이는 보고서와 같은 문자열이다.
- 받는 곳: `supportEmail`이 비어 있지 않을 때만 안내 카드에 "받는 곳: <주소>"를 선택 가능한 글자로 보인다. 메일 앱을 여는 버튼이나 mailto 호출은 없다(결정 H2). 사용자는 [복사]한 보고서를 본인 메일로 직접 보낸다.
- 네트워크: 이 화면과 보고서 생성은 어떤 네트워크 요청도 하지 않는다.
- 의존성: 이 기능에는 새 패키지가 필요 없다. `url_launcher`와 `AndroidManifest.xml`의 mailto `<queries>`는 다른 곳에서 쓰지 않으면 제거한다. `share_plus`도 쓰지 않으면 제거한다.
- `app/lib/common/support_config.dart`:

```dart
/// 오류 보고 이메일. 사용자가 알려 줄 때까지 빈 값(결정 H3).
const String supportEmail = '';
```

### 16.2 예상하지 못한 오류 기록

- `main()`에서 로그 초기화 직후 `installCrashCapture()`를 호출한다. 위치 `app/lib/common/crash_capture.dart`.
  - `FlutterError.onError`: `crash{kind:'flutter',type,msg,stack}` ERROR를 남기고, debug에서는 `FlutterError.presentError`도 호출.
  - `PlatformDispatcher.instance.onError`: `kind:'platform'`으로 남기고 `true`를 반환.
  - `stack`은 최대 4,000자. 같은 `type+msg`가 1초 안에 반복되면 한 번만 남긴다.
  - 두 경우 모두 `logs/last_crash.flag`를 만든다(내용: UTC 시각).
- Android 네이티브(`CrashRecorder.kt`, `MainActivity.onCreate`에서 한 번 설치):
  - `Thread.setDefaultUncaughtExceptionHandler`를 감싸서 `<getApplicationSupportDirectory()와 같은 폴더>/logs/native_crash.txt`에 `ts`, 스레드 이름, 예외 클래스, 메시지, 스택(최대 8,000자)을 쓰고 원래 처리기를 호출한다. 파일 쓰기 실패는 무시한다. 실제 폴더(`filesDir` 등)는 구현 시 path_provider 결과와 같은지 확인한다.
- 다음 실행 시 `CrashCapture.consumePrevious()`(양쪽 공통):
  - `native_crash.txt`가 있으면 내용을 `native_crash{type,msg,stack}` ERROR 이벤트로 로그에 옮기고 파일을 지운다.
  - `native_crash.txt` 또는 `last_crash.flag`가 있었으면 `hadCrashLastRun = true`. flag 파일은 지운다.
  - Android A1과 Windows W1은 `hadCrashLastRun`이면 상단에 InfoBanner(warning) "지난번에 앱이 비정상 종료되었습니다." + [오류 보기] + [닫기]. 닫거나 E1을 열면 이번 실행 동안 숨긴다.
- 개발자 항목(debug 빌드, `kDebugMode`일 때만): A7 아래 섹션 "개발자" — [Dart 오류 발생](잡지 않는 `Future.error(StateError('FD test error'))`, 앱은 계속 동작) / [네이티브 크래시 발생](MethodChannel `fd/debug`의 `crash` → Kotlin이 메인 스레드에서 `RuntimeException("FD test native crash")`를 던짐). Windows는 W1 상단 [⋯] 메뉴에 debug 빌드에서만 [Dart 오류 발생]. release 빌드에는 이 항목이 보이지 않고, Kotlin 채널도 `BuildConfig.DEBUG`일 때만 등록한다.

### 16.3 신뢰 기기 재연결 보강 (관찰 1)

관찰: 검증 3회차에 신뢰 기기 [다시 시도]가 한 번 `NET_UNREACHABLE`로 실패했고, 같은 상태에서 QR 페어링은 성공했다. Windows 로그에는 그 시도가 남지 않았다(`conn_open`, `hello`를 기록하지 않아 원인을 알 수 없음). 현재 `_connect`는 `FdError`가 아닌 모든 예외와 10초 타임아웃을 `NET_UNREACHABLE`로 바꾼다.

요구 사항:
1. **원인 진단을 먼저 한다.** 구현 담당은 resume 경로(`connectHost` → `_connect` → `connectToHost` → `SecureSession.connect` → `auth resume` → 서버 판정)를 읽고, 원인 후보와 판단 근거를 `docs/보완_4차.md`에 적는다. 후보 예: 저장된 `hosts`가 오래됨, 서버가 이전 세션을 정리하기 전에 재접속, 예외 변환이 실제 원인(인증 거부, 핸드셰이크 실패, 타임아웃)을 가림.
2. **단계별 기록**: Android는 `connect_try{mode,hosts}`, 호스트별 실패 `connect_host_fail{host,cls}`(cls: `refused|timeout|unreachable|other`, DEBUG), 최종 실패 `connect_fail{mode,stage,code}`(stage: `socket|handshake|auth|timeout`, WARN). Windows는 `conn_open{remote}`, `hello`, 인증 거부 `auth_fail{code}`(이미 있음), 같은 기기 세션 교체 `session_replace`.
3. **오류 코드 보존**: 서버가 보낸 `error` 메시지나 close code(§5.2 매핑)가 있으면 그 코드를 쓴다. 소켓 단계에서 모든 후보가 실패한 경우에만 §7.6 판정(`NET_*`)을 쓴다. 그 밖의 핸드셰이크·타임아웃 실패는 사용자 문구는 `NET_UNREACHABLE`로 두되 로그 `stage`로 구분한다.
4. **resume 재시도**: resume 모드에서 stage가 `socket` 또는 `handshake`로 실패하면 1초 뒤 한 번 자동 재시도한다(화면은 A3 연결 중 유지). 처음 시도부터 전체 15초를 넘지 않는다. 인증 거부(`AUTH_*`, `SESSION_BUSY`)는 재시도하지 않는다.
5. **hosts 갱신**: `auth_ok` 때 실제로 연결된 IP를 맨 앞에 두고 `auth_ok.hosts`를 이어 최대 4개로 저장한다(현재 규칙 유지 확인).
6. 서버는 같은 deviceId의 새 resume 인증을 받으면 §6.7대로 옛 세션을 4005로 닫고 교체한다. 옛 세션이 감시 시간(15초) 안이라 남아 있어도 resume이 거부되면 안 된다.

### 16.4 W1 상태 즉시 갱신 (관찰 2)

관찰: 폰은 곧 "연결됨"이었으나 W1 상단 갱신이 한 번 약 40초 늦었다.

요구 사항: 서버 컨트롤러 상태가 바뀌면 바로 `notifyListeners()`가 호출되어 W1이 다시 그려져야 한다. `auth_ok`를 보낸 직후 `connected`와 기기명으로, `bye`/4000/감시 만료 직후 `listening`(또는 배너)으로 바꾼다. 상태 변경이 다른 비동기 작업(예: 폴더 스캔, share_info 전송, 신뢰 목록 저장) 뒤로 밀리지 않아야 한다. 원인 진단을 `docs/보완_4차.md`에 적는다. 위젯 테스트에서 상태 변경 후 `pump()` 한 번 안에 W1 문구가 바뀌어야 한다.

### 16.5 기억된 저장 위치 여유 공간 (관찰 3)

관찰: 기억된 저장 위치로 A4에 들어오면 여유 공간이 `-`였다. 다시 고르면 정상이었다.

요구 사항: 앱 시작 시와 A4 진입(연결 성공) 시, 기억된 `lastTreeUri`의 권한이 유효하면 `refreshFreeSpace()`를 호출하고 값이 오면 `notifyListeners()`로 화면을 갱신한다. `SafChannel.freeBytes`가 실패한다면 원인을 `docs/보완_4차.md`에 적고 Kotlin에서 tree URI → 문서 ID → 볼륨(`primary` 등) → `StatFs` 경로로 계산한다. 그래도 알 수 없을 때만 `-` 대신 "알 수 없음"을 표시한다.

### 16.6 검증 4회차 후속 (보완 5차)

- **Windows 단일 실행**: 이미 실행 중이면 두 번째 실행은 기존 창을 앞으로 가져오고 바로 종료한다(이름 있는 뮤텍스). `app_start` 로그에 `pid`를 넣는다.
- **W1 다시 그리기**: 창이 가려지거나 최소화되었다가 돌아와도 W1은 현재 상태를 바로 보여 준다. 컨트롤러 변경과 카운트다운마다 화면이 갱신되어야 한다(앱 수명 상태가 `hidden`/`paused`여도 다음 `resumed`에서 즉시 반영). 수명 상태 변화는 `ui_lifecycle{state}` INFO로 기록한다.
- **Android 신뢰 PC 목록**: 앱 시작 시 `trusted_hosts.json`을 읽어 A1에 표시한다. 네트워크 상태와 무관하다. 읽기 실패는 `trusted_load_failed` WARN, 잘못된 항목은 `trusted_entry_skipped` WARN.
- **SAF 선택 창 중 연결**: 일부 기기(HyperOS 등)는 백그라운드로 간 앱의 TCP 소켓을 OS가 끊는다. 포그라운드 서비스는 쓰지 않는다(C6). 대신 선택 창이 열려 있는 동안 끊겨도 A4를 유지하고, 앱으로 돌아오면 신뢰 기기 정보로 QR 없이 자동 재연결(resume)한다. 재연결에 실패하면 A3 실패로 간다.
- **W1 끊김 표시**: 전송 중 끊기면 상단은 §0.1 ⑫대로 "대기 중"으로 돌아가고, 전송 카드는 제목 "전송 실패"와 `CONN_LOST` 문구 배너를 보인다(상단과 다른 연결 상태 문구를 쓰지 않는다).

---

## 17. 출시 전 확장: 파일 선택 보내기(PC → 휴대폰)와 휴대폰 → PC 보내기 (결정 I1~I14)

이 절은 §1~§16에 기능을 더한다. 설계 검토(2026-11-20) 반영 규칙은 §17.11, 송수신 엔진 API는 §17.12에 있다. 이 절과 앞 절이 다르면 이 절을 따른다. 화면 배치와 문구는 디자인 §7이 기준이다.

### 17.1 용어와 역할

| 용어 | 뜻 |
|---|---|
| 정방향(F) | PC → 휴대폰. 1차의 기존 흐름. Windows = 송신 측(`Sender`), Android = 수신 측(`Receiver`) |
| 역방향(R) | 휴대폰 → PC. Android = 송신 측(`Sender`), Windows = 수신 측(`Receiver`) |
| 공유 종류 `kind` | `folder`(폴더 1개와 그 아래 전체) 또는 `files`(사용자가 고른 파일들, 하위 폴더 없음) |

- WebSocket 서버와 클라이언트(Windows가 리슨, Android가 접속), 핸드셰이크, 인증, 감시(§5.2, §6)는 바뀌지 않는다. 바뀌는 것은 전송 역할뿐이다.
- 한 세션에서는 방향과 무관하게 **동시에 전송 1개**만 진행한다. 전송 중에는 양쪽 모두 보낼 항목 선택과 받는 위치 변경을 잠근다.
- 양쪽은 연결된 동안 항상 `Sender` 하나를 세션에 묶어 둔다(Windows: 1차와 같음. Android: §17.5). `Receiver`는 전송 1회마다 새로 만든다. `Sender._onMessage`는 수신 측용 메시지가 아닌 것을 지금처럼 무시하므로, 같은 세션에 `Sender`와 `Receiver`가 함께 구독해도 된다.

### 17.2 프로토콜 변경 (`kProtocolVersion = 1` 유지, 결정 I3)

**(1) 메시지 방향을 역할로 읽는다.** §5.4 표의 공유·전송 메시지는 W/A가 아니라 송신 측(S)·수신 측(R)으로 읽는다.

| 방향 | 메시지 |
|---|---|
| S → R | `manifest_page`, `file_hash`, `file_start`, 데이터 청크, `file_end`, `file_error`, `transfer_cancelled`, `error`(`SHARE_NONE`, `SHARE_CHANGED`, 그리고 Android 송신 측의 `OFFER_EXPIRED`만, §17.11-1) |
| R → S | `manifest_req`, `transfer_begin`, `file_hash_req`, `file_req`, `ack`, `progress`, `transfer_end`, `transfer_cancel` |
| W → A만 | `hello_ack`, `hello_err`, `auth_ok`, `share_info`, `error`(인증 코드, `SESSION_BUSY`, `AUTH_REVOKED`, `PROTO_BAD_FRAME`, `RECV_BUSY`, `RECV_DIR_UNAVAILABLE`) |
| A → W만 | `hello`, `auth`, `send_offer`, `cancel_req` |
| 양방향 | `ping`, `pong`, `bye` |

- §5.4의 "`error`는 W→A만 보낸다"는 규칙을 바꾼다. 역방향에서 Android `Sender`는 `error SHARE_NONE`/`SHARE_CHANGED`를 보낼 수 있다. Windows는 A→W `error`를 받아도 세션을 닫지 않고, 진행 중인 `Receiver`에 넘긴다(§17.6). `Receiver`가 없으면 무시하고 WARN 로그 `unexpected_error{code}`를 남긴다.
- 받은 쪽이 자기 역할과 맞지 않는 S→R/R→S 메시지를 받으면(예: Windows가 정방향 중에 `manifest_page`를 받음) 무시하고 DEBUG 로그만 남긴다. `PROTO_BAD_FRAME`으로 닫지 않는다. 알 수 없는 `type`은 지금처럼 `PROTO_BAD_FRAME`이다.

**(2) `share_info`에 `kind` 추가.**

| 필드 | 타입 | 규칙 |
|---|---|---|
| `kind` | `"folder"\|"files"` | 없으면 `"folder"`로 읽는다. `kind == "files"`이면 `name`은 `null`, `dirs`는 0 |

**(3) `manifest_page`에 `kind` 추가와 엔트리 규칙.** `manifest_page`에 `kind:"folder"|"files"` 필드를 더한다(없으면 `folder`). 수신 측은 루트 처리(`ensureRoot` 또는 `useBaseAsRoot`)를 생성자의 `shareInfo.kind`가 아니라 **첫 `manifest_page`의 `kind`** 로 정한다. 송신 측은 매니페스트를 만든 스냅샷의 종류를 넣는다. kind = files에서는 모든 엔트리가 `d:false`이고, `p`는 `/`가 없는 한 세그먼트 이름이다. 순서는 이름순(§7.1의 비교 규칙). 이름이 겹치는 경우는 송신 측이 §17.3/§17.5 규칙으로 먼저 바꿔서 보낸다.

**(4) 새 메시지.**

| type | 방향 | 필드 | 설명 |
|---|---|---|---|
| `send_offer` | A→W | `shareId:string`, `kind`, `name:string\|null`, `files:int`, `dirs:int`, `bytes:int`, `excluded:int` | Android가 [보내기]를 누르면 보냄. 필드는 Android `Sender.shareInfo`의 값(`share_info`와 같은 의미). Windows는 수락하면 **별도 응답 없이** 수신을 시작해 `manifest_req`를 보낸다. 거절하면 `error{code: RECV_BUSY \| RECV_DIR_UNAVAILABLE}`(세션 유지) |
| `cancel_req` | A→W | — | 역방향 전송 중 Android 사용자가 취소함. Windows `Receiver.cancel()`을 호출하고 이후는 §7.4.3과 같다. 역방향 전송 중이 아니면 무시 |

**(5) `transfer_end`에 실패 목록 추가(결정 I12, 양방향 공통).**

| 필드 | 타입 | 규칙 |
|---|---|---|
| `failures` | `[{p:string, code:string}]`, 선택 | 실패한 항목의 상대경로와 오류 코드. 처리 순서대로 **최대 50개**. 실패가 없으면 생략하거나 빈 배열. `failed`가 목록 길이보다 크면 받는 쪽 화면은 "외 n개"를 붙인다 |

`Receiver._sendEnd`가 `_failures`의 앞 50개를 넣는다. 정방향에서 Windows는 이 목록으로 W1 [실패 목록]을 채운다(지금은 빈 목록).

**(6) 정방향 영향.** 정방향 흐름(§5.6)은 `kind`와 `failures`가 더해지는 것 말고는 바뀌지 않는다.

### 17.3 Windows 파일 선택 보내기 (정방향, kind = files)

**`LocalFilesSource`** (`packages/fd_core/lib/src/transfer/local_files_source.dart`, `FileSource` 구현):

```dart
enum ShareKind { folder, files }          // protocol/messages.dart. 와이어 문자열은 이름 그대로

abstract class FileSource {                // 기존 인터페이스에 kind 추가
  ShareKind get kind;                       // LocalFileSource → folder
  String get rootName;                      // kind == files 이면 ''(쓰지 않음)
  Future<ScanResult> scan();
  Stream<Uint8List> openRead(int id);
  Future<String> sha256(int id);
}

class LocalFilesSource implements FileSource {
  LocalFilesSource(List<String> absolutePaths);
}
```

- `scan()`:
  1. 각 경로에 대해 `FileSystemEntity.typeSync(path, followLinks: false)`를 본다. 일반 파일이 아니면(없음, 디렉터리, 링크) 제외하고 `excluded += 1`, WARN `share_item_excluded{reason}`.
  2. 이름 = `p.basename(path)`를 NFC로 정규화. `validateRelPath(이름)`이 거짓이면 제외.
  3. 직접 고른 파일에는 `Thumbs.db`·`desktop.ini` 제외 규칙을 적용하지 않는다(결정 I5).
  4. 이름순 정렬(§7.1 비교 규칙) 뒤, 이름이 겹치면(NFC 후 대소문자 무시) 두 번째부터 `numberedName(이름, n)`(§7.4.2 규칙, n = 1, 2, …)으로 바꾼다.
  5. `i`는 정렬 순서대로 1부터. `s`는 그 시점의 파일 크기. `ScanResult{entries, files: 개수, dirs: 0, bytes: 합계, excluded}`.
- `openRead`/`sha256`은 `LocalFileSource`와 같은 동작(260자 이상이면 `windowsLongPath`). 공용 코드는 함수로 빼서 두 클래스가 같이 쓴다.
- `Sender.shareInfo`는 `kind: source.kind`를 넣고, `kind == files`이면 `name: null`.
- 스캔은 파일 수가 적으므로 `Isolate.run` 없이 실행해도 된다.

**ServerController.**
- `selectFiles(List<String> paths)`: 빈 목록이면 아무것도 하지 않는다. 아니면 `sender.setSource(LocalFilesSource(paths))`(→ 스캔 → `share_info` 전파). `settings.lastSharePath = null`로 저장한다(파일 선택은 기억하지 않음, 결정 I5).
- 기존 `selectFolder`는 그대로. 둘 중 마지막에 고른 것이 현재 공유다.
- 잠금 조건: §4.1 [폴더 선택]과 같음(전송 중이 아니고 스캔 중이 아닐 때).
- 파일 선택 창: `FilePicker.platform.pickFiles(allowMultiple: true, lockParentWindow: true)`. 취소하면 변화 없음. 결과의 `path`가 null인 항목은 버린다.

**Android 수신(kind = files).**
- `Receiver`는 `shareInfo.kind == files`이면 `destStore.ensureRoot(...)` 대신 **`destStore.useBaseAsRoot()`** 를 호출한다. 이후 엔트리의 대상 경로는 저장 위치 바로 아래의 이름이다. 충돌 처리, 동일 파일 건너뛰기, 임시 파일, 해시 재시도는 §7.4와 같다.
- `DestStore`에 메서드 추가(§9.2):

```dart
Future<void> useBaseAsRoot();   // 루트 폴더를 만들지 않고 저장소 기준 위치(SAF: treeUri, Local: rootPath)를 루트로 쓴다
```

  - `SafDestStore.useBaseAsRoot()`: `_rootUri = treeUri; _dirUris[''] = treeUri`. 남은 임시 파일 정리(§7.4.2)도 이 위치에 적용된다.
  - `LocalDirDestStore.useBaseAsRoot()`: `_base = rootPath`. `rootPath`가 없으면 만든다.
- 정방향 `manifest_req`에 대한 재스캔 규칙(§7.1)은 kind = files에도 똑같이 적용된다(매번 다시 `stat`).

### 17.4 Windows 받는 위치 (결정 I7)

- `settings.json`(Windows)에 `"receiveDir": null | "<절대경로>"`를 더한다. `null`이면 기본값 `<USERPROFILE>\Downloads\FolderDownload`(`Platform.environment['USERPROFILE']`). `USERPROFILE`이 없으면 `getApplicationSupportDirectory()/received`.
- `ServerController.receiveDir`(getter, 실제 경로), `setReceiveDir(String path)`(저장 후 `notifyListeners`), `openReceiveDir()`(폴더가 없으면 만든 뒤 `explorer.exe <경로>`).
- 받을 때 폴더가 없으면 `Directory.create(recursive: true)`. 만들 수 없거나 쓰기 테스트(`.fdtmp-probe-<hex6>` 파일 생성 후 삭제)에 실패하면 `RECV_DIR_UNAVAILABLE`.
- [변경]: `FilePicker.platform.getDirectoryPath(lockParentWindow: true)`. 고른 폴더에 쓰기 테스트를 바로 하고, 실패하면 저장하지 않고 InfoBanner(error) "이 폴더에는 저장할 수 없습니다. 다른 폴더를 고르세요."를 10초 보인다. 받을 때도 같은 검사를 다시 한다(그사이 드라이브가 빠질 수 있음).
- 변경 잠금: 전송 중(방향 무관)에만 [변경] 비활성. 정방향 공유 폴더가 스캔 중인지는 상관없다.

### 17.5 Android 보낼 항목 선택과 스캔 (결정 I9, I10)

**SAF 채널 추가 메서드(`fd/saf`, §9.3과 같은 규칙: IO 디스패처, 오류는 `PlatformException(code = FdErrorCode 이름)`).**

| 메서드 | 인자 | 반환 | 구현 |
|---|---|---|---|
| `pickSourceTree` | — | `{uri, label}` 또는 null | `ACTION_OPEN_DOCUMENT_TREE`. **`takePersistableUriPermission`을 호출하지 않는다.** label 규칙은 `pickTree`와 같다 |
| `pickFiles` | — | `[{uri, name, size}]` 또는 null(취소) | `ACTION_OPEN_DOCUMENT`, `CATEGORY_OPENABLE`, type `*/*`, `EXTRA_ALLOW_MULTIPLE = true`. 결과는 `clipData`(여러 개) 또는 `data`(1개). 이름과 크기는 `OpenableColumns.DISPLAY_NAME`/`SIZE`. 크기를 모르면 `-1` |
| `queryDoc` | `docUri` | `{name, size}` 또는 null | 문서가 없거나 권한이 없으면 null. 크기를 모르면 `-1` |
| `openRead` | `docUri` | `handle:int` | `openInputStream(uri)`를 읽기 핸들 맵에 보관. 실패하면 `FILE_READ_FAILED` |
| `read` | `handle, max:int` | `bytes`(Uint8List). 빈 배열 = 파일 끝 | 최대 `max` 바이트를 읽는다(Dart는 262,144를 넘김). `IOException` → `FILE_READ_FAILED` |
| `closeRead` | `handle` | — | close. 없는 핸들은 무시 |

- 폴더 안 목록은 기존 `childDocs`(트리 루트에는 `treeUri`를 넘기는 기존 방식), 해시는 기존 `sha256(docUri)`를 쓴다.
- `SecurityException`은 위 메서드에서 `FILE_READ_FAILED`로 바꾼다(보낼 때는 `DEST_*`가 아님).

**`app/lib/android/saf_file_source.dart`** (둘 다 `FileSource` 구현):

```dart
class SafTreeSource implements FileSource {     // kind = folder
  SafTreeSource({required String treeUri, required String label});
}
class SafFilesSource implements FileSource {    // kind = files
  SafFilesSource(List<PickedDoc> docs);          // PickedDoc{uri, name, size}
}
```

- `SafTreeSource.rootName`: `label`의 마지막 `/` 뒤 문자열(`내장 저장공간/DCIM/Camera` → `Camera`). §7.3 세그먼트 규칙에 맞지 않는 문자는 `_`로 바꾸고, 비면 `Phone_Folder`.
- `SafTreeSource.scan()`: 트리 루트부터 `childDocs`로 전위 DFS. 순서·루트 제외·경로 길이 규칙은 §7.1과 같다. 제외: 이름이 `Thumbs.db`/`desktop.ini`(대소문자 무시)이거나, `validateRelPath`가 거짓(금지 문자 `\ : * ? " < > |`, 제어문자 등. 결정 I10)이거나, 상대경로가 1024바이트를 넘는 항목. 디렉터리를 제외하면 자손 전체를 건너뛰고 `excluded += 1`. 하위 폴더 목록을 읽지 못하면 건너뛰고 `excluded += 1`, WARN. 내부에 `Map<int id, String docUri>`를 둔다. 이름은 NFC로 정규화한다.
- `SafFilesSource.scan()`: 각 문서를 `queryDoc`으로 다시 확인한다. null이거나 크기가 `-1`이면 제외. 이름 NFC → `validateRelPath` 거짓이면 제외 → 이름순 정렬 → 겹치는 이름은 §17.3과 같이 `numberedName`. `dirs = 0`.
- `openRead(id)`: `SafChannel.openRead` → `read(handle, 262144)`를 빈 배열이 올 때까지 반복해 그대로 내보낸다 → `finally`에서 `closeRead`. 크기 불일치 판정은 `Sender`가 이미 한다(§7.2 `FILE_CHANGED`).
- `sha256(id)`: `SafChannel.sha256(docUri)`.
- 스캔은 수천 개 폴더에서도 UI를 막지 않도록 `await`로 나눠 진행한다(채널 호출이 비동기이므로 별도 Isolate는 쓰지 않음).

**`Sender` 변경(fd_core).**
- 생성자 인자 `announceShareInfo`(기본 `true`)를 추가한다. `false`이면 `_emit()`이 `share_info`를 **세션으로 보내지 않고** 콜백(`onShareInfo`, `onChanged`)만 호출한다. Android는 `false`로 만든다(Windows는 Android에 `share_info`를 보내지만, Android는 Windows에 `share_info`를 보내지 않는다. §17.2 표).

**ClientController(Android) 추가 상태와 메서드.**
- `Sender sender = Sender(announceShareInfo: false, onChanged: notifyListeners)`. `auth_ok` 처리 직후 `sender.bind(session)`, 세션이 닫히면 `sender.unbind()`. 보낼 항목(소스)은 컨트롤러에 남아 재연결 뒤에도 유지된다(§16.6 SAF 선택 창 중 재연결과 같은 원칙).
- `pickSendFolder()`: `pickSourceTree` → null이면 변화 없음 → `sender.setSource(SafTreeSource(...))`(스캔).
- `pickSendFiles()`: `pickFiles` → null 또는 빈 목록이면 변화 없음 → `sender.setSource(SafFilesSource(...))`.
- 선택 창이 열린 동안 연결이 끊겨도 A4를 유지하고 돌아오면 자동 재연결한다(§16.6). 선택 결과는 재연결과 무관하게 반영한다.
- `send()`, `cancelSend()`: §17.6.

### 17.6 휴대폰 → PC 전송 흐름 (역방향)

```
A (Sender)                                   W (Receiver)
|-- send_offer{shareId,kind,name,…} -------->|  수락 검사(아래)
|                                            |  거절 → error{RECV_*}, 세션 유지
|<------------------------ manifest_req -----|  (= 수락) 상태 transferring(R)
|  Android Sender 재스캔(§7.1 규칙)            |
|-- manifest_page × N ---------------------->|
|<------------------------ transfer_begin ---|
|  각 엔트리 (§7.4와 같은 절차, 역할만 반대)    |
|<------------------- file_hash_req / file_req
|-- file_hash / file_start, 청크…, file_end ->|
|<------------------------------- ack -------|
|<-------------------- progress (500 ms) ----|
|<---------- transfer_end{…, failures} ------|  상태 connected
```

**Android 쪽(`send()`).**
1. 활성 조건: 연결 상태 `connected`, `sender.state == ready`, 전송 중 아님. (파일 0개인 빈 폴더도 보낼 수 있다. 받는 쪽은 폴더만 만든다.)
2. `state = transferring`, `direction = phoneToPc`, `progress = null`, `WakelockPlus.enable()`. `send_offer(sender.shareInfo의 값)`을 보낸다. 로그 `send_offer{kind,files,bytes}`.
3. 보내기 전에 `sender.openOffer()`를 호출한다(§17.11-1). 10초 안에 `manifest_req`(→ `Sender.onManifestRequested` 콜백) 또는 `error`가 오지 않으면 → `sender.closeOffer()` → 결과 `failed(RECV_NO_RESPONSE)`, A6. 세션은 유지한다. 그 뒤 늦게 온 `manifest_req`는 `Sender`가 `error OFFER_EXPIRED`로 거절한다.
4. `error RECV_BUSY`/`RECV_DIR_UNAVAILABLE`을 받으면 → `sender.closeOffer()` → 상태 `connected`로 되돌리고 A4에 남아 스낵바로 해당 문구를 보인다. A5는 `manifest_req`를 받은 뒤에 push한다. 그 전에는 [보내기] 버튼 안에 작은 스피너를 보인다.
5. 진행 중: Windows가 보내는 `progress`로 A5를 갱신한다(기존 `ProgressMsg` 처리). 측정 전에는 `계산 중…`.
6. `transfer_end`를 받으면 → `sender.closeOffer()` → `TransferResult{outcome: result(취소 요청 중이어도 받은 `result`를 그대로 따른다), ok, skipped, failed, totalBytes: 마지막 `progress.totalBytes`(없으면 offer.bytes), duration: send() 시작부터, failures: 메시지의 failures, code}` → 상태 `connected` → A6. 로그 `transfer_end{dir:"phone_to_pc",…}`.
7. 세션이 닫히면(`CONN_LOST` 등): A5에 들어간 뒤라면 → `failed(code)` → A6(세션이 없으므로 [완료]는 A1). 아직 A4에서 수락을 기다리던 중이면(A5 전) → §4.1 "A4 연결 끊김" 규칙대로 A3(실패, 코드). 어느 경우든 `Sender`는 기존 `unbind` 동작으로 읽기를 멈추고 offer는 닫힌다.
8. `cancelSend()`: A5 [취소] → 확인 → `cancel_req`를 보내고 "취소 중…" 표시. 역방향 취소의 시간 제한은 **이 10초 하나뿐**이다. 10초 안에 `transfer_end`가 오지 않으면 `bye`로 세션을 닫고 결과 `cancelled`로 A6. `finally`에서 `WakelockPlus.disable()`.

**Windows 쪽(`ServerController`).**
1. `send_offer` 수락 검사(순서대로):
   - 상태가 `connected`가 아니거나(전송 중 등) 이미 `Receiver`가 있으면 → `error RECV_BUSY`. 정방향 공유 폴더가 스캔 중인지는 상관없다.
   - 받는 위치 준비(§17.4) 실패 → `error RECV_DIR_UNAVAILABLE`.
   - `kind`가 `folder`/`files`가 아니면 → `error PROTO_BAD_FRAME` + close 4002. `kind == folder`인데 `name`이 null이면 `Phone_Folder`로 본다.
   - 거절할 때마다 로그 `send_reject{code}`.
2. 수락: `state = transferring`, `direction = phoneToPc`, `progress = null`, `lastResult = null`, `notifyListeners()`(상태 변경을 다른 비동기 작업 뒤로 미루지 않는다. §16.4), `WakelockPlus.enable()`. 로그 `recv_begin{kind,files,bytes}`.
3. `Receiver(session, destStore: LocalDirDestStore(receiveDir), conflictPolicy: ConflictPolicy.copy, shareInfo: offer를 ShareInfoMsg로 바꾼 값, onProgress: W1 갱신)`을 만들어 `run()`. 결정 I8에 따라 Windows는 항상 `copy`다.
   - kind = folder: 루트 이름 = `windowsSafeName(offer.name)`(§17.11-7). `ensureRoot`(§7.4.1 3번과 같은 규칙).
   - 이 `Receiver`는 `cancelGraceCloses: false`로 만든다(§17.11-2): 취소 뒤 5초 안에 `transfer_cancelled`가 오지 않아도 Windows는 `bye`로 닫지 않는다.
   - 이 동안 Windows 정방향 `Sender`는 `blocked = true`다(§17.11-1).
   - kind = files: `useBaseAsRoot()`.
4. `run()`이 끝나면: `lastResult = 결과`. 세션이 살아 있는데 `Receiver`가 `transfer_end`를 보내지 않은 경우(`transfer_begin` 전에 끝남)에는 `transfer_end`를 보낸다: 매니페스트 단계에서 취소됐으면 `{result:"cancelled", ok:0, skipped:0, failed:0}`, 그 밖(`SHARE_NONE`, `OFFER_EXPIRED` 등)은 `{result:"failed", ok:0, skipped:0, failed:0, code}`. 결과 코드가 `DEST_NO_PERMISSION`이면 `RECV_DIR_UNAVAILABLE`로 바꿔 보내고 기록한다(§17.11-3). `blocked = false`. 상태 `connected`(세션이 끊겼으면 `listening` + §16.6 W1 끊김 표시). `WakelockPlus.disable()`.
5. `cancel_req` → `cancelRequested = true` → `receiver.cancel()`. 결과가 `cancelled`면 전송 카드 문구 "휴대폰에서 전송을 취소했습니다". `cancelRequested`인 동안 `bye`/4000을 받으면 `CONN_LOST`가 아니라 결과 `cancelled`로 기록하고 같은 문구를 보인다(§5.2의 "전송 중 4000 = `CONN_LOST`"보다 우선). `cancelRequested` 없이 역방향 전송 중에 받은 `bye`/4000은 §5.2대로 `CONN_LOST`다.
6. 같은 기기의 새 세션으로 교체(§6.7, 4005)되면 진행 중인 `Receiver`는 `CONN_LOST`로 끝나고 상태는 새 세션 기준 `connected`다.
7. A→W `error`는 `Receiver`의 입력으로 들어가 기존 규칙대로 그 코드로 실패한다(§7.4.1). `SHARE_NONE`, `SHARE_CHANGED`, `OFFER_EXPIRED` 외의 코드도 같은 방식으로 `failed(code)`가 된다.

**Windows 쓰기 규칙(`LocalDirDestStore` 변경).**
- **Windows 이름 검사**: `rel_path.dart`에 `bool validateWindowsRelPath(String rel)`을 더한다. `validateRelPath`가 참이고, 모든 세그먼트가 (a) 예약 이름(`CON`, `PRN`, `AUX`, `NUL`, `COM1`~`COM9`, `LPT1`~`LPT9`. 대소문자 무시, 확장자가 붙어도 예약. 예: `nul.txt`)이 아니고, (b) `.` 또는 공백으로 끝나지 않을 때 참. `LocalDirDestStore`는 생성자 인자 `windowsRules`(기본값 `Platform.isWindows`)가 참이면 `_check`에서 이 함수를 쓴다. 거짓이면 `DEST_INVALID_PATH`. `Receiver`의 경로 검증(§7.4.1 6번)은 그대로 `validateRelPath`를 쓰고, Windows 전용 거부는 저장소 예외로 들어온다. `Receiver`는 `ensureDir`/`openWrite`/`stat`/`uniqueName`에서 `DEST_INVALID_PATH`가 오면 그 엔트리를 `DEST_INVALID_PATH` 실패로 기록한다(디렉터리면 자손 파일까지. 전체 중단 아님).
- **긴 경로**: 절대경로가 260자 이상이면 모든 파일 작업에 `windowsLongPath`를 쓴다.
- **이름 비교**: `stat`/`uniqueName`의 존재 비교는 NFC 후 대소문자 무시(§7.4.2와 같음).
- **남은 임시 파일 정리**: 어떤 디렉터리를 처음 조회할 때 이름이 `.fdtmp-`로 시작하는 파일을 지운다(§7.4.2 SAF 규칙과 같음).
- **오류 변환**(`_mapError`): `OSError.errorCode` 112(`ERROR_DISK_FULL`) 또는 39(`ERROR_HANDLE_DISK_FULL`) → `DEST_NO_SPACE`(전체 중단). `ensureRoot`/`useBaseAsRoot`의 실패 → `RECV_DIR_UNAVAILABLE`(전체 중단. 코드를 하나로 통일한다). 그 밖의 파일별 쓰기·rename·delete 실패(예: 다른 프로그램이 파일을 잠금, 5·32) → `FILE_WRITE_FAILED`(그 파일만 실패).
- `freeBytes()`는 지금처럼 큰 값을 돌려준다. Windows는 미리 여유 공간을 검사하지 않고, 실제로 부족해지면 `DEST_NO_SPACE`로 중단한다.
- mtime, 속성, ADS는 보존하지 않는다(C10과 같음).

### 17.7 화면과 상태

화면 배치와 문구는 디자인 §7. 여기서는 동작만 정한다.

**Windows `ServerState`와 W1.**
- `ServerState.transferring`일 때 컨트롤러 필드 `TransferDirection direction`(`pcToPhone`, `phoneToPc`)을 함께 둔다. 상단 상태 문구는 두 방향 모두 `전송 중`.
- 상태 전이 추가(§7.7 표에 더함):

| 현재 | 이벤트 | 다음 | 표시 |
|---|---|---|---|
| connected | `send_offer` 수락 | transferring(phoneToPc) | 전송 카드에 "휴대폰 → PC"와 진행률, 보낼 항목·받는 위치 변경 잠금 |
| transferring(phoneToPc) | `Receiver` 종료(완료·일부 실패·실패·취소) | connected | 전송 카드 결과 요약, [받는 위치 열기] |
| transferring(phoneToPc) | `CONN_LOST` | listening | 상단 "대기 중", 전송 카드 "전송 실패" + `CONN_LOST` 배너(§16.6) |

- 정방향 진행률은 지금처럼 Android의 `progress`, 역방향은 자기 `Receiver.onProgress`로 갱신한다(250 ms).
- [폴더 선택]/[파일 선택]/받는 위치 [변경]: 상태가 `transferring`(방향 무관)이 아니고 스캔 중이 아닐 때만 활성.
- 결과 요약의 [실패 목록]은 정방향은 `transfer_end.failures`, 역방향은 `Receiver` 결과의 전체 실패 목록을 보인다.

**Android 내비게이션 추가(§4.1 표에 더함).**

| 출발 | 동작 | 도착 | 방식 |
|---|---|---|---|
| A4(보내기 탭) | [폴더 선택] / [파일 선택] | SAF 선택 창 → A4 | — |
| A4(보내기 탭) | [보내기] → `manifest_req` 받음 | A5(보내기) | push |
| A4(보내기 탭) | [보내기] → `error RECV_*` | A4, 스낵바 | — |
| A4(보내기 탭) | [보내기] → 10초 무응답 | A6(failed, `RECV_NO_RESPONSE`) | push |
| A5(보내기) | 뒤로 / [취소] → 확인 | 취소 중 → A6(cancelled) | pushReplacement |
| A5(보내기) | `transfer_end` 또는 세션 끊김 | A6 | pushReplacement |
| A6(보내기) | [완료] | 세션이 살아 있으면 A4(보내기 탭), 아니면 A1 | pop / popUntil(first) |
| A6(보내기) | [다시 시도] | 세션이 살아 있으면 A4(보내기 탭)로 돌아가 같은 소스로 `send()`를 호출(이후 흐름은 [보내기]와 같음), 아니면 A3(resume) | pop 후 `send()` / pushReplacement |
| A4(수락 대기 중) | 뒤로 | "PC와 연결을 끊을까요?" 확인 → `closeOffer()` → `bye` → A1 | pop |

- A4의 [가져오기 \| 보내기] 전환은 화면 상태일 뿐이고 연결에는 영향이 없다. 사용자가 A1·A2에서 새로 연결할 때는 `가져오기`가 기본이다. A6에서 [완료]로 돌아올 때와 §16.6 자동 재연결(선택 창 중 끊김) 뒤에는 직전 탭을 유지한다.
- A4 보내기 탭 버튼 활성 조건:

| 버튼 | 활성 조건 |
|---|---|
| [폴더 선택] / [파일 선택] | 수락 대기 중이 아니고 전송 중이 아님. 스캔 중에 다시 고르면 이전 스캔 결과는 버린다(세대 번호, §7.1) |
| [보내기] | 연결 상태 `connected`, `sender.state == ready`, 수락 대기 중 아님, 전송 중 아님 |
| 탭 전환 | 수락 대기 중이 아님 |
- A4 [보내기] 활성 조건: 연결 상태 `connected`, `sender.state == ready`, 전송 중 아님. `sender.state == scanning`이면 카드에 `계산 중…`, `error`면 InfoBanner(error) "항목을 읽을 수 없습니다. 다시 선택하세요."
- 전송 중(A5)에는 방향과 무관하게 앱바 메뉴의 설정·오류 보기를 숨긴다(기존 규칙).
- 정방향 A4 PC 항목 카드: `kind == files`이면 제목 "선택한 파일 N개", 저장 경로 줄은 폴더명 없이 저장 위치 자체.

**Android `ConnState`.** `transferring`일 때 컨트롤러 필드 `direction`(`pcToPhone`, `phoneToPc`)을 함께 둔다. 정방향의 기존 전이는 그대로다.

### 17.8 로그 이벤트 추가(§11)

| 이벤트 | 위치 | 레벨 | 데이터 |
|---|---|---|---|
| `share_selected` | 양쪽 | INFO | `{kind, files, bytes, excluded}`(경로는 DEBUG) |
| `share_item_excluded` | 양쪽 | WARN | `{reason}`(`not_file`, `invalid_name`, `too_long`, `list_failed`, `excluded_name`, `unknown_size`) |
| `send_offer` | A, W | INFO | `{kind, files, bytes}` |
| `send_reject` | W | INFO | `{code}` |
| `recv_begin` | W | INFO | `{kind, files, bytes}` |
| `cancel_req` | A, W | INFO | — |
| `unexpected_error` | W | WARN | `{code}` |
| `transfer_end` | 양쪽 | INFO | 기존 필드 + `dir:"pc_to_phone"\|"phone_to_pc"` |

### 17.9 디렉터리와 파일 변경 요약

```
packages/fd_core/lib/src/
├─ protocol/messages.dart          # ShareKind, share_info.kind, SendOffer, CancelReq, transfer_end.failures
├─ protocol/error_codes.dart       # RECV_BUSY, RECV_DIR_UNAVAILABLE, RECV_NO_RESPONSE, OFFER_EXPIRED
├─ share/rel_path.dart             # validateWindowsRelPath, windowsSafeName, numberedName(공개)
├─ transfer/file_source.dart       # FileSource.kind, 공용 읽기 함수
├─ transfer/local_files_source.dart  (새 파일)
├─ transfer/dest_store.dart        # useBaseAsRoot
├─ transfer/local_dir_dest_store.dart  # §17.6 Windows 쓰기 규칙
├─ transfer/sender.dart            # announceShareInfo
└─ transfer/receiver.dart          # kind = files, failures 50개, 저장소 DEST_INVALID_PATH 처리
app/lib/
├─ ui/error_text.dart              # 새 코드 문구(§8)
├─ common/settings_store.dart      # Windows receiveDir
├─ windows/server_controller.dart  # selectFiles, receiveDir, send_offer/cancel_req, Receiver, direction
├─ windows/main_screen.dart        # 보낼 항목·받는 위치·전송 카드(디자인 §7)
├─ android/saf_channel.dart        # pickSourceTree, pickFiles, queryDoc, openRead, read, closeRead
├─ android/saf_file_source.dart    (새 파일)
├─ android/saf_dest_store.dart     # useBaseAsRoot
├─ android/client_controller.dart  # sender, pickSendFolder/Files, send, cancelSend, direction
└─ android/screens/{ready,transfer,result}_screen.dart  # 보내기 탭, 방향별 문구
app/android/app/src/main/kotlin/com/folderdownload/app/SafPlugin.kt  # §17.5 메서드
```

새 패키지는 없다(`file_picker`의 `pickFiles`는 이미 있는 의존성). Android 권한도 늘지 않는다(SAF는 권한 선언이 필요 없음).

### 17.10 테스트 가능성

- fd_core 루프백(같은 프로세스, 실제 WebSocket): 역할을 바꿔 클라이언트 쪽 `Sender`(가짜 `FileSource`) → 서버 쪽 `Receiver`(`LocalDirDestStore`, 임시 폴더)로 kind = folder/files 각각 전체 복사, 동일 재전송 시 전부 건너뜀, `Receiver.cancel()` 경로, 세션 끊김 시 `.fdtmp-*` 없음을 확인할 수 있다.
- `LocalFilesSource`(이름 겹침, 링크·디렉터리 제외), `validateWindowsRelPath`(예약 이름, 끝 점·공백), `transfer_end.failures` 50개 상한, `share_info.kind` 기본값, `send_offer`/`cancel_req` 직렬화는 단위 테스트로 확인한다.
- `ServerController`의 `send_offer` 수락·거절(`RECV_BUSY`, `RECV_DIR_UNAVAILABLE`)과 받는 위치 기본값은 주입 가능한 받는 위치 경로(생성자 인자, 기본값 §17.4)로 테스트한다.
- SAF 선택 창, `SafTreeSource`/`SafFilesSource`의 실제 읽기, Windows 파일 열기 창은 실기기 검증(⑰⑱)으로 확인한다. `SafTreeSource`/`SafFilesSource`는 채널을 흉내 내는 가짜를 주입할 수 있게 생성자 인자(기본값 실제 `SafChannel`)를 둔다.

### 17.11 설계 검토 반영 세부 규칙 (2026-11-20)

새 서브에이전트가 설계서만 읽고 지적한 22건(상 3, 중 11, 하 8)을 반영했다. 위 §17.2~§17.7 본문에 직접 고친 것 외의 규칙을 여기에 모은다. 번호는 다른 절에서 `§17.11-n`으로 가리킨다.

**1. 전송 1개 규칙을 지키는 문(門).**
- Android `Sender`는 `requireOffer: true`로 만든다. `openOffer()`부터 `closeOffer()`까지만 `manifest_req`를 받는다. 그 밖의 때 받은 `manifest_req`는 `error OFFER_EXPIRED`로 거절하고(세션 유지), `transfer_begin`/`file_req`/`file_hash_req`는 지금처럼 `shareId` 불일치로 `SHARE_CHANGED`가 된다.
- Windows 정방향 `Sender`는 `blocked`가 참인 동안(역방향 수신 중) `manifest_req`와 `transfer_begin`을 `error RECV_BUSY`로 거절한다(세션 유지).
- Android는 역방향 수락을 기다리거나 전송하는 동안 [가져오기]로 갈 수 없다(탭 전환 비활성, §17.7). 정방향 전송 중에는 A5가 화면을 덮으므로 [보내기]를 누를 수 없다.

**2. 역방향 취소 시간 제한.**
- `Receiver` 생성자 인자 `cancelGraceCloses`(기본 `true` = §7.4.3 그대로)를 더한다. `false`이면 `transfer_cancel` 뒤 5초 안에 `transfer_cancelled`가 오지 않아도 `bye`를 보내지 않고, 임시 파일을 지운 뒤 `transfer_end{cancelled}`를 보내고 끝낸다. Windows 역방향 수신은 `false`.
- `Sender`는 `transfer_cancel`을 받으면 **진행 중인 해시 계산이 끝나기를 기다리지 않고** 1초 안에 `transfer_cancelled`를 보낸다. 늦게 끝난 해시 결과와 읽기 결과는 버리고 보내지 않는다. (`SafChannel.sha256`은 네이티브 호출 1회라 중간에 멈출 수 없으므로 결과를 버리는 방식으로 처리한다.)

**3. 방향별 오류 문구.** `ui/error_text.dart`의 문구 함수에 `TransferDirection? direction` 인자를 더한다. 역방향(`phoneToPc`)에서 아래 코드는 §8 대신 이 문구를 쓴다(양쪽 화면 공통). 나머지 코드는 §8 그대로.

| 코드 | 역방향 문구 |
|---|---|
| `SHARE_NONE` | 보낼 항목을 읽을 수 없습니다. 휴대폰에서 다시 선택하세요. |
| `SHARE_CHANGED` | 보내는 중에 휴대폰의 항목이 바뀌었습니다. 다시 시도하세요. |
| `DEST_NO_SPACE` | PC의 여유 공간이 부족합니다. |
| `DEST_INVALID_PATH` | PC에서 쓸 수 없는 파일 이름입니다. |
| `FILE_READ_FAILED` | 휴대폰에서 파일을 읽을 수 없습니다. |
| `FILE_WRITE_FAILED` | PC에 파일을 저장할 수 없습니다. |

- 받는 폴더(루트) 생성 실패는 `RECV_DIR_UNAVAILABLE` 하나로 통일한다. Windows는 `DEST_NO_PERMISSION`을 휴대폰에 보내지 않는다.
- 새 코드 `OFFER_EXPIRED`는 §8 표에 있다.

**4. 휴대폰 쪽 읽기 이상.**
- `childDocs` 결과에 `virtual:bool`(`Document.FLAG_VIRTUAL_DOCUMENT`)을 더한다. `SafTreeSource`는 크기가 `-1`이거나 `virtual`인 파일을 제외한다(로그 사유 `unknown_size`, `virtual`). `queryDoc`에도 `virtual`을 더해 `SafFilesSource`가 같은 규칙을 쓴다.
- `SafChannel.read`와 `SafChannel.sha256` 호출에는 Dart 쪽에서 30초 시간 제한을 둔다. 넘으면 그 파일을 `file_error FILE_READ_FAILED`로 처리하고 읽기 핸들을 닫는다(`closeRead`). 클라우드 문서처럼 읽기가 멈춘 경우 PC가 끝없이 기다리지 않게 한다.

**5. 이름 겹침과 번호 규칙.**
- `numberedName(String name, int n)`(fd_core `share/rel_path.dart`로 옮겨 공개): 확장자가 있으면 `stem (n).ext`, 확장자가 없거나 `.`으로 시작하는 이름이면 `name (n)`. 확장자는 마지막 `.` 뒤(§7.4.2와 같음).
- 겹침 해소(`LocalFilesSource`, `SafFilesSource`, 그리고 `SafTreeSource`의 같은 폴더 안 형제들): 이름순으로 처리하며 이미 쓴 이름 집합(NFC 후 소문자)을 둔다. 겹치는 이름은 `n = 1, 2, …` 중 `numberedName(name, n)`이 **이미 쓴 이름에도, 아직 처리하지 않은 원래 이름에도 없는** 첫 번호로 바꾼다. 폴더 이름이 바뀌면 그 자손의 `p`도 바뀐 이름 아래로 만든다. Windows `scanDirectory`(§7.1)는 바꾸지 않는다(NTFS에서는 겹침이 생기지 않음).

**6. 실패 목록 `failures`의 내용.** `p`는 매니페스트의 원래 상대경로(저장할 때 `(1)`이 붙었어도 원래 이름). 디렉터리가 실패하면 디렉터리 자신과 자손 파일을 각각 넣는다. 전체 중단(`DEST_NO_SPACE` 등)으로 처리하지 못한 항목은 넣지 않는다. 앞에서부터 50개.

**7. Windows에서 쓸 수 있는 루트 이름.** `windowsSafeName(String? name)`(fd_core `rel_path.dart`): null이거나 비면 `Phone_Folder`. 금지 문자와 제어문자는 `_`로 바꾸고, 끝의 `.`과 공백을 지운다. 예약 이름(확장자가 붙은 경우 포함)이면 **앞에** `_`를 붙인다(`CON` → `_CON`, `nul.txt` → `_nul.txt`. Windows는 첫 `.` 앞부분으로 예약 여부를 판단하므로 끝에 붙이면 해결되지 않는다). 결과가 비면 `Phone_Folder`.

**8. 선택 결과가 비었을 때.** kind = files이고 유효한 파일이 0개면(모두 제외 또는 재스캔 때 모두 사라짐) `ShareState.error`. 화면은 "항목을 읽을 수 없습니다. 다시 선택하세요."(Android) / InfoBanner(error) "보낼 파일을 읽을 수 없습니다. 다시 선택하세요."(Windows). kind = folder는 파일 0개여도 `ready`(빈 폴더 보내기 허용).

**9. 값 검증.** 수신 측에서 kind = files 매니페스트에 `d:true`이거나 `/`가 든 엔트리가 오면 그 엔트리를 `DEST_INVALID_PATH` 실패로 처리한다. `send_offer.shareId`는 로그와 디버깅에만 쓰고 판정에는 쓰지 않는다(수신 측은 매니페스트의 `shareId`를 쓴다, §7.4.1).

**10. 보낼 항목의 수명(Android).** 소스는 같은 PC(`deviceId` 같음)와의 재연결에서는 유지하고, 다른 PC에 연결하거나 앱을 다시 시작하면 비운다. 다시 묶을 때(rebind) 재스캔하지 않는다(어차피 `manifest_req` 때 재스캔).

**11. 임시 파일 정리 대상 좁히기.** §7.4.2와 §17.6의 남은 임시 파일 정리는 이름이 정규식 `^\.fdtmp-\d+-[0-9a-f]{6}$`에 맞는 **파일**만 지운다. 사용자가 원래 가진 `.fdtmp-`로 시작하는 다른 이름은 지우지 않는다. 기존 SAF 정리(정방향)에도 같은 규칙을 적용한다.

**12. 받은 파일의 출처 표시(MOTW, 결정 I15).** Windows는 역방향으로 받은 각 파일에 rename 직후 `<경로>:Zone.Identifier` 대체 데이터 스트림으로 `[ZoneTransfer]\r\nZoneId=3\r\n`을 쓴다. 실패(FAT/exFAT 등 ADS 미지원)는 무시하고 DEBUG 로그만 남긴다. 받은 실행 파일이 Windows SmartScreen 확인을 거치게 한다(§6.10).

### 17.12 송수신 엔진 공개 API (fd_core)

구현자는 이 시그니처를 기준으로 한다. 기존 코드와 이름이 다르면 이 절을 따른다. `// 새`로 표시한 것이 새로 더하는 것이다.

```dart
class Sender {
  Sender({
    void Function(ShareInfoMsg info)? onShareInfo,   // 스냅샷·상태가 바뀔 때
    void Function()? onChanged,                      // 위 + 전송 상태가 바뀔 때
    bool announceShareInfo = true,                   // 새. §17.5. false면 share_info를 세션에 보내지 않음
    bool requireOffer = false,                       // 새. §17.11-1. true면 openOffer~closeOffer 사이에만 manifest_req 처리
    void Function()? onManifestRequested,            // 새. manifest_req 처리를 시작할 때(Android: A5로 이동, 10초 타이머 해제)
  });
  ShareState get state;           // none | scanning | ready | error
  bool get transferring;          // transfer_begin ~ transfer_end/취소/끊김
  ScanResult? get scan;           // 마지막 스냅샷 {entries, files, dirs, bytes, excluded}
  String? get shareId;
  ShareInfoMsg get shareInfo;     // kind 포함
  bool blocked;                   // 새. §17.11-1(Windows 역방향 수신 중 true)
  void bind(SecureSession s);     // 세션 메시지 구독 시작. 이미 묶여 있으면 먼저 unbind
  void unbind();                  // 구독 해제, 진행 중 송신 중단, ack 대기 해제, offer 닫음
  Future<void> setSource(FileSource? source);  // 소스 교체 후 rescan
  Future<void> rescan();          // 세대 번호로 늦은 결과 무시, 새 shareId
  void openOffer();               // 새
  void closeOffer();              // 새
}

class Receiver {
  Receiver({
    required SecureSession session,
    required DestStore destStore,
    required ConflictPolicy conflictPolicy,     // copy | overwrite
    required ShareInfoMsg shareInfo,            // 루트 이름 기본값. 루트 처리 종류는 manifest_page.kind(§17.2-3)
    void Function(TransferProgress p)? onProgress,   // 250 ms
    Duration progressInterval = const Duration(milliseconds: 500), // progress 메시지 주기
    bool cancelGraceCloses = true,              // 새. §17.11-2
  });
  Future<TransferResult> run();   // manifest_req부터 transfer_end까지. 세션 오류면 transfer_end 없이 failed(code)
  void cancel();                  // §7.4.3. 두 번째 호출과 종료 후 호출은 무시
}

class TransferResult { TransferOutcome outcome; int ok, skipped, failed, totalBytes;
  Duration duration; List<TransferFailure> failures; FdErrorCode? code; }
class TransferFailure { String path; FdErrorCode code; int size; }   // path = 매니페스트 p

String numberedName(String name, int n);       // 공개로 옮김. §17.11-5
String windowsLongPath(String path);           // 260자 이상이면 \\?\ (UNC는 \\?\UNC\) 접두사
bool validateWindowsRelPath(String rel);       // 새. §17.6
String windowsSafeName(String? name);          // 새. §17.11-7
```

- `SecureSession.messages`는 여러 구독자를 허용하는 스트림이다. `Sender`, `Receiver`, 컨트롤러가 함께 구독한다.
- Android `ClientController._onMessage`는 정방향의 `share_info`·`error` 처리에 더해 역방향용으로 다음을 처리한다: `ProgressMsg` → `progress` 갱신(지금도 있음), `TransferEnd` → §17.6 Android 6번, `ErrorMsg(RECV_BUSY | RECV_DIR_UNAVAILABLE)` → §17.6 Android 4번. `Sender`가 `TransferEnd`로 전송 상태를 푸는 것과 별개다.
- Windows `ServerController._onSessionMessage`는 `SendOffer` → §17.6 Windows 1~3번, `CancelReq` → 5번을 더한다. 역방향 중 받은 `ErrorMsg`는 `Receiver`가 처리하고 컨트롤러는 무시한다. 정방향용 `ProgressMsg`/`TransferBegin`/`TransferEnd`는 역방향 중에는 오지 않는다(오면 §17.2-1에 따라 무시).

---

## 18. 2차: Cloudflare 중계로 다른 네트워크 간 연결 (결정 J1~J19)

이 절은 §1~§17에 기능을 더한다. 이 절과 앞 절이 다르면 **이 절을 따른다**. 화면 배치와 문구는 디자인 §8이 기준이다. 기획은 기획서 §10~§13, 결정은 `00-결정사항.md` §J.

### 18.0 필수 통과 목록 (사용자 확정 2026-11-24, J19)

①~㉒는 회귀 항목이다. 아래와 같이 바꾼다.
- **⑦을 대체한다.** 기존 ⑦("다른 네트워크에 둔 상태에서 연결을 시도하면 약 5초 뒤 A3에 `NET_DIFFERENT_NETWORK` 또는 `NET_NO_WIFI`의 사용자 문구가 표시된다")은 더 이상 판정하지 않는다. "다른 네트워크(다른 WiFi·모바일 데이터)" 경우는 ㉓(중계로 연결됨), "인터넷 없음"과 "PC 앱 꺼짐" 경우는 ㉘로 판정한다. 중계 기능이 켜진 빌드에서는 `NET_DIFFERENT_NETWORK`/`NET_NO_WIFI` 문구가 나오지 않는다.
- **⑥·⑲의 문구**: `CONN_LOST` 문구가 §18.9에서 바뀌므로, 통과 조건의 문구는 새 문구로 읽는다. 시간 기준(Windows 쪽 15초, 휴대폰 쪽 끊김 15+1초)은 그대로이고, 다시 통과해야 한다(J7).
- ⑪(신뢰 기기 QR 없이 재연결, 관찰 1)은 같은 망에서 다시 통과해야 한다(J7).
- ⑧~⑬은 다시 검증하지 않는다.

| # | 항목 | 통과 조건 | 판정 |
|---|---|---|---|
| ㉓ | 다른 망에서 신뢰 기기로 연결 | PC 앱 실행 중이고, 신뢰 기기 카드에 그 휴대폰이 `원격 대기 중`이다. 휴대폰 WiFi를 끄고 모바일 데이터만 쓴다. A1에서 그 PC를 누르면 30초 안에 A4로 가고, A4 앱바 아래 `중계로 연결됨`, W1 상단 `연결됨: <기기명>`과 `중계` 배지가 보인다 | 검증 |
| ㉔ | 중계로 PC → 휴대폰 가져오기 | ㉓ 상태에서 W1이 폴더(하위 폴더, 빈 폴더, 0바이트 파일, 한글 이름 포함, 전체 50 MB 이하)를 고른다. A4 [가져오기] → "모바일 데이터 사용" 확인 창 → [계속] → A6 "가져오기 완료". 상대경로 집합·크기·SHA-256이 모두 같다 | 검증 |
| ㉕ | 중계로 휴대폰 → PC 보내기 | ㉓ 상태에서 A4 보내기 탭으로 폴더 1개(하위 폴더 포함)와 파일 3개 이상을 각각 보낸다. 각각 확인 창 → [계속] → A6 "보내기 완료". PC 받는 위치에 ⑰⑱과 같은 구조로 저장되고 해시가 같다 | 검증 |
| ㉖ | 다른 망에서 첫 페어링 | 휴대폰은 모바일 데이터만 쓰고 그 PC가 신뢰 기기에 없다. A2로 W1의 QR을 스캔하면 A3에 "PC 화면에서 [허용]을 눌러 주세요"가 보이고, 15초 안에 W1에 "새 기기 연결 요청" 창이 뜨며, 두 화면의 4자리 확인 코드가 같다. [허용] → 10초 안에 A4 `중계로 연결됨`, W1 `연결됨: <기기명>` + `중계`, 신뢰 기기 카드에 그 기기. 따로 시도한 [거부]는 A3에 "PC에서 연결을 거부했습니다.", 30초 무응답은 "PC에서 30초 안에 허용하지 않았습니다. QR을 다시 스캔하세요."가 보이고 신뢰 기기에 추가되지 않는다 | 검증 |
| ㉗ | 중계 전송 중 끊김 | ㉔의 전송 중 휴대폰 모바일 데이터를 끄면(비행기 모드) 15초(+1초 허용) 안에 W1 전송 카드에 `CONN_LOST` 문구가 보이고, A6(또는 A3)에도 15초(+1초) 안에 같은 문구가 보인다. 휴대폰 저장 위치에 `.fdtmp-*`가 남지 않는다. 다시 연결해 같은 폴더를 가져오면 이미 받은 파일은 "건너뜀"이다 | 검증 |
| ㉘ | 연결 불가 안내 | (a) 휴대폰 WiFi·모바일 데이터를 모두 끄고 A1에서 PC를 누르면 30초 안에 A3에 "인터넷에 연결되어 있지 않습니다. …". (b) 휴대폰은 모바일 데이터, PC 앱을 종료한 상태에서 누르면 30초 안에 "PC에 연결할 수 없습니다. PC에서 앱이 실행 중인지 확인하세요." | 검증 |
| ㉙ | 같은 망이면 직접 연결 | 휴대폰과 PC가 같은 WiFi이면 A1에서 PC를 누른 뒤 A4에 `중계로 연결됨` 줄이 없고, W1에 `직접` 배지가 보인다 | 검증 |
| ㉚ | 신뢰 해제 후 중계 차단 | W1 신뢰 기기 카드에서 그 휴대폰을 [해제]한다. 휴대폰을 모바일 데이터로 두고 A1에서 그 PC를 누르면 30초 안에 A3 실패가 보이고 A4로 가지 않는다(문구는 "PC에 연결할 수 없습니다. …" 또는 "이 PC와의 연결 정보가 없습니다. …") | 검증 |
| ㉛ | 버전 불일치 안내 | 상대가 `hello.v = 1`(또는 `hello_ack.v = 1`/`hello_err PROTO_VERSION`)이면 A3·W1에 "앱 버전이 맞지 않습니다. 상대 기기의 앱을 최신 버전으로 업데이트하세요."가 보이고 세션이 열리지 않는다. v1 QR(`v=1`)을 스캔해도 A3에 같은 문구 | 테스트 |
| ㉜ | 중계 한도 초과 안내 | 중계 접속이 HTTP 503 + `x-fd-error: quota`(또는 §18.4.4의 한도 응답)로 거절되면 A3 "오늘 중계 사용량을 모두 썼습니다. …", W1 신뢰 기기 카드 `원격 대기 안 됨 · 오늘 중계 사용량을 모두 썼습니다` | 테스트 |
| ㉝ | 중계 서버 보안 규칙 | Worker 테스트로: 형식이 틀린 방 ID·role → 400, 같은 role 두 번째 접속 → 앞 소켓 close 4101 **그리고 반대 role 소켓 close 4102, 새 소켓과 새 상대가 정상 전달됨(연쇄 끊김 없음)**, 1 MiB 초과 메시지 → 그 소켓 close 1009, 상대 없는 방의 앱 메시지 → close 4103, close code 전파(1000·4000~4005 그대로, 그 밖 4104), IP 속도 제한 초과 → 429, 저장소·로그 API 미사용(§18.16-9 금지 패턴 검사), `wrangler.toml` 관측성 꺼짐 | 테스트 |

### 18.1 구조

```
 Android(guest)                Cloudflare                    Windows(host)
 ─────────────                 ──────────                    ─────────────
 LAN 직접(5초) ──── ws://ip:port/fd (1차와 같음) ─────────────▶ HttpServer
     │실패(소켓 단계)
     ▼
 RelayTransport ── wss://<relay>/v1/room/<roomId>?role=guest ─▶ Worker ─▶ DO Room ◀─ role=host ── RelayHub(방마다 1개)
     │                                                                    │
     └──────── hello/hello_ack/암호 프레임을 그대로 전달 (중계는 내용을 모름) ─┘
                 그 위의 SecureSession·Sender·Receiver는 LAN과 완전히 같다
```

- 중계 위에서도 **Windows = `SecureSession.accept`, Android = `SecureSession.connect`**다(역할 변경 없음). 전송 방향(정·역방향)도 §17과 같다.
- `SecureSession` 이후 계층은 바꾸지 않는다. 바뀌는 것: `Transport` 구현 추가, 연결 절차, Windows의 방 대기, 원격 페어링 승인, 오류 코드, 화면 표시, 프로토콜 버전, 감시 시간. 프레임·청크·흐름 제어는 바뀌지 않는다.
- 세션은 경로 `ConnRoute { lan, relay }` 하나를 가진다. 같은 세션 안에서 경로가 바뀌지 않는다.

### 18.2 방 ID (결정 J1, J14④)

```
trustedRoomId = b64url( HKDF-SHA256(
                  ikm  = X25519(내 정적 비밀키, 상대 정적 공개키),   // 양쪽이 같은 값을 얻음
                  salt = UTF-8("fd2-room"),
                  info = UTF-8("fd2 trusted room id"),
                  len  = 32) )                                        // 43자

pairRoomId    = b64url( HKDF-SHA256(
                  ikm  = token(16B, QR의 t),
                  salt = UTF-8("fd2-pair-room"),
                  info = UTF-8("fd2 pair room id"),
                  len  = 32) )
```

- `b64url`은 패딩 없는 base64url(§5.1). 결과는 항상 43자, 정규식 `^[A-Za-z0-9_-]{43}$`.
- 구현: fd_core `crypto/room_id.dart`에 `Future<String> trustedRoomId(SimpleKeyPair myStatic, SimplePublicKey peerStatic)`, `Future<String> pairRoomId(Uint8List token)`. DH 결과가 전부 0이면 `PROTO_BAD_FRAME`(§6.3과 같은 저차수 점 방어).
- 방 ID는 **비밀 값**이다. 로그·보고서·화면에 쓰지 않는다. 로그 마스킹 키에 `room`을 더한다(§11 마스킹 규칙: 값 `"***"`).
- 키 형식, `trusted_devices.json`, `trusted_hosts.json`, secure storage는 바꾸지 않는다. 방 ID는 필요할 때마다 계산한다(캐시는 메모리에만).
- 위협: 방 ID를 아는 쪽은 Cloudflare와 두 기기뿐이다. Cloudflare가 끼어들어도 E2E 핸드셰이크(§6.3)가 정적 키를 인증하므로 복호·변조할 수 없다. 방에 남이 들어와 같은 role을 차지하면(§18.3.3 교체 규칙) 연결이 끊길 뿐 데이터는 유출되지 않는다(가용성만 영향).

### 18.3 중계 서버 (`relay/`, Cloudflare Worker + Durable Object)

#### 18.3.1 파일

```
relay/
├─ package.json            # wrangler, typescript, vitest, @cloudflare/vitest-pool-workers, @cloudflare/workers-types
├─ tsconfig.json
├─ wrangler.toml
├─ vitest.config.ts        # defineWorkersConfig, poolOptions.workers.singleWorker = true
├─ src/index.ts            # fetch 핸들러: 경로 검사 → 속도 제한 → DO로 전달
├─ src/room.ts             # export class Room extends DurableObject (Hibernation API)
├─ src/protocol.ts         # 상수: 경로 정규식, close code, 메시지 상한, 헤더 이름
├─ test/                   # 테스트(pi 작성, 역할 분리 F1~F3)
└─ README.md               # 로컬 실행, 배포(wrangler login / deploy) 절차
```

`wrangler.toml`:

```toml
name = "folderdownload-relay"
main = "src/index.ts"
compatibility_date = "2026-11-01"
workers_dev = true

[observability]
enabled = false
[observability.logs]
enabled = false
invocation_logs = false

[[durable_objects.bindings]]
name = "ROOM"
class_name = "Room"

[[migrations]]
tag = "v1"
new_sqlite_classes = ["Room"]        # Free 플랜은 SQLite 백엔드만 가능. 저장소 API는 호출하지 않는다

[[ratelimits]]
name = "CONNECT_LIMIT"
namespace_id = "2001"
simple = { limit = 30, period = 60 }
```

- **저장소를 쓰지 않는다**(J10): `ctx.storage`, KV, D1, R2, Analytics Engine, `console.*` 호출 금지. 상태는 소켓 태그와 `serializeAttachment`(≤16 KB)에만 둔다. 오류 개수 집계도 하지 않는다(관측성이 꺼져 있어 기록할 곳이 없음. J10의 "오류 종류별 개수"는 기록하지 않는 것으로 정정한다). 문제 진단은 개발자가 필요할 때 `wrangler tail`로 실시간만 본다.
- Free 플랜에서 `[[ratelimits]]` 바인딩이 거부되면(배포 오류) 바인딩을 빼고 `index.ts`의 속도 제한 단계를 건너뛴다(`env.CONNECT_LIMIT`가 없으면 통과). 이 경우 결과서에 기록한다.

#### 18.3.2 HTTP 엔드포인트 (`index.ts`)

| 요청 | 응답 |
|---|---|
| `GET /v1/room/<roomId>?role=host\|guest`, `Upgrade: websocket` | 검사 통과 시 DO `ROOM.idFromName(roomId)`로 전달 → 101 |
| 같은 경로, `Upgrade` 헤더 없음 | 426 |
| `roomId`가 `^[A-Za-z0-9_-]{43}$`가 아님, `role`이 없거나 다른 값 | 400 |
| `GET /v1/health` | 200 `ok` (본문 텍스트, 테스트·배포 확인용) |
| 그 밖의 경로·메서드 | 404 |
| IP 속도 제한 초과(`CONNECT_LIMIT.limit({key: cf-connecting-ip})`가 `success:false`) | 429, 헤더 `x-fd-error: rate_limited` |
| DO 호출이 예외(Free 한도 초과 등) | 503, 헤더 `x-fd-error: quota`. 예외 메시지에 `exceeded`/`limit`가 없으면 503 `x-fd-error: unavailable` |

- 모든 오류 응답 본문은 빈 문자열. CORS 헤더 없음(앱 전용).
- Worker 자체가 Free 일일 요청 한도를 넘으면 Cloudflare가 Error 1027 페이지를 돌려준다(상태 코드는 공식 문서 미확인). 앱은 이 경우도 한도 초과로 본다(§18.4.4).

#### 18.3.3 방 동작 (`room.ts`, Hibernation API)

- **살아 있는 소켓**: `ctx.getWebSockets(role)` 결과 중 `readyState === WebSocket.OPEN`이고 attachment에 `retired: true`가 없는 소켓. 아래에서 "소켓이 있다", "상대"는 모두 살아 있는 소켓만 뜻한다.
- 접속: `ctx.acceptWebSocket(server, [role])`. 같은 role의 살아 있는 소켓이 이미 있으면:
  1. 옛 소켓에 `serializeAttachment({retired: true})`를 한 뒤 close 4101("replaced").
  2. **반대 role 소켓도 있으면 그것도 `retired` 표시 후 close 4102("peer replaced")로 닫는다.** 그 소켓은 옛 상대와 세션을 하던 중이므로 새 상대와는 새 세션이 필요하기 때문이다(§6.7의 같은 기기 교체를 중계에서 구현하는 방법). host는 4102를 받으면 1초를 기다리지 않고 즉시 재접속한다(§18.5.1).
  3. 새 소켓을 받는다. 그 결과 방에는 role별 최대 1개, 합쳐 최대 2개다.
- 접속 직후 새 소켓에 텍스트 `{"relay":"ready","peer":<상대 소켓이 있으면 true>}`를 보낸다. 상대가 있으면 상대에게 `{"relay":"peer_joined"}`를 보낸다.
- `retired` 소켓에서 오는 메시지는 버리고, `retired` 소켓의 `webSocketClose`/`webSocketError`는 **상대를 건드리지 않는다**(교체 때 연쇄로 끊기지 않게).
- `webSocketMessage(ws, msg)`: 
  - 크기(`string`이면 UTF-8 바이트, `ArrayBuffer`면 byteLength)가 1,048,576을 넘으면 ws를 close 1009.
  - 상대 소켓이 없으면 ws를 close 4103("no peer"). (대기 중인 host는 앱 메시지를 보내지 않는다. §18.5.3)
  - 있으면 상대에게 **같은 종류(텍스트/바이너리) 그대로** `send`. 내용은 검사·변경하지 않는다.
- `webSocketClose(ws, code, reason)` / `webSocketError(ws)`(ws가 `retired`가 아닐 때): 상대 소켓이 있으면 닫는다. 닫는 코드는 받은 code가 1000 또는 4000~4005이면 **그 code와 reason을 그대로**(§5.2 매핑과 정상 종료가 중계에서도 동작하도록), 그 밖(1001, 1006, 코드 없음 등)이면 4104("peer gone"). `webSocketError`는 4104.
- 프로토콜 ping은 Cloudflare가 자동으로 pong한다(DO를 깨우지 않음). `setWebSocketAutoResponse`는 쓰지 않는다.
- 타이머(`setTimeout`/alarm)를 쓰지 않는다. hibernation 조건을 깨지 않기 위해서다.
- 메시지 버퍼링·재전송은 없다. 흐름 제어는 앱의 ack 창(§5.5, 16 MiB)이 맡는다. DO 메모리(128 MB) 안에서 방당 대기 데이터는 이 창으로 제한된다.

중계 close code(새, 앱은 §18.4.3 표로 해석):

| code | 뜻 |
|---|---|
| 1000, 4000~4005 | 상대가 보낸 코드를 그대로 전달 |
| 4101 | 같은 role의 새 접속으로 교체됨 |
| 4102 | 상대 role이 새 접속으로 교체되어, 진행 중이던 세션이 끝남 |
| 4103 | 상대 없는 방에서 앱 메시지를 보냄 |
| 4104 | 상대 연결이 끊김(정상 코드 없이) |
| 1009 | 메시지가 1 MiB를 넘음 |

#### 18.3.4 중계 주소

- `app/lib/common/relay_config.dart`: `const String kRelayBaseUrl = String.fromEnvironment('FD_RELAY_URL', defaultValue: kDefaultRelayUrl);` `kDefaultRelayUrl`은 배포 후 `wss://folderdownload-relay.<계정 서브도메인>.workers.dev`로 채운다. **빈 문자열이면 중계 기능 전체를 끈다**(1차와 같이 LAN만, 원격 대기 상태 줄과 "다른 네트워크에서도…" 줄을 숨김). 테스트·로컬은 `--dart-define=FD_RELAY_URL=ws://127.0.0.1:8787`.
- 인증서 고정 없음(J14②). `wss`는 OS 기본 신뢰 저장소로 검증한다.

### 18.4 RelayTransport와 중계 접속 (fd_core)

#### 18.4.1 `transport/relay_transport.dart`

```dart
enum RelayRole { host, guest }

class RelayTransport implements Transport {
  // incoming: 중계 제어 텍스트({"relay":...})는 걸러 events로 보내고 나머지만 내보낸다.
  Stream<Object> get incoming;
  Stream<RelayEvent> get events;          // RelayReady(bool peer), RelayPeerJoined()
  void sendText(String text);
  void sendBinary(Uint8List bytes);
  Future<void> close([int code, String? reason]);
  Future<void> get done;
  int? get closeCode;                     // 4101/4103/4104/1009 포함 그대로
}

Future<RelayTransport> connectRelay({
  required Uri baseUrl,                   // kRelayBaseUrl
  required String roomId,
  required RelayRole role,
  Duration timeout = const Duration(seconds: 10),
  HttpClient Function()? httpClientFactory,   // 테스트 주입
});                                         // 실패 시 FdError(§18.4.4)
```

- 중계 제어 텍스트 판정: 텍스트 프레임을 JSON으로 파싱했을 때 객체이고 `relay` 키가 있으면 제어 메시지. 핸드셰이크 텍스트(`hello` 등)는 `type` 키만 있으므로 겹치지 않는다. 모르는 `relay` 값은 무시(DEBUG).
- 접속은 `WebSocket.connect` 대신 **`HttpClient`로 업그레이드 요청을 직접 보내** 응답 상태 코드와 `x-fd-error` 헤더를 읽는다(`WebSocket.connect`는 실패 상태 코드를 알려 주지 않음).
  - 요청 헤더: `Connection: Upgrade`, `Upgrade: websocket`, `Sec-WebSocket-Version: 13`, `Sec-WebSocket-Key: <16B 난수 base64>`. `Sec-WebSocket-Extensions`(압축)는 보내지 않는다. URL은 `baseUrl`의 스킴을 `wss→https`, `ws→http`로 바꿔 `/v1/room/<roomId>?role=<role>`.
  - 101이고 `Sec-WebSocket-Accept`가 RFC 6455 계산값과 같으면 `response.detachSocket()` → `WebSocket.fromUpgradedSocket(socket, serverSide: false, compression: CompressionOptions.compressionOff)`. 다르면 `RELAY_UNAVAILABLE`(`stage=upgrade`).
  - `HttpClient.findProxy`는 기본값(환경 변수)을 쓴다. 프록시 환경은 지원 대상이 아니다.
  - **`timeout`(10초)은 요청 시작부터 `{"relay":"ready"}` 수신까지**다. 101 뒤 `ready`가 오지 않으면 소켓을 닫고 `RELAY_UNAVAILABLE`(`stage=timeout`). `connectRelay`는 `ready`를 받은 뒤에 `RelayTransport`를 돌려주고, `RelayTransport.peerPresent`(bool)에 `ready.peer` 값을 담는다. 그 뒤의 `peer_joined`는 `events`로 온다.
- `WebSocket.pingInterval = 30초`(프로토콜 ping. 과금·DO 깨움 없음). 대기 중 죽은 소켓을 찾는 데 쓴다.
- `WsTransport`와 같은 방식으로 `done`/`closeCode`를 제공한다.

#### 18.4.2 메시지 크기

- 중계 경로의 WebSocket 메시지 최대 크기도 1 MiB(§5.2)다. `SecureSession`의 `_maxMessageBytes`를 그대로 쓴다.

#### 18.4.3 close code 해석 (§5.2 표에 추가, 양쪽 공통)

**인증 완료(`auth_ok`) 뒤**:

| close code | 결과 |
|---|---|
| 1000 | 정상 종료(§5.2의 4000과 같이 처리. 전송 중이면 `CONN_LOST`) |
| 4000~4005 | §5.2 표 그대로 |
| 4101, 4102, 4103, 4104, 1009, 그 밖 | `CONN_LOST` |

**인증 완료 전**(route = relay, Android `connect` 중 / Windows 승인 대기·인증 대기 중):

| 상황 | Android 결과 | Windows |
|---|---|---|
| 4000~4005 수신 | §5.2 표 그대로(`error` 코드 우선) | 해당 없음 |
| 4102, 4104, 1000, 1001 수신, 또는 핸드셰이크·인증 시간 초과(10초) | `NET_PC_OFFLINE` | 오류 배너 없음. 승인 창이 떠 있으면 닫음(§18.5.4-6). 링크 재접속 |
| 4101 수신(같은 휴대폰의 다른 접속이 대신함) | `CONN_LOST` | — |
| 4103, 1009 | `PROTO_BAD_FRAME` | 오류 배너 없음 |

- Windows는 **인증 전 끊김에는 W1 배너를 띄우지 않는다**(LAN과 같음). 대기 소켓의 4101/4102는 조용히 즉시 재접속한다.

#### 18.4.4 접속 실패 → 오류 코드

| 상황 | 코드 |
|---|---|
| DNS 실패·소켓 연결 실패(`SocketException`, `stage=dns|socket`), TLS 실패(`HandshakeException`·`TlsException`, `stage=tls`, 캡티브 포털 포함) | `NET_NO_INTERNET` |
| HTTP 503 + `x-fd-error: quota`, 또는 상태 429·503이고 `x-fd-error` 헤더가 없음(Cloudflare 1027 등) | `RELAY_QUOTA` |
| HTTP 429 + `x-fd-error: rate_limited`, 503 + `unavailable`, 그 밖의 비101 응답, 업그레이드 검증 실패, 10초 타임아웃 | `RELAY_UNAVAILABLE` |

- 같은 코드라도 로그 `relay_fail{stage, http, cls}`로 원인을 구분한다(`stage: dns|socket|tls|http|upgrade|timeout`).

### 18.5 Windows: 원격 대기 (`app/lib/windows/relay_hub.dart`, 결정 J4, J8)

#### 18.5.1 RoomLink

`RelayHub`는 방마다 `RoomLink` 하나를 둔다.

| 종류 | 방 ID | 언제 만드나 | 언제 없애나 |
|---|---|---|---|
| trusted(deviceId) | `trustedRoomId(내 정적키, 그 기기 공개키)` | 앱 시작 시 신뢰 기기마다, 페어링 성공 직후 | 신뢰 해제, 앱 종료 |
| pair | `pairRoomId(현재 토큰)` | QR 토큰을 만들 때마다(§6.2) | 토큰 교체(5분 만료·사용·거부) 때. 단 **`inSession`인 링크(승인 대기 중이거나 승인 뒤 세션 진행 중)는 세션이 끝날 때까지 두고, 끝나면 재접속하지 않고 없앤다.** 새 토큰의 pair 링크는 교체 즉시 따로 만든다(LAN 페어링으로 토큰이 바뀔 때도 같음) |

`RoomLinkState`: `connecting` → `waiting` → `inSession` → (세션 종료) → `connecting` …, 실패 시 `offline`(인터넷·서버 문제) 또는 `quota`.

- `connecting`: `connectRelay(role: host)`. 성공해 `ready`를 받으면 `waiting`. `ready.peer == true`면 바로 아래 세션 시작.
- `waiting`: `peer_joined`를 받으면 이 소켓으로 세션을 시작한다 → `inSession`.
- **세션 하나 = 호스트 소켓 하나.** 세션이 끝나 소켓이 닫히면 같은 방에 새로 접속한다(trusted: 해제되지 않았으면, pair: 위 표 규칙). 재접속 지연은 1초, **4102로 닫혔으면 0초**(휴대폰이 다시 들어와 3초 동안 host를 기다리는 중이기 때문, §18.6).
- 세션 중(`inSession`) 소켓에 `peer_joined`가 오면 무시한다(DO 규칙상 그 직전에 4102로 닫히므로 정상 흐름에서는 오지 않음).
- 실패 재시도: `NET_NO_INTERNET`/`RELAY_UNAVAILABLE` → `offline`, 2·4·8·16·32·60초(이후 60초 고정) 뒤 재시도. HTTP 429(`rate_limited`)도 `offline`과 같이 재시도하되 화면 문구는 `원격 대기 준비 중…`을 유지한다. `RELAY_QUOTA` → `quota`, 다음 00:00 UTC + 1분 또는 1시간 뒤 중 이른 때 재시도. 대기 중 소켓이 닫히면(4101·4102 포함) 즉시 재접속(4101이 1분에 5번 넘게 오면 60초 쉬며, 그동안 상태는 `connecting`).
- **동시 접속 수 제한**: `RelayHub`는 `connecting` 단계를 동시에 최대 4개만 진행하고 나머지는 차례를 기다린다(앱 시작·망 변경 때 IP 속도 제한 60초 30회에 걸리지 않게).
- 네트워크 변경: §7.5의 30초 IP 재계산에서 후보가 바뀌면 `offline`·`connecting`·`waiting` 링크를 모두 즉시 다시 접속한다(`inSession`은 건드리지 않음).
- 중계 기능이 꺼져 있으면(§18.3.4) `RelayHub`를 만들지 않는다.

#### 18.5.2 세션 시작 (`ServerController`)

`_handleRequest`의 업그레이드 이후 부분을 `_acceptTransport(Transport t, {required ConnRoute route, RoomKind? room})`로 뽑아 LAN과 중계가 같이 쓴다. 차이는 아래만.

- 인증 전 동시 연결 4개 제한(§6.7)은 LAN에만 적용한다. 중계는 방마다 1개라 따로 제한하지 않는다.
- **trusted 방**: `auth.mode`가 `resume`이 아니거나, `hello.s`로 얻은 기기가 그 방의 deviceId와 다르면 `error AUTH_UNKNOWN_DEVICE` + close 4001.
- **pair 방**: `auth.mode`가 `pair`가 아니면 `error AUTH_TOKEN_INVALID` + close 4001. `token` 검사(§6.5-2)를 통과하면 **바로 등록하지 않고 승인 절차(§18.5.4)** 로 간다.
- 그 밖(활성 세션 검사 §6.7, `auth_ok`, `share_info`, 감시)은 LAN과 같다. `auth_ok.hosts`/`port`도 그대로 보낸다(휴대폰이 다음에 LAN을 먼저 시도할 수 있게).
- 세션에 `route = relay`를 기록하고 상단 배지에 쓴다. LAN 세션은 `route = lan`.

#### 18.5.3 대기 중 규칙

- 대기 소켓에서는 앱 메시지를 보내지 않는다(텍스트·바이너리 모두). 세션이 시작되기 전까지 `SecureSession`의 ping도 돌지 않는다(세션 객체가 없음).
- 세션 시작 뒤에는 LAN과 같은 ping/감시(§6.6, §18.8)를 쓴다.

#### 18.5.4 원격 페어링 승인 (결정 J8)

1. pair 방 세션에서 `auth{mode:pair, token}`을 받으면 순서대로 검사한다.
   1. 토큰 검사(§6.5-2). 실패 → `error AUTH_TOKEN_INVALID` + close 4001.
   2. **활성 세션 검사(§6.7)를 미리 한다.** 다른 기기와 세션 중이면 창을 띄우지 않고 `error SESSION_BUSY` + close 4003(토큰은 그대로 둔다). 같은 기기면 통과(승인 뒤 교체).
   3. 통과하면 토큰을 **이 요청에 묶어 잠그고**(다른 요청에는 `AUTH_TOKEN_INVALID`, 5분 만료 타이머는 이 요청이 끝날 때까지 미룸) 휴대폰에 `pair_pending{timeoutSec:30}`을 보낸다. 승인 대기 중인 요청은 활성 세션이 아니다(그동안 LAN·중계의 다른 기기는 §6.7대로 연결될 수 있다).
2. W1에 디자인 §8.1 W2 창을 띄운다. 창을 앞으로 가져오고 작업 표시줄을 깜빡인다(`window_manager` 또는 Win32 `FlashWindowEx`, 구현 선택). 창에는 **확인 코드**를 보여 준다: `code = (SHA-256("fd2-confirm" || th)[0..1]를 big-endian u16으로 읽은 값) mod 10000`, 4자리 0 채움. `th`는 §6.3의 핸드셰이크 transcript hash다(양쪽이 같은 값을 가짐). Android A3도 `pair_pending`을 받으면 같은 코드를 보여 준다(디자인 §8 반영). 창 문구에 "휴대폰 화면의 확인 코드와 같은지 확인하세요"를 넣는다. `SecureSession`은 `Uint8List get transcriptHash`를 공개한다.
3. [허용] → **§6.7을 다시 검사한다.** 그사이 다른 기기가 활성화됐으면 등록하지 않고 `error SESSION_BUSY` + close 4003, 토큰 폐기·교체. 통과하면 §6.5-2의 등록과 토큰 교체 → `auth_ok`, `share_info` → 세션 활성화. 신뢰 기기에 추가되므로 그 기기의 trusted 방 `RoomLink`를 만든다.
4. [거부] → `error PAIR_REJECTED` + close 4001. 토큰은 폐기하고 새 토큰·QR을 만든다(거부된 QR 재사용 방지).
5. 30초 무응답 → `error PAIR_TIMEOUT` + close 4001, 토큰 폐기·교체.
6. 승인 대기 중 휴대폰 연결이 끊기면 창을 닫고 토큰을 폐기·교체한다.
7. 창이 떠 있는 동안 또 다른 pair 요청은 생기지 않는다(토큰이 잠겨 있으므로 `AUTH_TOKEN_INVALID`).
8. Windows의 "인증 10초" 타이머(`ServerController`, §6.7)는 `pair_pending`을 보낸 순간 취소한다. Android의 인증 대기 타이머(`connector.dart`)는 `pair_pending`을 받은 순간 35초로 다시 건다. ping/감시는 핸드셰이크 직후부터 이미 돈다(`secure_session.dart` 기존 동작)이므로 바꿀 것이 없다.
9. LAN 페어링에는 이 절차가 없다(1차와 같음).
10. 승인 대기 중 W1 휴대폰 연결 카드: QR을 그대로 두되 반투명(불투명도 0.3) 처리하고 카운트다운 자리에 "연결 요청을 확인하는 중입니다"를 보인다. 거부·시간 초과·끊김으로 끝나면 새 토큰의 QR로 바뀐다. W1에 따로 배너는 띄우지 않는다.

#### 18.5.5 신뢰 해제와 링크

- 해제(§6.8) 때 그 기기의 trusted `RoomLink`를 닫고(소켓 close 1000) 다시 만들지 않는다. 연결 중이면 지금처럼 `error AUTH_REVOKED` + close 4004(중계가 휴대폰에 4004를 그대로 전달).
- 해제된 휴대폰이 중계로 들어와도 방에 host가 없으므로 휴대폰은 `NET_PC_OFFLINE`이 된다(㉚). 같은 망이면 지금처럼 `AUTH_UNKNOWN_DEVICE`.

#### 18.5.6 W1 표시

- `ServerController`가 `Map<String deviceId, RoomLinkState>`와 pair 링크 상태를 노출한다. 신뢰 기기 카드 2줄 문구는 디자인 §8.1 표. 연결된 기기는 `route`로 `연결됨 · 직접/중계`.
- 휴대폰 연결 카드: pair 링크가 `waiting`/`inSession`이면 "다른 네트워크에서도 스캔할 수 있습니다", `offline`/`quota`/`connecting`이 10초 넘게 계속되면 "같은 WiFi에서만 스캔할 수 있습니다".

### 18.6 Android: 연결 절차 (§7.6 대체, 결정 J5, J11)

```
connect(target)                          // target: 신뢰 PC(resume) 또는 QR(pair)
 ├─ 1. LAN: 후보 hosts에 병렬 ws 접속(각 5초)                     [§7.6-2 그대로]
 │     성공 → 핸드셰이크·인증(LAN 단계는 5초) → route = lan
 │     "LAN 경로 실패"(아래 정의) → 2단계로
 │     그 밖의 실패(서버가 보낸 error/close 4001~4005) → 그 코드로 끝(중계로 넘어가지 않음)
 ├─ 2. 중계 기능 켜짐 → 중계로
 │     roomId = resume ? trustedRoomId(내 키, PC 공개키) : pairRoomId(QR token)
 │     connectRelay(role: guest, 10초, ready까지)   실패 → §18.4.4 코드로 끝
 │     peerPresent == false → peer_joined를 최대 3초 기다림, 없으면 close 1000 → NET_PC_OFFLINE
 │     핸드셰이크·인증(10초, pair_pending 받으면 그때부터 35초) → route = relay
 │     실패 → §18.4.3 "인증 완료 전" 표
 └─ 3. 중계 기능 꺼짐 → 1차 §7.6-3 판정 그대로
```

- **LAN 경로 실패**: 모든 후보의 소켓 연결 실패·시간 초과, WebSocket 업그레이드 실패(`WebSocketException`, 101이 아닌 응답), 연결은 됐으나 핸드셰이크·인증이 5초 안에 끝나지 않음, `AUTH_KEY_MISMATCH`(같은 IP에 다른 PC가 있음). 이 경우는 사용자에게 보이지 않고 중계로 넘어간다(로그 `connect_fail{stage}`는 남김).
- **시간 예산**: LAN 5초 + 중계 10초 + 상대 대기 3초 + 핸드셰이크·인증 10초 = 최대 28초(승인 대기 35초 제외). **전체 타이머 30초**(승인 대기 동안은 멈춤)가 끝나면 진행 중인 시도를 닫고 `NET_PC_OFFLINE`.
- §16.3-4의 resume 1초 뒤 자동 재시도는 **중계 기능이 꺼졌을 때만** 쓴다. 켜져 있으면 LAN 경로 실패는 재시도 없이 바로 중계로 간다.
- LAN 후보가 없으면(신뢰 PC의 `hosts`가 비었음) 1단계를 건너뛴다. pair QR의 `h`는 §5.1대로 비어 있을 수 없다(W1은 `NET_NO_LAN`이면 QR을 숨김).
- A3 문구: 1단계 "PC에 연결하는 중…", 2단계 "중계 서버로 연결하는 중…", `pair_pending`을 받으면 "PC 화면에서 [허용]을 눌러 주세요" + 남은 초(디자인 §8.2).
- pair 모드에서 `pair_pending`을 받으면 인증 대기 시간을 35초로 늘린다(PC 30초 + 여유). 그 사이 `error PAIR_REJECTED`/`PAIR_TIMEOUT`이면 그 코드, 35초가 지나면 `PAIR_TIMEOUT`.
- `auth_ok` 처리(§6.5)는 그대로다. 중계로 연결되면 "실제로 연결에 성공한 IP"가 없으므로 `hosts = auth_ok.hosts`(최대 4개)와 `port = auth_ok.port`만 저장해 다음에 LAN을 먼저 시도한다.
- 1차의 `NET_NO_WIFI`·`NET_DIFFERENT_NETWORK` 판정은 중계 기능이 꺼졌을 때만 쓴다.
- `ClientController`는 `route`를 노출한다. A4 `중계로 연결됨` 줄(디자인 §8.2)에 쓴다.
- §16.6의 "SAF 선택 창 중 끊김 → 돌아오면 자동 resume"도 위 절차 전체(LAN → 중계)를 쓴다.

#### 18.6.1 모바일 데이터 확인 (결정 J5)

- 의존성 `connectivity_plus` 추가. `route == relay`이고 `Connectivity().checkConnectivity()` 결과에 `mobile`이 있고 `wifi`·`ethernet`이 없으면 "모바일 데이터 사용 중"으로 본다.
- [가져오기]: PC 항목의 `share_info.bytes`로 확인 창(디자인 §8.2). [보내기]: 보낼 항목의 스캔 `bytes`. [계속]이면 기존 동작, [취소]면 아무것도 하지 않는다. A6 [다시 시도]도 같은 규칙.
- 판정 함수는 주입 가능하게 둔다: `ClientController({Future<bool> Function()? isOnMobileData})`(기본값은 `connectivity_plus` 사용).

### 18.7 프로토콜 v2 (결정 J9)

- `kProtocolVersion = 2`(fd_core `protocol/messages.dart` 또는 기존 상수 위치). `hello.v`, `hello_ack.v` = 2. 판정 규칙은 §5.4와 같고 숫자만 2다. v1 상대는 `hello_err PROTO_VERSION` + 4002로 끝난다(1차 앱도 v2 `hello`를 받으면 같은 응답을 한다).
- QR: `fd1://pair?v=2&…`(스킴·필드는 §5.1과 같음, `v`만 2). Android v2가 `v=1` QR을 읽으면 `QR_INVALID`가 아니라 A3 실패 `PROTO_VERSION`으로 보인다. `v`가 1·2가 아니면 `QR_INVALID`. (1차 Android가 v2 QR을 읽으면 1차 규칙대로 `QR_INVALID`가 나온다. 바꿀 수 없다.)
- 새 메시지:

| type | 방향 | 필드 | 설명 |
|---|---|---|---|
| `pair_pending` | W→A | `timeoutSec:int` | 원격 페어링 승인 대기 시작(§18.5.4). 암호화 제어 메시지 |

- 새 `error` 코드: `PAIR_REJECTED`, `PAIR_TIMEOUT`(직후 close 4001, §18.9).
- **청크 크기는 바꾸지 않는다**(256 KiB, LAN·중계 공통). 검토에서 960 KiB안을 버렸다: dart:io WebSocket은 메시지가 완성돼야 수신으로 알리므로, 느린 모바일 회선(예: 400 kbps에서 960 KiB 한 개 ≈ 20초)에서는 감시(13초)가 정상 전송을 끊김으로 판정한다. 256 KiB는 400 kbps에서 약 5.2초다.
- 요청 수 추정(참고, Free DO 요청 10만/일): 10 GB 전송 1회의 DO 수신 메시지 ≈ 청크 40,960 + ack 2,560 + progress 약 1,600 + ping 약 320 ≈ 4.5만. 수신 메시지 20:1 과금 비율이 Free 일일 한도에도 적용되는지는 **미확인**이다. 적용되지 않으면 10 GB 전송은 하루 약 2회가 한도다. 실제 소비량은 검증 때 Cloudflare 대시보드로 확인해 결과서에 적는다(§18.16-11).
- 흐름 제어(§5.5)는 그대로다(16 MiB 창, 4 MiB마다 ack).

### 18.8 끊김 감지 (결정 J7, J18, ⑥·㉗)

- 감시 판정: **마지막 프레임 수신 후 13초**가 지나면 `CONN_LOST`(지금 15초). 감시 타이머 간격은 **500 ms**(지금 1초). ping 간격은 5초 그대로. 따라서 감지는 최대 13.5초, 화면 표시까지 15초 안에 여유가 있다. LAN·중계 공통.
- 소켓 `done`/오류는 지금처럼 즉시 `CONN_LOST`(정상 4000 제외). 중계에서는 상대가 끊기면 DO가 4104 또는 상대 코드로 닫으므로 대부분 즉시 감지된다. 휴대폰 망이 통째로 사라진 경우(DO도 모름)는 감시 13초로 감지한다.
- W1 배너는 `ServerController` 상태 변경 직후 같은 프레임에 그려야 한다(§16.4). 감시 만료 → `_onSessionClosed` → `notifyListeners()` 사이에 `await`를 두지 않는다.
- `SecureSession`의 `pingInterval`/`watchdogTimeout` 생성자 인자는 그대로 두고 기본값만 바꾼다(테스트 주입 유지). 감시 간격도 인자 `watchdogTick`(기본 500 ms)으로 둔다.

### 18.9 에러 코드 (§8에 추가·변경)

| 코드 | 발생 위치 | 사용자 문구 | 처리 |
|---|---|---|---|
| `NET_NO_INTERNET` (새) | A 연결 | 인터넷에 연결되어 있지 않습니다. WiFi나 모바일 데이터를 켠 뒤 다시 시도하세요. | A3 실패 |
| `NET_PC_OFFLINE` (새) | A 연결 | PC에 연결할 수 없습니다. PC에서 앱이 실행 중인지 확인하세요. | A3 실패 |
| `RELAY_UNAVAILABLE` (새) | A 연결 / W 대기 | 중계 서버에 연결할 수 없습니다. 잠시 후 다시 시도하세요. | A3 실패 / W1 신뢰 기기 `원격 대기 안 됨 · 인터넷 연결을 확인하세요` |
| `RELAY_QUOTA` (새) | A 연결 / W 대기 | 오늘 중계 사용량을 모두 썼습니다. PC와 같은 WiFi에서 연결하거나 오전 9시 이후에 다시 시도하세요. | A3 실패 / W1 `원격 대기 안 됨 · 오늘 중계 사용량을 모두 썼습니다` |
| `PAIR_REJECTED` (새) | W→A | PC에서 연결을 거부했습니다. | close 4001, A3 실패 |
| `PAIR_TIMEOUT` (새) | W→A, A | PC에서 30초 안에 허용하지 않았습니다. QR을 다시 스캔하세요. | close 4001, A3 실패 |
| `PROTO_VERSION` (문구 변경) | 양쪽 | 앱 버전이 맞지 않습니다. 상대 기기의 앱을 최신 버전으로 업데이트하세요. | close 4002 |
| `CONN_LOST` (문구 변경) | 양쪽 | 연결이 끊어졌습니다. 네트워크 연결을 확인한 뒤 다시 연결하세요. | 처리는 그대로 |
| `NET_NO_WIFI`, `NET_DIFFERENT_NETWORK` | — | 문구 유지 | 중계 기능이 꺼졌을 때만 발생(§18.6) |

- `NET_UNREACHABLE`은 그대로 남는다(LAN 소켓은 됐지만 핸드셰이크·인증 단계가 시간 초과된 경우 등).
- W1 `NET_NO_LAN`(사설 IPv4 없음)은 그대로 QR을 숨긴다(중계만으로는 QR을 띄우지 않음).
- 디자인 §8.4 표와 문구가 같아야 한다. `CONN_LOST`·`PROTO_VERSION` 문구 변경은 디자인 §8.4에 반영한다.

### 18.10 화면 (디자인 §8)

| 화면 | 바뀌는 것 | 근거 |
|---|---|---|
| W1 상단 | 연결 시 `RouteBadge(직접/중계)` | §18.5.2 |
| W1 휴대폰 연결 카드 | "다른 네트워크에서도 스캔할 수 있습니다" / "같은 WiFi에서만…" | §18.5.6 |
| W1 신뢰 기기 카드 | 기기별 2줄 원격 상태 | §18.5.6 |
| W2 승인 창 | 새 다이얼로그 | §18.5.4 |
| A3 | 단계별 연결 중 문구, 새 실패 문구 | §18.6, §18.9 |
| A4 | `중계로 연결됨` 줄, 모바일 데이터 확인 창 | §18.6, §18.6.1 |

내비게이션(§4.1)은 바뀌지 않는다. A3에서 `pair_pending` 동안 뒤로 가기를 누르면 연결을 닫고(close 1000) A1로 돌아간다(PC 창은 §18.5.4-6으로 닫힘).

### 18.11 로그 (§11에 추가)

- 이벤트: `relay_connect{role, kind:"trusted"|"pair"}`, `relay_ready{peer}`, `relay_peer_joined`, `relay_fail{stage, http, cls, code}`(WARN), `relay_link{state}`(Windows, 상태 바뀔 때 INFO), `route{route}`(세션 시작 때 INFO), `pair_pending`, `pair_approval{result:"allow"|"reject"|"timeout"|"cancelled"}`(INFO), `mobile_data_confirm{result}`(INFO).
- 방 ID·토큰·URL 쿼리는 기록하지 않는다(마스킹 키 `room` 추가). 중계 URL은 호스트 이름까지만 DEBUG로.
- 오류 보고서(§16.1)의 가림 규칙은 그대로. `workers.dev` 호스트 이름은 가리지 않아도 된다(개인정보 아님).

### 18.12 디렉터리와 파일 변경 요약

| 파일 | 변경 |
|---|---|
| `relay/**` (새) | §18.3 |
| `packages/fd_core/lib/src/crypto/room_id.dart` (새) | §18.2 |
| `packages/fd_core/lib/src/transport/relay_transport.dart` (새) | §18.4 |
| `packages/fd_core/lib/src/protocol/messages.dart` | `PairPending`, `kProtocolVersion = 2` |
| `packages/fd_core/lib/src/protocol/error_codes.dart` | §18.9 코드 |
| `packages/fd_core/lib/src/protocol/pair_uri.dart` | `v=2`, v1 판별 |
| `packages/fd_core/lib/src/session/secure_session.dart` | 감시 13초·500 ms 인자, `transcriptHash` 공개 |
| `packages/fd_core/lib/src/log/log.dart` | 마스킹 키 `room`, 방 경로 치환(§18.16-4) |
| `app/lib/common/relay_config.dart` (새) | §18.3.4 |
| `app/lib/windows/relay_hub.dart` (새) | §18.5.1 |
| `app/lib/windows/server_controller.dart` | `_acceptTransport`, 방 종류별 인증, 승인 절차, 링크 상태 노출 |
| `app/lib/windows/main_screen.dart`, 승인 창 위젯 | 디자인 §8.1 |
| `app/lib/android/connector.dart` | §18.6 절차 |
| `app/lib/android/client_controller.dart` | `route`, 모바일 데이터 확인, `pair_pending` 처리 |
| `app/lib/android/screens/*` | A3·A4(디자인 §8.2) |
| `app/lib/ui/error_text.dart`, `app/lib/ui/widgets/route_badge.dart` (새) | §18.9, 디자인 §8 |
| `app/pubspec.yaml` | `connectivity_plus` |
| `.github/workflows/ci.yml` | `relay` 작업(§18.13) |

### 18.13 배포·빌드 구성 (결정 J14)

| 항목 | 명령 / 산출물 |
|---|---|
| 중계 의존성 | `cd relay && npm ci` |
| 중계 테스트 | `cd relay && npx vitest run --max-workers=1 --no-isolate`(DO WebSocket은 파일별 저장소 격리를 지원하지 않음) |
| 중계 타입 검사 | `cd relay && npx tsc --noEmit` |
| 중계 로컬 실행 | `cd relay && npx wrangler dev --port 8787` → 앱 `--dart-define=FD_RELAY_URL=ws://127.0.0.1:8787` |
| 중계 배포 | **사용자가 직접**: `cd relay && npx wrangler login` (처음 1회) → `npx wrangler deploy`. 출력된 `*.workers.dev` 주소를 `kDefaultRelayUrl`에 넣고 커밋 |
| CI | `ci.yml`에 `relay` 작업 추가(ubuntu, Node 22, `npm ci` → `tsc --noEmit` → vitest). Cloudflare 토큰 없이 로컬에서만 돈다. 배포 단계 없음 |
| 앱 빌드 | §14 그대로. release 빌드는 `kDefaultRelayUrl`이 채워진 상태여야 중계가 동작한다 |
| 버전 | `kProtocolVersion = 2`. 앱 `version`은 출시 브랜치 merge 때 정한다(J6) |

- `.gitignore`에 `relay/node_modules/`, `relay/.wrangler/` 추가.
- `wrangler`는 `relay/package.json`의 devDependency로 고정한다(전역 설치 불필요).

### 18.14 테스트 가능성 (테스트 담당 참고)

- fd_core: 방 ID 결정성(양쪽 같은 값, 다른 키쌍은 다른 값, 43자 b64url), `RelayTransport` 제어 메시지 걸러내기, `connectRelay`의 상태 코드 → 오류 코드 표(§18.4.4, `httpClientFactory` 주입), 확인 코드 양쪽 일치, v1/v2 판정, 감시 13초.
- **가짜 중계**: §18.3.3 규칙을 그대로 따르는 Dart 테스트용 서버(`HttpServer` + `WebSocketTransformer`)를 테스트 쪽에 두면, 같은 프로세스에서 host/guest 루프백 통합 테스트(정·역방향 전송, 승인, 거부, 시간 초과, 4104 전파)를 할 수 있다.
- 앱 주입 지점: `connectRelay`의 `httpClientFactory`, `ClientController.isOnMobileData`, `RelayHub`의 `connect` 함수와 시계(재시도 지연), `kRelayBaseUrl`(`--dart-define`), `SecureSession`의 `watchdogTimeout`/`watchdogTick`.
- Worker: `@cloudflare/vitest-pool-workers`의 `SELF.fetch`로 업그레이드·400·404·426·429, 두 소켓 전달, role 교체 4101, 1009, 4103, close code 전파(4000~4005 그대로, 그 밖 4104). 저장소·`console` 미사용은 소스 검사로.
- 실기기 검증(㉓~㉚)은 J13 방식: adb `svc wifi disable`/`enable`, 비행기 모드(`cmd connectivity airplane-mode enable`), QR 촬영은 사람이 돕는다.

### 18.15 보안 설계 요약 (§6.10에 추가)

| 위협 | 대응 |
|---|---|
| 중계(Cloudflare)의 도청·변조 | E2E AES-GCM, 정적 키 인증(§6.3). 중계는 암호문만 전달 |
| QR 사진만으로 신뢰 방 접근 | 신뢰 방 ID는 두 기기 비밀키가 있어야 계산됨(§18.2). QR에는 공개키만 있음 |
| QR 사진 유출 → 원격 페어링 | PC 승인 창 30초 + 양쪽 4자리 확인 코드(§18.5.4), 토큰 1회·5분, 거부·시간 초과 시 토큰 교체. 기기 이름은 상대가 정하는 값이라 신뢰하지 않는다 |
| 해제된 기기의 원격 접속 | 해제 즉시 방에서 나감 → host 없음(`NET_PC_OFFLINE`). 들어와도 resume 인증에서 거부 |
| 공개 중계 악용(무료 통로) | 방 2소켓, 1 MiB 상한, 상대 없는 방 메시지 차단, IP당 접속 60초 30회(§18.3) |
| Free 한도 소진(우연·고의) | `RELAY_QUOTA` 안내, LAN은 계속 동작. 유료 전환 없음(J15) |
| 중계 쪽 개인정보 | 저장·로그 없음, 관측성 꺼짐(§18.3.1) |

### 18.16 설계 검토 반영 세부 규칙 (2026-11-24)

맥락 없는 검토자가 §18만 읽고 24건(상 6, 중 10, 하 8)을 지적했다. 본문에 직접 반영한 것: role 교체와 4102(§18.3.3), retired 소켓(§18.3.3), 인증 전 close 해석(§18.4.3), 청크 변경 철회(§18.7), pair 링크 수명(§18.5.1), 승인 전후 §6.7 검사와 확인 코드(§18.5.4), 연결 시간 예산과 LAN 경로 실패 정의(§18.6), TLS 분류(§18.4.4), `connectRelay` 경계(§18.4.1), 재접속 분산(§18.5.1), ⑦ 대체 문장(§18.0). 나머지는 아래.

**1. LAN 단계 인증 시간.** §18.6의 "LAN 단계 핸드셰이크·인증 5초"는 중계 기능이 켜졌을 때만이다. 꺼져 있으면 1차대로 10초.

**2. 신뢰 기기 카드 표시 우선순위(W1, 디자인 §8.1 표 보완).** 기기마다 위에서부터 처음 맞는 줄을 쓴다.

| 순서 | 조건 | 표시 |
|---|---|---|
| 1 | 현재 활성 세션의 deviceId가 이 기기 | `연결됨 · 직접` / `연결됨 · 중계`(세션 `route`) |
| 2 | 이 기기의 링크가 `quota` | `원격 대기 안 됨 · 오늘 중계 사용량을 모두 썼습니다` |
| 3 | 링크가 `offline`이고 그 상태가 10초 넘게 계속됨 | `원격 대기 안 됨 · 인터넷 연결을 확인하세요` |
| 4 | 링크가 `waiting`, 또는 `inSession`(아직 인증 전) | `원격 대기 중` |
| 5 | 그 밖(`connecting`, 10초 안의 `offline`, 4101 휴식 중) | `원격 대기 준비 중…` |

- 원격 페어링 직후처럼 세션은 pair 방에서 진행 중이고 새 trusted 링크가 `connecting`이어도 1번이 먼저다.
- 휴대폰 연결 카드의 pair 링크 문구(§18.5.6)도 같은 10초 규칙을 쓴다: 처음 10초는 "다른 네트워크에서도 스캔할 수 있습니다"를 그대로 보인다.

**3. Windows의 버전 불일치 표시(㉛).** Windows가 `hello.v != 2`를 받으면(LAN·중계 모두) `hello_err PROTO_VERSION` + 4002를 보내고, W1 상단에 InfoBanner(warning) "앱 버전이 맞지 않는 휴대폰이 연결을 시도했습니다. 휴대폰의 앱을 최신 버전으로 업데이트하세요."를 10초 보인다(같은 배너가 떠 있으면 시간만 다시 셈). 인증 전 실패이지만 이 경우만 예외로 배너를 띄운다. 디자인 §8.4 표에 이 문구를 더한다.

**4. 방 ID 유출 방지(로그·보고서).** `FdLog`가 기록하는 모든 문자열 값(메시지, 예외 `toString()`, 스택 포함)과 E1 보고서 본문에서 정규식 `/v1/room/[A-Za-z0-9_-]{43}`을 `/v1/room/***`로 바꾼다. 키 이름 마스킹(`room`)과 별개로 적용한다. 테스트: 방 URL이 든 `SocketException`을 로그·보고서에 넣으면 43자 방 ID가 남지 않는다.

**5. 세션 중 한도 초과.** 세션 중에 Cloudflare 한도로 소켓이 닫히면 close code로는 구별할 수 없으므로 `CONN_LOST`로 처리한다(그 다음 연결 시도에서 `RELAY_QUOTA`가 보인다). 별도 처리는 하지 않는다.

**6. 한도 판정의 미확인 사항.** 다음은 Cloudflare 문서로 확인하지 못했다. 구현은 §18.3.2·§18.4.4 규칙대로 하고, 검증 단계(또는 배포 직후) 오케스트레이터가 확인해 결과서에 적는다: (a) DO 한도 초과 예외 메시지의 문구, (b) Error 1027의 HTTP 상태 코드(429·503이 아니면 §18.4.4에 그 코드를 더하는 보완 대상), (c) 수신 메시지 20:1 비율의 Free 한도 적용 여부. ㉜는 테스트(가짜 응답)로만 판정한다.

**7. 테스트 주입 지점(§18.14 보완).**
- Android `connect`: `Duration lanTimeout`, `relayTimeout`, `peerWait`(3초), `authTimeout`, `pairApprovalTimeout`(35초), `overallTimeout`(30초), `Future<RelayTransport> Function(...) connectRelayFn`. 모두 기본값 있는 인자.
- `connectRelay`: `httpClientFactory`(DNS 실패·TLS 실패·상태 코드를 가짜로 재현), `Random`(키 생성).
- Windows `RelayHub`: `connectRelayFn`, `Clock`/`Future<void> Function(Duration) delay`(재시도 지연), `int maxConcurrentConnects`, 망 변경 트리거 `Stream<void> networkChanges`(기본은 §7.5 재계산에서 발생).
- `ServerController`: 승인 창 대기 시간 `Duration pairApprovalTimeout`(기본 30초)과 승인 결과를 주는 콜백 `Future<PairDecision> Function(PairRequest) askApproval`(기본은 W2 창; 위젯 테스트에서 바꿔 끼움).
- `ClientController.isOnMobileData`(§18.6.1).

**8. Worker 테스트에서 한도 초과 재현.** `index.ts`는 DO 호출을 `env.ROOM.get(id).fetch(req)`로 하고, 예외를 잡아 §18.3.2 응답으로 바꾸는 부분을 `export function relayErrorResponse(e: unknown): Response`로 분리한다. 테스트는 이 함수를 직접 부른다(예외 메시지에 `exceeded`가 있으면 503 `quota`). 실제 한도 초과는 재현하지 않는다.

**9. Worker 금지 패턴(㉝ 소스 검사).** `relay/src/**/*.ts`에 다음 문자열이 없어야 한다: `ctx.storage`, `state.storage`, `this.storage`, `.sql`, `KVNamespace`, `D1Database`, `R2Bucket`, `AnalyticsEngine`, `console.`, `setTimeout`, `setInterval`, `setAlarm`. 그리고 `wrangler.toml`에 `[observability]`의 `enabled = false`, `[observability.logs]`의 `enabled = false`·`invocation_logs = false`가 있어야 한다.

**10. §10과의 관계.** §10의 `wss://<worker>/room/<roomId>` 표기는 §18.3.2의 `/v1/room/<roomId>?role=…`로 대체된다.

**12. 승인 대기 중 두 번째 페어링 요청(2026-11-24, 보완 1차에서 확인).** §18.5.4-7의 "토큰이 잠겨 있으므로 `AUTH_TOKEN_INVALID`"는 두 번째 요청이 **LAN**으로 올 때만 일어난다. 두 번째 휴대폰이 **같은 pair 방(중계)**에 들어오면 §18.3.3에 따라 중계가 첫 guest를 4101, host를 4102로 닫는다. 그러면 §18.5.4-6(대기 중 끊김)이 적용되어 승인 창이 닫히고 토큰이 교체되며, host는 새 토큰의 pair 방으로 옮긴다. 두 번째 휴대폰은 옛 방에 host가 없으므로 페어링되지 않는다(`NET_PC_OFFLINE` 등). 결과: 원격으로 동시에 스캔하면 둘 다 실패하고 사용자는 새 QR로 다시 스캔한다. 보안상 문제는 없다(누구도 승인 없이 등록되지 않음).

**11. 결과서 기록 항목(오케스트레이터).** 검증 때 Cloudflare 대시보드의 DO 요청 수로 "㉔ 전송 1회의 요청 소비량"과 중계 전송 속도(참고 목표 2 MB/s, J17)를 결과서에 적는다.
