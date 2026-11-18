# FolderDownload 테스트 결과서

작성: 2026-11-18 09:46 (KST) · 기준: `docs/FolderDownload_테스트설계서.md` TC-01~TC-74, `docs/FolderDownload_설계서.md` §0

제품 코드는 수정하지 않았다. 실패 테스트는 단언을 낮추지 않고 유지했다.

## 1. 실행 환경

| 항목 | 값 |
|---|---|
| OS | Windows 10, Git Bash |
| Flutter | 3.50.0 (stable, revision ab2912035e) |
| Dart | 3.14.0 |
| Visual Studio C++ | 있음 (`flutter build windows` 성공) |
| Android SDK | 있음. 기기 미연결. 앱 GUI는 실행하지 않음 |
| 로그 | `.l-stack/test_run.log` |

## 2. 실행 명령과 일시

```bash
bash tool/test_all.sh
```

- 시작: 2026-11-18T09:45:21+09:00
- 종료: 2026-11-18T09:46:44+09:00
- 스크립트 종료 코드: 1

단계가 실패해도 다음 단계를 계속 돌리고, 하나라도 실패하면 0이 아닌 코드로 끝난다.

## 3. 단계별 결과

| 단계 | 명령 | 결과 | 시간 |
|---|---|---|---|
| analyze_fd_core | `dart analyze --fatal-infos` (`packages/fd_core`) | PASS | 2s |
| analyze_app | `flutter analyze --fatal-infos` (`app`) | PASS | 14s |
| dart_test | `dart test --reporter=compact` (`packages/fd_core`) | FAIL | 25s |
| flutter_test | `flutter test --reporter=compact` (`app`) | FAIL | 23s |
| build_apk | `flutter build apk --debug` | PASS | 8s |
| build_windows | `flutter build windows --debug` | PASS | 11s |

APK: `app/build/app/outputs/flutter-apk/app-debug.apk`. Windows: `app/build/windows/x64/runner/Debug/folder_download.exe`.

Gradle이 `cryptography_flutter`의 Kotlin Gradle Plugin 적용을 경고했다. 이번 빌드는 성공했다. 이후 Flutter에서는 빌드가 막힐 수 있다.

## 4. TC별 결과

계층은 설계서 기준이다. 같은 TC를 여러 파일이 나누면 대표 테스트를 적고, 공식 실행에서 하나라도 실패하면 FAIL이다.

| TC | 계층 | 결과 | 테스트 | 비고 |
|---|---|---|---|---|
| TC-01 | L1 | PASS | `packages/fd_core/test/tc_core_test.dart` PairUri round trip | k 32B, t 16B, h 4, v=1 |
| TC-02 | L1 | PASS | 같은 파일 invalid URI | 스킴, v=2, k 31B, t 빈 값, h 빈 값 → `QR_INVALID` |
| TC-03 | L3 | PASS | `app/test/tc_widgets_test.dart` listening shows QR | `QrImageView`, 카운트다운, `IP:포트`. `NET_NO_LAN`이면 QR 없음 |
| TC-04 | L1 | PASS | `app/test/tc_server_test.dart` expired token is rotated | 만료 시각을 과거로 두고 1초 틱으로 교체·이전 토큰 거부를 확인. IP 후보 변경 시 토큰 유지는 아래 미검증 |
| TC-10 | L1 | PASS | `tc_core_test.dart` both sides derive the same keys | sW가 다르면 키도 다름 |
| TC-11 | L1 | PASS | `tc_core_test.dart` replay, skipped counter | 건너뜀, 재전송, 태그 변조 거부 |
| TC-12 | L2 | PASS | `tc_server_test.dart` pair adds the device | 신뢰 목록 추가, 토큰 교체, `share_info` |
| TC-13 | L2 | PASS | 같은 파일 same token cannot pair twice | `AUTH_TOKEN_INVALID`, 첫 세션 유지 |
| TC-14 | L2 | PASS | 같은 파일 expired token | `AUTH_TOKEN_INVALID` |
| TC-15 | L2 | FAIL | 같은 파일 resume accepts a trusted device | 공식 스위트에서 미처리 `FdError(CONN_LOST)`. 파일 단독 실행에서는 통과한 적 있음 |
| TC-16 | L2 | PASS | 같은 파일 wrong server static key | `AUTH_KEY_MISMATCH` |
| TC-17 | L2 | PASS | 같은 파일 second device is busy | 다른 기기 4003, 같은 기기 4005 후 새 세션 |
| TC-18 | L2 | PASS | `tc_core_test.dart` close code table + `tc_server_test.dart` revoke | 4000~4005, 1001/1011→`CONN_LOST`, hello v=2→4002 `PROTO_VERSION`, 신뢰 해제 4004. 직전 병렬 실행 한 번은 4001+error가 `AUTH_KEY_MISMATCH`로 떨어짐 |
| TC-19 | L3 | PASS | `tc_widgets_test.dart` connected labels | W1 `연결됨: Pixel 8`, A4 `연결됨` + PC 이름 |
| TC-20 | L1 | PASS | `tc_transfer_test.dart` scanner order | 파일 먼저, 이름순, 빈 폴더, 0B, 한글, 제외 집계 |
| TC-21 | L1 | PASS | 같은 파일 links and junctions | 링크/정션이 매니페스트에 없음 |
| TC-22 | L1 | PASS | `tc_core_test.dart` root name rules | `D:\` → `Drive_D`, 빈 이름 → `PC_Folder` |
| TC-23 | L2 | PASS | `tc_server_test.dart` selecting a folder | `scanning` 다음 `ready` |
| TC-24 | L2 | PASS | 같은 파일 manifest_req rescans | 새 shareId, 옛 id는 `SHARE_CHANGED`이고 세션 유지, 전송 중 폴더 변경 거부 |
| TC-30 | L3 | FAIL | `tc_widgets_test.dart` pickTree fills A4 | label과 저장 경로는 표시. 여유 공간 문구가 갱신되지 않음 |
| TC-31 | L1 | FAIL | `app/test/tc_saf_test.dart` | 캐시·대소문자 stat·`DEST_NO_PERMISSION`은 통과. createFile/rename 이름 불일치는 예외 없음 |
| TC-40 | L2 | PASS | `tc_transfer_test.dart` full tree copy | 20MiB+1, 256KiB, 빈 폴더, 한글. 경로·크기·SHA-256 일치, `completed` |
| TC-41 | L2 | PASS | 같은 파일 second copy skips | `ok=0`, skipped, `completed` |
| TC-42 | L2 | PASS | 같은 파일 copy keeps the original | `a (1).txt`, 확장자 없음, 점 파일 |
| TC-43 | L2 | PASS | 같은 파일 overwrite replaces only after the hash matches | 덮어쓰기 교체. 해시 불일치 시 기존 파일 유지 |
| TC-44 | L2 | PASS | 같은 파일 file/directory name collisions | `x (1)/`, `y (1)` |
| TC-45 | L1 | PASS | `tc_core_test.dart` validateRelPath + `tc_transfer_test.dart` failed directory | `..`, 절대경로, `\`, `:`, 제어문자, 255B 초과. 디렉터리 실패 시 자손 실패 |
| TC-46 | L2 | PASS | `tc_transfer_test.dart` hash mismatch retries once | 요청 2회, `partial`, 임시 파일 없음 |
| TC-47 | L2 | PASS | 같은 파일 changed source file | `FILE_CHANGED`, 나머지 계속 |
| TC-48 | L2 | PASS | 같은 파일 manifest pages | 2500엔트리, 페이지 ≤1000, JSON ≤512KiB |
| TC-49 | L1 | PASS | 같은 파일 outcome table | completed / partial / failed / 파일 0개 completed |
| TC-50 | L1 | PASS | `tc_core_test.dart` progress fraction + `tc_transfer_test.dart` processed bytes | skip·수신 중 바이트 포함, 재시도 시 currentReceived 0, totalBytes=0 식 |
| TC-51 | L2 | FAIL | `tc_transfer_test.dart` progress messages arrive about every 500 ms | 간격 746ms. 허용 300~700ms |
| TC-52 | L2 | PASS | `tc_watchdog_test.dart` silent peer | 운영 15초 감시로 `CONN_LOST`. 짧은 타임아웃 주입 지점 없음 |
| TC-53 | L2 | PASS | `tc_transfer_test.dart` server socket drop + `tc_server_test.dart` dropping the socket | 클라이언트 `failed(CONN_LOST)`, `.fdtmp-*` 없음. 서버 `listening` |
| TC-54 | L2 | PASS | `tc_transfer_test.dart` cancel stops chunks + 서버 cancel | `cancelled`, 취소 후 청크 없음, 임시 파일 삭제, 서버 `connected` |
| TC-55 | L2 | PASS | `tc_transfer_test.dart` withheld acks | 미확인 바이트 ≤ 16MiB, 창 직전까지 송신 |
| TC-56 | L3 | PASS | `tc_widgets_test.dart` W1 and the progress view | W1과 `TransferProgressView`(A5가 그대로 사용)에 %, 파일 수, 바이트, 속도. A6에 `CONN_LOST` 문구 |
| TC-60 | L1 | PASS | `app/test/tc_connector_test.dart` different /24 | `NET_DIFFERENT_NETWORK`. WiFi IP는 MethodChannel 가짜 |
| TC-61 | L1 | PASS | 같은 파일 same /24 | 같은 /24 → `NET_UNREACHABLE`, IP null → `NET_NO_WIFI` |
| TC-62 | L2 | PASS | 같은 파일 closed and unroutable / live host | 닫힌 127.0.0.1:1과 `192.0.2.1`이 약 5초 안에 실패. 살아 있는 호스트를 사용 |
| TC-63 | L3 | PASS | `tc_widgets_test.dart` A3 shows each error text | 코드별 문구, [다시 시도], [QR 다시 스캔] |
| TC-70 | L1 | FAIL | `tc_log_test.dart` secrets are masked | 비밀·deviceId 축약은 됨. INFO에 경로가 남음. 5MiB 순환 5개 파일 테스트는 통과 |
| TC-71 | L1 | PASS | `app/test/tc_json_store_test.dart` atomic write | `.tmp`가 본문을 덮지 않음, 모르는 version은 `.bak`, `conflictPolicy` 없으면 `copy` |
| TC-72 | L3 | FAIL | `tc_widgets_test.dart` overwrite needs confirmation | 기본값은 사본. [취소] 후 유지. [사용] 뒤에도 정책이 `copy`. ListTile 잉크 단언도 발생 |
| TC-73 | L1 | PASS | `tc_core_test.dart` all-zero DH | `PROTO_BAD_FRAME` |
| TC-74 | L4 | PASS | `tool/test_all.sh` | analyze 0건, APK·Windows 디버그 빌드 성공 |

집계: PASS 41, FAIL 6, 검증 이관 0, 테스트 불가 0 (TC 상태 기준). TC-04의 IP 갱신 절은 주입 지점이 없어 스크립트로 닫지 못했다. 화면·기기 확인은 TC 실패가 아니라 §5의 검증 이관이다.

설계서에 없는 추가 테스트 `dispose while a session is live must not touch the controller`도 실패했다. flutter test 단계 실패에 포함된다.

## 5. 필수 통과 ①~⑦

| 항목 | 스크립트로 확인된 범위 | 검증 단계로 넘길 범위 |
|---|---|---|
| ① QR | URI 왕복·거부, W1에 QR·카운트다운·`IP:포트`, 만료 시 토큰 교체와 이전 토큰 거부 | 실제 Windows 창에 QR이 보이는지. IP 후보만 바뀔 때 토큰이 유지되는지는 주입 지점이 없어 미검증 |
| ② 페어링·연결 상태 | 키 유도, 프레임, pair/resume/busy/revoke, W1·A4 문구. **TC-15는 공식 스위트에서 FAIL** | 카메라로 QR을 읽는 동작 |
| ③ Windows 폴더 | 스캐너, 루트 이름, `share_info`, 재스캔, 전송 중 폴더 잠금 | 폴더 선택 창 조작 |
| ④ Android 저장 폴더 | 가짜 채널로 pickTree의 label·경로는 확인. **여유 공간(TC-30)과 이름 불일치(TC-31) FAIL** | SAF 선택 창과 Kotlin 채널의 실제 동작 |
| ⑤ 전체 구조 복사 | 루프백에서 상대경로·크기·SHA-256, 충돌, 해시 재시도, 페이지 분할, 결과 판정 | SAF에 실제로 쓰는 동작 |
| ⑥ 진행률·끊김 | 진행률 식, 취소, 16MiB 창, 소켓 종료 시 `CONN_LOST`와 임시 파일 삭제, W1/A5 표시, 15초 감시. **500ms±200ms(TC-51) FAIL** | 실제 네트워크를 끊었을 때 화면 배너 |
| ⑦ 다른 네트워크 | 서브넷 판정, 닫힌 포트·TEST-NET-1의 약 5초 실패, 살아 있는 호스트 선택, A3 문구·버튼 | 실제 다른 WiFi나 모바일 데이터 |

필수 통과 ①~⑦을 스크립트만으로 모두 닫지는 못했다. FAIL이 ②④⑥에 있고, ①의 토큰 유지 절과 실제 창·카메라·SAF·네트워크 차단은 검증 단계다.

## 6. 실패 목록 (보완 단계 입력)

### TC-15 `FdError(CONN_LOST)`가 테스트 밖으로 새어 나옴

- 관찰: resume 테스트 도중 `ServerController._handleAuth`의 `session.send(AuthOk)`가 `FdError(CONN_LOST)`를 던지고, listen 콜백이 잡지 않아 테스트가 실패했다.
- 기대: 상대가 이미 닫혔으면 전송 실패를 삼키거나 세션 종료로만 처리하고, 프로세스가 미처리 오류를 내지 않는다.
- 의심: `app/lib/windows/server_controller.dart:260` (`await session.send`), 호출부는 `_handleRequest`의 listen 콜백(`:135` 근처). `SecureSession.send`는 닫힌 세션에 `Future.error`를 반환한다(`packages/fd_core/lib/src/session/secure_session.dart:301`).
- 파일만 따로 돌리면 통과한 적이 있다. 병렬 스위트에서 재현됐다.

### TC-30 여유 공간이 갱신되지 않음

- 관찰: 가짜 `pickTree` 뒤 label `내장 저장공간/Pictures`와 `저장 경로:`는 보인다. `여유 공간 1.5 KB`는 없다.
- 기대: A4에 label, 저장 경로, 여유 공간이 함께 표시된다.
- 의심: `app/lib/android/screens/ready_screen.dart:86`에서 `free`를 `ListenableBuilder` 밖에서 읽고, `:168`에서 그 값을 쓴다. 컨트롤러가 알려도 State가 다시 build되지 않으면 여유 공간은 처음 값(null → `-`)에 남는다.
- 이 단언에서 멈춰 `hasPermission=false`일 때 `lastTreeUri`를 지우는 뒷부분은 이번 공식 실행에서 도달하지 못했다. `ClientController.init`에는 그 분기가 있다.

### TC-31 createFile/rename 이름 불일치를 무시

- 관찰: 가짜 채널이 요청과 다른 이름을 돌려줘도 `openWrite`는 `_SafWriter`를 반환하고 `rename`은 성공한다.
- 기대: `FILE_WRITE_FAILED` (테스트 설계서 TC-31, 설계서 §9.3).
- 의심: `app/lib/android/saf_dest_store.dart` `openWrite`(`:100` 근처)와 `rename`(`:108` 근처). 반환 `name`을 요청과 비교하지 않는다.
- 같은 파일의 경로 캐시, `.fdtmp-*` 삭제, 대소문자 무시 `stat`, `SecurityException` → `DEST_NO_PERMISSION`은 통과했다.

### TC-51 progress 간격이 ±200ms를 넘음

- 관찰: 서버에 도착한 `progress` 간격이 746ms (직전 실행 742ms, 766ms).
- 기대: 500ms ± 200ms, 단조 증가, 마지막 값이 총계와 일치. 간격 단언에서 먼저 실패했다.
- 의심: `packages/fd_core/lib/src/transfer/receiver.dart:131`의 250ms 타이머와 `:527`의 500ms 게이트. 틱이 임계값 직전에 오면 다음 송신까지 약 750ms가 된다. 주입할 주기 상수가 없다.

### TC-70 INFO 로그에 파일 경로

- 관찰: INFO 줄에 `"path":"secret-folder/a.jpg"`가 있다. `token`/`key`/`priv`/`secret`은 `***`, deviceId는 `3fa2…ef`로 줄었다.
- 기대: 파일 경로는 DEBUG에서만 기록 (설계서 §11).
- 의심: `packages/fd_core/lib/src/log/log.dart` `_sanitize`(`:75` 근처). 레벨을 보지 않고 `path`를 그대로 넣는다. `_write`도 INFO에서 path 키를 빼지 않는다.
- 5MiB 순환으로 최대 5개 파일을 유지하는 테스트는 통과했다.

### TC-72 덮어쓰기 확인 후 저장되지 않음

- 관찰: 기본 선택은 사본. [취소] 뒤에는 `copy`가 유지된다. [사용] 뒤 `controller.conflictPolicy`가 여전히 `copy`. 동시에 Flutter가 `ListTile`이 배경 있는 `DecoratedBox` 안에 있어 잉크가 가려진다고 단언했다.
- 기대: [사용] 후 `overwrite`가 저장된다. 설정 화면이 프레임워크 단언 없이 그려진다.
- 의심: `app/lib/ui/widgets/section_card.dart:22`의 배경 `Container`와 `app/lib/android/screens/settings_screen.dart:38`의 `RadioListTile`. 단언이 탭 처리를 끊었을 수 있다. 정책 값이 메모리에서도 바뀌지 않았다.

### 추가: dispose 이후 `notifyListeners`

- 관찰: 연결이 살아있는 컨트롤러를 `dispose`하면 `Bad state: A ServerController was used after being disposed.`
- 기대: dispose 이후 세션 종료 콜백이 리스너를 부르지 않는다.
- 의심: `app/lib/windows/server_controller.dart:317` `_onSessionClosed`의 `notifyListeners`. `dispose`(`:407`)가 세션 close를 기다리지 않는다.
- TC 본문 테스트는 dispose 이후 알림을 무시하는 테스트 서브클래스를 써서 프로토콜 단언을 측정했다. 제품 버그는 위 추가 테스트가 잡고 있다.

### 미검증 (테스트 불가, 제품 수정 없이 닫을 수 없음)

- TC-04 후반: IP 후보가 바뀌어 QR만 갱신될 때 토큰이 유지되는지. `netCandidates()`와 `ServerController._refreshHosts`에 주입 지점이 없다. 만료·폐기·이전 토큰 거부는 공개 `tokenExpiry`와 1초 틱으로 확인했다.
- TC-52: `SecureSession`의 감시 시간(`secure_session.dart:166-169`)이 상수라 짧은 값을 넣을 수 없다. 동작 자체는 15초 테스트로 통과했다.
- TC-60~62: `connectToHost`에 연결 함수 인자가 없다. WiFi IP 채널을 가짜로 두고 실제 소켓으로 확인했다. 타임아웃 5초도 상수다.

## 7. 검증 이관 (기기·창 조작)

스크립트로 대체하지 않는다.

- Windows 창의 QR, 폴더 선택 창, 진행률, 끊김 배너
- Android 카메라 스캔, SAF 선택 창, SAF 실제 쓰기, 실제 WiFi 단절, 다른 네트워크

## 8. 재테스트 1 (보완 1차 이후)

작성: 2026-11-18 11:23 (KST). 기준은 그대로 `docs/FolderDownload_테스트설계서.md` TC-01~TC-74. 제품 코드는 수정하지 않았고 커밋하지 않았다. 1차 결과(§1~§7)는 이력으로 남긴다.

구현자가 주입 지점을 넣은 뒤 테스트 단언을 낮춘 곳이 있어, 테스트 파일만 되돌리거나 보강했다.

- `app/test/tc_server_test.dart` TC-04 후반: QR 문자열의 토큰 바이트와 만료 시각이 그대로인지 확인.
- `packages/fd_core/test/tc_watchdog_test.dart` TC-52: 침묵 시작 시각부터 잰다.
- `app/test/tc_connector_test.dart` TC-62: 실제 소켓 실패 케이스를 복원.

### 8.1 실행

```bash
bash tool/test_all.sh
```

- 시작: 2026-11-18T11:21:39+09:00
- 종료: 2026-11-18T11:22:53+09:00
- 종료 코드: 0
- 로그: `.l-stack/test_run.log` (이 실행으로 덮였다)

| 단계 | 결과 | 시간 |
|---|---|---|
| analyze_fd_core | PASS | 2s |
| analyze_app | PASS | 16s |
| dart_test | PASS (52) | 26s |
| flutter_test | PASS (35) | 11s |
| build_apk | PASS | 9s |
| build_windows | PASS | 10s |

흔들림 확인으로 `packages/fd_core`의 `dart test`와 `app`의 `flutter test`를 공식 실행 직후 한 번 더 돌렸다. 각각 52, 35 모두 통과. 간헐 실패는 없었다.

### 8.2 TC별 결과

| TC | 계층 | 결과 | 비고 |
|---|---|---|---|
| TC-01 | L1 | PASS | PairUri 왕복 |
| TC-02 | L1 | PASS | 잘못된 URI → `QR_INVALID` |
| TC-03 | L3 | PASS | QR, 카운트다운, `IP:포트`, `NET_NO_LAN` |
| TC-04 | L1 | PASS | 만료 교체·이전 토큰 거부. IP 변경 시 QR 토큰·만료 시각 유지 |
| TC-10 | L1 | PASS | 키 유도 |
| TC-11 | L1 | PASS | 재전송·건너뜀·태그 변조 |
| TC-12 | L2 | PASS | pair, 신뢰 목록, 토큰 교체, `share_info` |
| TC-13 | L2 | PASS | 같은 토큰 재사용 거부 |
| TC-14 | L2 | PASS | 만료 토큰 |
| TC-15 | L2 | PASS | resume `auth_ok` / `AUTH_UNKNOWN_DEVICE`. 인증 중 종료 회귀도 통과 |
| TC-16 | L2 | PASS | `AUTH_KEY_MISMATCH` |
| TC-17 | L2 | PASS | busy / 같은 기기 교체 |
| TC-18 | L2 | PASS | close 코드 표, hello v=2, revoke |
| TC-19 | L3 | PASS | W1·A4 연결 문구 |
| TC-20 | L1 | PASS | 스캐너 순서·제외 |
| TC-21 | L1 | PASS | 링크·정션 제외 |
| TC-22 | L1 | PASS | 루트 이름 |
| TC-23 | L2 | PASS | `scanning` → `ready` |
| TC-24 | L2 | PASS | 재스캔, `SHARE_CHANGED`, 전송 중 잠금 |
| TC-30 | L3 | PASS | label, 저장 경로, 여유 공간, 권한 거부 시 URI 삭제 |
| TC-31 | L1 | PASS | 캐시·정리·대소문자 stat, 이름 불일치 `FILE_WRITE_FAILED`, `DEST_NO_PERMISSION` |
| TC-40 | L2 | PASS | 경로·크기·SHA-256, `completed` |
| TC-41 | L2 | PASS | 재실행 skip, `ok=0` |
| TC-42 | L2 | PASS | 사본 이름 규칙 |
| TC-43 | L2 | PASS | 덮어쓰기, 해시 불일치 시 보존 |
| TC-44 | L2 | PASS | 파일/디렉터리 이름 충돌 |
| TC-45 | L1 | PASS | 경로 거부, 디렉터리 실패 시 자손 실패 |
| TC-46 | L2 | PASS | 1회 재시도, `partial`, 임시 파일 없음 |
| TC-47 | L2 | PASS | `FILE_CHANGED`, 나머지 계속 |
| TC-48 | L2 | PASS | 페이지 ≤1000, JSON ≤512 KiB |
| TC-49 | L1 | PASS | 결과 판정표 |
| TC-50 | L1 | PASS | 진행률 식 |
| TC-51 | L2 | PASS | 300~700 ms, 단조 증가, 마지막 값 = 총계 |
| TC-52 | L2 | PASS | 주입 1초 감시 후 `CONN_LOST` |
| TC-53 | L2 | PASS | `failed(CONN_LOST)`, 임시 파일 없음, 서버 `listening` |
| TC-54 | L2 | PASS | 취소, 청크 중단, 서버 `connected` |
| TC-55 | L2 | PASS | 미확인 ≤ 16 MiB |
| TC-56 | L3 | PASS | %, 파일 수, 바이트, 속도, `CONN_LOST` 문구 |
| TC-60 | L1 | PASS | `NET_DIFFERENT_NETWORK` |
| TC-61 | L1 | PASS | `NET_UNREACHABLE`, `NET_NO_WIFI` |
| TC-62 | L2 | PASS | 실제 소켓 약 5초 실패, 주입 타임아웃, 살아 있는 호스트 선택 |
| TC-63 | L3 | PASS | 코드별 문구와 두 버튼 |
| TC-70 | L1 | PASS | 마스킹, deviceId 축약, INFO에 경로 없음, 5개 순환 |
| TC-71 | L1 | PASS | 원자적 저장, 모르는 version, 기본 `copy` |
| TC-72 | L3 | PASS | 기본 사본, [취소] 유지, [사용] 후 파일까지 `overwrite` |
| TC-73 | L1 | PASS | 영 DH 거부 |
| TC-74 | L4 | PASS | analyze 0, APK·Windows 디버그 빌드 |

집계: PASS 47, FAIL 0, 검증 이관 0 (TC 상태). 설계서에 없는 dispose 회귀 테스트도 공식 스위트에 포함되어 통과했다. 창·카메라·SAF·실제 다른 네트워크는 TC 실패가 아니라 아래 검증 이관이다.

### 8.3 구현자가 고친 테스트 감사

**TC-04.** 만료 절은 1차와 같다. 만료 시각을 과거로 두고 1초 틱으로 새 토큰을 만들고, 이전 토큰은 `AUTH_TOKEN_INVALID`, 새 토큰은 `auth_ok`. 가짜 시계 주입은 아직 없고, 설계의 "5분(가짜 시계)"을 공개 `tokenExpiry`로 대체한 상태는 유지했다. 약화는 아니다.

후반(신규)은 토큰 바이트와 `pairUri.hosts`만 보고, 만료는 "아직 미래"인지만 봤다. QR이 실제로 바뀌었는지, QR 안의 토큰이 같은지는 없었다. 보강 후: 컨트롤러 토큰, `pairUri.token`, `encode()`를 파싱한 토큰이 같고, `tokenExpiry` 시각이 같고, QR 문자열은 다르다.

**TC-15.** 설계 단언(신뢰 기기 `auth_ok`, 낯선 기기 `AUTH_UNKNOWN_DEVICE`)은 그대로다. 새 테스트는 대체재가 아니라 인증 중 소켓 종료 시 미처리 `CONN_LOST`가 없는지 보는 회귀다. 약화 아님.

**TC-52.** 설계가 짧은 주입 값을 허용하므로 15초 대기를 1초로 바꾼 것 자체는 약화가 아니다. 가짜 transport가 수신을 버리는 점과 `CONN_LOST` 단언은 맞다. 다만 시각을 핸드셰이크 전에 재서, 연결이 느리면 침묵 직후 닫혀도 하한을 통과할 수 있었다. 침묵을 건 시각부터 재도록 바꿨다. 하한은 700 ms다. 감시 틱이 1초이고 비교가 `>`라, 맞는 구현도 침묵 표시 후 1초 미만에 닫힐 수 있다. 상한 4초는 운영 15초와 구분된다. 두 번 모두 통과.

**TC-60, TC-61.** 휴대폰 IP와 `openSocket` 주입, 코드 단언이 설계와 같다. 약화 아님.

**TC-62.** 약화였다. 설계는 실제 소켓으로 닫힌 `127.0.0.1`과 `192.0.2.1`이 약 5초 안에 실패하고, 살아 있는 호스트가 있으면 그 연결을 쓰라고 한다. 구현자는 실패 절을 멈추는 `openSocket` + 300 ms로 바꿨다. 살아 있는 호스트 절은 실제 소켓으로 남아 있었다. 실제 소켓 실패 테스트를 복원했다. 기본 5초 타임아웃, `NET_UNREACHABLE`, 8초 미만. 주입 타임아웃 테스트는 추가로 두었다. 두 번 모두 통과.

**TC-72.** 기본 "같은 이름 사본 저장", [취소] 후 `copy`, [사용] 후 메모리와 `settings.json`이 `overwrite`. `runAsync`는 가짜 시계에서 파일 쓰기를 끝내기 위한 것이고 단언을 낮추지 않았다. 약화 아님. 두 번 모두 통과.

### 8.4 흔들림

공식 `test_all.sh` 1회, 그 뒤 `dart test` 1회, `flutter test` 1회. 실패한 테스트 없음. 간헐 실패로 볼 항목 없음.

### 8.5 필수 통과 ①~⑦

| 항목 | 스크립트로 확인 | 검증 이관 |
|---|---|---|
| ① QR | URI 왕복·거부, W1 QR·카운트다운·호스트, 만료 교체와 이전 토큰 거부, IP만 바뀔 때 QR 토큰 유지 | Windows 창에 QR이 보이는지 |
| ② 페어링·연결 | 키, 프레임, pair/resume/busy/revoke, W1·A4 문구. TC-15 포함 통과 | 카메라로 QR을 읽는 동작 |
| ③ Windows 폴더 | 스캐너, 루트 이름, `share_info`, 재스캔, 전송 중 잠금 | 폴더 선택 창 |
| ④ Android 저장 폴더 | 가짜 채널의 label·경로·여유 공간·권한 상실, 이름 불일치 | SAF 선택 창, Kotlin 채널의 실제 동작 |
| ⑤ 전체 구조 복사 | 루프백 경로·크기·SHA-256, 충돌, 해시 재시도, 페이지, 결과 판정 | SAF에 실제로 쓰기 |
| ⑥ 진행률·끊김 | 진행률 식, 500 ms±200 ms, 주입 감시 후 `CONN_LOST`, 취소, 16 MiB, 소켓 종료, W1/A5 | 실제 네트워크를 끊었을 때 배너 |
| ⑦ 다른 네트워크 | 서브넷 판정, 실제 소켓의 닫힌 포트·TEST-NET-1 실패, 살아 있는 호스트 선택, A3 문구 | 실제 다른 WiFi나 모바일 데이터 |

스크립트로 닫을 수 있는 필수 통과 범위는 모두 통과했다. 설계서 §7의 창·기기 조작만 검증 이관이다.

## 9. 재테스트 2 (보완 2차 이후)

작성: 2026-11-18 12:14 (KST). 대상은 보완 2차의 실행 크래시다. `MainActivity`가 `FlutterActivity`가 아니라 `FlutterFragmentActivity`를 상속하게 바뀌었다. 제품 코드는 수정하지 않았고 커밋하지 않았다. 연결된 폰은 쓰지 않았다.

### 9.1 실행

```bash
bash tool/test_all.sh
```

새 검사를 넣기 전에 기존 6단계를 한 번 돌렸다. 2026-11-18T12:02:33+09:00 ~ 12:03:45+09:00, 종료 코드 0. 다음 로그는 검사를 스위이트에 넣은 뒤의 재실행으로 덮였다.

- 시작: 2026-11-18T12:12:22+09:00
- 종료: 2026-11-18T12:13:39+09:00
- 종료 코드: 0
- 로그: `.l-stack/test_run.log`

| 단계 | 결과 | 시간 |
|---|---|---|
| analyze_fd_core | PASS | 3s |
| analyze_app | PASS | 15s |
| dart_test | PASS (52) | 28s |
| flutter_test | PASS (35) | 11s |
| build_apk | PASS | 7s |
| android_activity | PASS | 2s |
| build_windows | PASS | 11s |

`dart analyze --fatal-infos`, `flutter analyze --fatal-infos`는 issue 0. TC 단언은 바꾸지 않았다. 집계는 §8과 같다. PASS 47, FAIL 0.

### 9.2 새 검사

이 클래스의 버그는 analyze, 단위 테스트, APK 빌드를 모두 통과한 상태에서 잡혔다. `SafPlugin` 생성자가 `activity as ComponentActivity`로 `registerForActivityResult`를 부르고, 그 생성자는 `configureFlutterEngine`에서 항상 실행된다. `FlutterActivity`는 `ComponentActivity`가 아니다. 기기 없이 걸 수 있는 회귀라 스위이트에 넣었다.

- `tool/check_android_activity.py`. `tool/test_all.sh`의 `build_apk` 다음 `android_activity` 단계.
- 주석을 지운 소스에서 `MainActivity`가 `FlutterFragmentActivity()`를 상속하고 `super.configureFlutterEngine`을 호출하는지. 주석만 `FlutterFragmentActivity`인 경우는 자체 검사가 거부한다.
- `SafPlugin`이 여전히 `ComponentActivity` 캐스트 뒤 `registerForActivityResult`를 호출하는지. 이 결합이 사라지면 검사가 실패한다.
- 매니페스트 런처가 `.MainActivity`이고 `flutterEmbedding`이 2인지.
- 디버그 `MainActivity.class`의 상위 클래스가 `FlutterFragmentActivity`이고, 바이트코드가 `super.configureFlutterEngine`을 호출하는지. 클래스 파일이 소스보다 늦거나 APK가 클래스보다 늦으면 실패.
- 이 엔진의 `flutter_embedding_debug`에서 `FlutterFragmentActivity`가 `FragmentActivity`를 상속하는지. 매니페스트 병합 보고서의 `androidx.fragment:fragment:1.7.1`이 `ComponentActivity`를 상속하고, `androidx.activity:activity:1.8.1`에 `registerForActivityResult`가 있는지.

수정 전 소스(`class MainActivity : FlutterActivity()`)면 이 단계는 실패한다. 빌드 성공만으로는 같은 크래시를 넣지 못한다.

### 9.3 검증 이관

위 검사는 액티비티 타입 불일치로 생긴 실행 즉시 크래시를 기기 없이 막는다. 프로세스를 띄우지는 않는다. 다음은 여전히 검증 이관이다.

| 항목 | 사유 |
|---|---|
| 앱 실행, 첫 화면 | 캐스트 경로는 정적으로 막았다. 프로세스 기동은 기기가 필요하다 |
| `registerForActivityResult`를 STARTED 이전에 등록하는지 | 임베딩 `onCreate` 호출 순서는 이번에 실행하지 않았다 |
| 폴더 선택, 권한 유지, QR 카메라, 실제 전송 | 보완 2차 §5. `FlutterFragmentActivity`에서 `mobile_scanner` 미리보기가 붙는지도 기기에서 봐야 한다 |

선택기가 열린 상태에서 액티비티가 죽으면 `pendingPick`의 Future가 안 끝나는 것은 이번 수정 범위 밖이고, 스크립트로도 넣지 않았다.
