# FolderDownload 설계서 (1차)

작성일: 2026-11-16 · 입력 문서: `00-결정사항.md`, `FolderDownload_기획서.md`, `FolderDownload_디자인.md`

이 문서와 `FolderDownload_디자인.md`를 함께 읽으면 1차를 구현할 수 있다. 화면 배치, 토큰 값, 위젯 사양, 문구 형식은 **디자인 문서가 기준**이다. 동작(버튼 활성 조건, 내비게이션, 상태 전이)은 이 문서 §4.1과 §7.7이 기준이다. 2차와 3차는 "확장 지점"만 정의한다.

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
| W1 | Windows | 메인(단일 페이지) | 앱 실행 | 서버 상태, QR, 공유 폴더, 전송, 신뢰 기기 | 디자인 §3 |
| A1 | Android | 홈(기기 목록) | 앱 실행 | 신뢰 기기 없음/있음 | 디자인 §4 A1 |
| A2 | Android | QR 스캔 | A1에서 [QR 스캔] | 카메라 권한, 인식 | A2 |
| A3 | Android | 연결 중 / 실패 | QR 인식 또는 기기 탭 | connecting, failed(code) | A3 |
| A4 | Android | 연결됨(전송 준비) | 인증 성공 | share_info, 저장 위치, 여유 공간 | A4 |
| A5 | Android | 전송 중 | [가져오기] | 진행률 | A5 |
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

모든 제어 메시지는 `{"type": "..."}`을 포함한다. 방향은 W = Windows(송신 측, 서버), A = Android(수신 측, 클라이언트)이다.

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
- 2차: `RelayTransport`(wss://<worker>/room/<roomId>)를 추가할 뿐 `SecureSession` 이후 계층은 바꾸지 않는다. 방 ID와 입장 인증은 2차 설계에서 다룬다(결정사항 D6). 프레임 최대 크기 1 MiB는 DO 한도 안에 든다.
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
| 2차 | `RelayTransport` 추가, Cloudflare Worker + Durable Object(`relay/`), 연결 시 LAN 실패 → 중계 폴백. 방 ID = HKDF(두 기기 정적 공개키를 사전순으로 이어 붙인 값), 입장 시 기기 키로 챌린지를 증명, 중계는 E2E 암호문만 전달 | `SecureSession`, 메시지, `Sender`/`Receiver`, 저장소 |
| 3차 | Android `SafFileSource`(폴더 또는 파일 선택), Windows `LocalDirDestStore` + 저장 폴더 선택 UI, 방향 협상 메시지 `send_offer` 추가 | 프레임, 암호, 매니페스트/파일 메시지 |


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
