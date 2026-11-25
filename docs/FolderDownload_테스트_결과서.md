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

## 10. 재테스트 3 (보완 3차 이후)

작성: 2026-11-18 17:41 (KST). 대상은 보완 3차(`ee51e28`)의 SAF 평탄화, 끊김 감지 지연, A6 소실, 초반 ETA이다. 제품 코드는 수정하지 않았고 커밋하지 않았다. 연결된 폰은 쓰지 않았다.

### 10.1 실행

```bash
bash tool/test_all.sh
```

- 시작: 2026-11-18T17:39:04+09:00
- 종료: 2026-11-18T17:40:31+09:00
- 종료 코드: 1
- 로그: `.l-stack/test_run.log`

| 단계 | 결과 | 시간 |
|---|---|---|
| analyze_fd_core | PASS | 2s |
| analyze_app | PASS | 11s |
| dart_test | PASS (54) | 26s |
| flutter_test | FAIL | 11s |
| build_apk | PASS | 23s |
| android_activity | PASS | 2s |
| saf_parent | PASS | 1s |
| build_windows | PASS | 11s |

`dart analyze --fatal-infos`, `flutter analyze --fatal-infos`는 issue 0. flutter 스위트는 37 PASS, 1 FAIL. 실패는 TC-56 속도 단위 하나다.

### 10.2 새·바뀐 테스트

| TC | 변경 | 결과 |
|---|---|---|
| TC-31 | 기존 줄(캐시, `.fdtmp-*` 정리, 대소문자 `stat`, 이름 불일치, `DEST_NO_PERMISSION`)은 유지. 추가: 가짜 트리 URI와 문서 URI를 구분하는 `fd/saf` 채널에서 깊이 ≥3 `ensureRoot`/`ensureDir`/`openWrite`/`rename`. 결과 트리가 소스 상대경로 집합(빈 폴더 포함)과 같은지. | PASS |
| TC-52 | 기존 클라이언트 줄은 유지하되, 죽은 피어(close/`done`이 안 끝남)로 바꾼다. 주입 `watchdogTimeout` 1.5 s(15 s의 10배). 하한은 타임아웃−50 ms. 상한은 타임아웃+1 s 틱+300 ms close 상한+400 ms 슬랙. Android와 Windows 둘 다. | PASS |
| TC-56 | %, 파일 수, 바이트, `CONN_LOST` 문구는 유지. 속도 기대를 디자인 §5에 맞춰 `0.0 MB/s`로 바꾼다. 추가: 초반 1초 `bps==0`이면 `계산 중…`이고 `n분`/`n초`가 아님. 전송 시작 1초 동안 `bps==0`이고 남은 시간이 null. | 위젯 속도 FAIL, ETA PASS |
| TC-56 A6 | 완료 결과를 A4 위에 올린 뒤 3초, `CONN_LOST` 상태 변경, 뒤로 가기 두 번에도 `가져오기 완료`가 남는다. [완료]을 눌러야 사라진다. | PASS |

`tool/check_saf_parent.py`를 `saf_parent` 단계로 넣었다. `createDir`/`createFile`/`childDocs`가 `getTreeDocumentId`로 부모를 트리 루트로 되돌리지, `asDocumentUri`가 문서 세그먼트가 있는 URI를 그 함수로 다시 짓는지 본다. 자체 검사가 무조건 재작성을 거부한다.

### 10.3 속도 단위

디자인 문서가 표시 형식의 기준이다(설계서 앞부분). 디자인 §5: 용량은 B/KB/MB/GB로 자동 스케일, 속도는 MB/s. 목업도 `38.2 MB/s`다. 설계서는 속도 단위를 다시 정하지 않는다. 기존 TC-56의 `1.0 KB/s`(1024 B/s)는 디자인과 어긋난다. 1024 B/s는 1024² 기준 소수 1자리면 `0.0 MB/s`이다. 기대를 그렇게 바꿨다. 약화가 아니다.

### 10.4 FAIL

| TC | 관찰 | 기대 | 의심 파일 (시그니처) |
|---|---|---|---|
| TC-56 | W1과 `TransferProgressView`에 `0.0 MB/s`가 없다. 1024 B/s는 `formatSpeed` 시그니처상 `formatBytes` 스케일이라 `1.0 KB/s`다. | `0.0 MB/s`. `KB/s` 없음. | `packages/fd_core/lib/src/util/units.dart` `formatSpeed` |

%, `1/4 파일`, `1.0 KB/2.0 KB`, `1.5 MB/s`(1.5 MiB/s), `CONN_LOST` 문구는 같은 테스트에서 속도 단위 단언 전에 통과했다. 속도 단언은 낮추지 않았다.

### 10.5 감사

마지막 커밋 이후 바뀐 테스트는 테스트 설계보다 약하지 않다.

- TC-31: 설계의 기존 단언은 그대로 두고, 상대경로 집합 단언을 덧붙였다.
- TC-52: 설계가 허용하는 주입 타임아웃이다. 기존 상한은 1 s 타임아웃에 4 s였다. 지금은 1.5 s 타임아웃에 3.2 s이고, 소켓 `done`으로 감시를 대신하지 못하게 막았다. Windows 쪽을 덧붙였다.
- TC-56: 설계의 %, 파일 수, 바이트, 속도, `CONN_LOST` 문구는 남았다. 속도 문자열만 디자인 §5에 맞춰 올렸다.

감시 틱은 1 s로 고정이고 주입 대상이 아니다. 스펙의 +1 s는 그 주기이므로 100 ms로 줄이지 않았다. 줄이면 맞는 구현도 틱 정렬 때문에 떨어진다.

### 10.6 흔들림

`test_all.sh` 1회 뒤 `dart test` 1회(PASS 54), `flutter test` 1회(37 PASS, TC-56 속도만 FAIL). 간헐 실패 없음. 로그: `.l-stack/retest3_dart2.log`, `.l-stack/retest3_flutter2.log`.

### 10.7 검증 이관

| 항목 | 사유 |
|---|---|
| SAF 문서 트리에 실제로 쓰기 | Dart 가짜 채널과 `SafPlugin.kt` 정적 검사는 통과. `DocumentsContract` 호출은 기기가 필요하다 |
| 폰 WiFi를 꺼서 W1 배너가 16 s 안에 보이는지 | 주입 타임아웃의 감시 테스트는 통과. 실제 네트워크 끄김은 기기가 필요하다 |

### 10.1 속도 단위 결정 반영

작성: 2026-11-18 17:48 (KST). 결정 G1. 디자인 §5는 속도를 용량과 같은 자동 단위로 정했다(B/s, KB/s, MB/s, GB/s, 1024 기준, 소수 1자리). 제품 코드는 수정하지 않았고 커밋하지 않았다. 폰은 쓰지 않았다.

10.3의 `0.0 MB/s` 기대는 당시 문구 "속도는 MB/s" 기준이었다. G1 이후 그 기대는 틀린 기대다. 다른 속도 형식 단언은 없었다.

TC-56에서 유지한 것: `%`, `1/4 파일`, `1.0 KB/2.0 KB`, `1.5 MB/s`(1.5 MiB/s), `CONN_LOST` 문구, 초반 `bps==0`의 `계산 중…`(`n분`/`n초` 없음). 측정 전에는 `B/s`도 없다.

맞춘 속도 문자열(`formatSpeed` 동등, W1과 `TransferProgressView` 둘 다):

| 입력 | 기대 |
|---|---|
| 512 B/s | `512 B/s`. 그 화면에 `KB/s`·`MB/s`·`GB/s` 없음 |
| 1024 B/s | `1.0 KB/s`. `0.0 MB/s` 없음 |
| 5,500,000 B/s | `5.2 MB/s`. `5.2 KB/s` 없음 |
| 1024³ B/s | `1.0 GB/s` |

`bash tool/test_all.sh` (2026-11-18T17:46:39+09:00 ~ 17:47:47+09:00, 종료 코드 0). 로그: `.l-stack/test_run.log` (이 실행이 이전 실패 로그를 덮었다).

| 단계 | 결과 | 시간 |
|---|---|---|
| analyze_fd_core | PASS | 2s |
| analyze_app | PASS | 7s |
| dart_test | PASS (54) | 26s |
| flutter_test | PASS (38) | 11s |
| build_apk | PASS | 8s |
| android_activity | PASS | 2s |
| saf_parent | PASS | 1s |
| build_windows | PASS | 10s |

이어서 `dart test` 1회(PASS 54), `flutter test` 1회(PASS 38). 간헐 실패 없음. 로그: `.l-stack/retest3_speed_dart.log`, `.l-stack/retest3_speed_flutter.log`.

## 11. 테스트 4 (1차 보강)

작성: 2026-11-18 22:40 (KST). 설계서 §0.1, §16, 테스트 설계서 §8 TC-80…TC-100, 디자인 E1/A1/A3/A6/A7/W1. 제품 코드는 수정하지 않았고 커밋하지 않았다. 폰은 쓰지 않았다.

### 11.1 단계

`bash tool/test_all.sh` (2026-11-18T22:36:54+09:00 ~ 22:38:16+09:00, 종료 코드 1). 로그: `.l-stack/test_run.log`.

| 단계 | 결과 | 시간 |
|---|---|---|
| analyze_fd_core | PASS | 2s |
| analyze_app | PASS | 6s |
| dart_test | PASS (54) | 27s |
| flutter_test | FAIL (59 PASS, TC-04 1 FAIL) | 25s |
| build_apk | PASS | 8s |
| android_activity | PASS | 2s |
| saf_parent | PASS | 0s |
| error_report_net | PASS | 1s |
| crash_recorder | PASS | 1s |
| build_windows | PASS | 10s |

`error_report_net`은 TC-88, `crash_recorder`는 TC-93. 직전 전체 `flutter test`(22:35경)는 60 PASS였다. 이어서 한 번 더 `dart test`(PASS 54), `flutter test`(PASS 60). 로그: `.l-stack/retest4_dart.log`, `.l-stack/retest4_flutter.log`.

### 11.2 새 테스트

| TC | 위치 | 결과 |
|---|---|---|
| TC-80…TC-85 | `app/test/tc_error_report_test.dart` | PASS |
| TC-86, TC-87, TC-92, TC-99, TC-100 | `app/test/tc_phase4_widgets_test.dart` | PASS |
| TC-88 | `tool/check_error_report_net.py` | PASS |
| TC-90, TC-91 | `app/test/tc_crash_test.dart` | PASS |
| TC-93 | `tool/check_crash_recorder.py` | PASS |
| TC-95…TC-98 | `app/test/tc_resume_test.dart` | PASS |
| TC-96 15초 상한 | 같은 파일, 약 15초 | PASS |

TC-89, TC-94는 설계서에 없다. flutter 스위트는 38에서 60으로 늘었다. dart 스위트는 54 그대로다.

### 11.3 기존 테스트 변경

"로그 공유"나 여유 공간 `-`를 기대하는 기존 단언은 없었다. TC-30의 `여유 공간 1.5 KB`는 새 스펙과 충돌하지 않아 그대로 두었다. 다른 단언은 낮추지 않았다.

### 11.4 FAIL

| TC | 관찰 | 기대 | 의심 |
|---|---|---|---|
| TC-04 (기존, 1회) | 만료 토큰 연결의 `inbox`에 `ErrorMsg`가 없다 | `AUTH_TOKEN_INVALID` | `app/test/tc_server_test.dart`. 같은 시각 여러 서버가 47823대를 잡고 있었다. 제품 시그니처를 단정하지 않는다. 바로 이은 전체 `flutter test`와 그 전 1회는 PASS |

새 TC는 이 실행에서 실패로 남지 않았다. 실패한 단언은 낮추지 않았다.

### 11.5 흔들림

- TC-04: `test_all`의 flutter 단계에서 1회 FAIL, 직전과 직후 전체 스위트에서는 PASS. 간헐이다.
- TC-95 재시작은 병렬 실행에서 47823을 잠시 못 잡는 일이 있어, 단언은 유지한 채 같은 포트가 빌 때까지 최대 12초 재시도하게 했다. 그 뒤 스위트에서는 PASS.
- TC-96의 15초 대기는 두 번 다 상한 안에서 끝났다.

### 11.6 검증 이관

| 항목 | 사유 |
|---|---|
| 실제 네이티브 크래시 후 재실행 배너 (⑩) | Dart flag/`native_crash.txt`와 위젯 배너는 통과. Kotlin이 프로세스를 죽이는 경로는 기기가 필요하다 |
| 실기기 재연결 3회×2 (⑪) | 루프백 resume·재시도·4005 교체는 통과. QR 없는 실기기 10초×3은 기기가 필요하다 |
| W1 실기기 2초 (⑫) | TC-99는 상태 변경 뒤 `pump()` 한 번에 문구가 바뀌는지만 본다. 실기기 지연은 기기가 필요하다 |
| SAF 실제 여유 공간 (⑬) | 가짜 `fd/saf`의 숫자와 "알 수 없음"은 통과. `StatFs` 실측은 기기가 필요하다 |

## 12. 재테스트 5 (보완 5차 이후)

작성: 2026-11-19 09:35 (KST). 설계서 §16.1·§16.6, 테스트 설계서 §8 TC-86(결정 H2)·TC-101…TC-105, 디자인 E1·W1. 제품 코드는 수정하지 않았고 커밋하지 않았다. 폰은 쓰지 않았다.

### 12.1 단계

`bash tool/test_all.sh`를 두 번 돌렸다. 첫 실행(2026-11-19T09:29:34+09:00, 종료 코드 1)은 테스트 파일의 `unnecessary_import`와 기존 TC-53 타임아웃으로 끊겼다. import를 지운 뒤의 실행이 아래 표다.

`bash tool/test_all.sh` (2026-11-19T09:31:12+09:00 ~ 09:32:31+09:00, 종료 코드 0). 로그: `.l-stack/test_run.log`.

| 단계 | 결과 | 시간 |
|---|---|---|
| analyze_fd_core | PASS | 1s |
| analyze_app | PASS | 6s |
| dart_test | PASS (54) | 26s |
| flutter_test | PASS (66) | 23s |
| build_apk | PASS | 8s |
| android_activity | PASS | 1s |
| saf_parent | PASS | 0s |
| error_report_net | PASS | 1s |
| crash_recorder | PASS | 1s |
| single_instance | PASS | 0s |
| build_windows | PASS | 10s |

`single_instance`는 TC-101, `error_report_net`은 TC-88(H2로 mailto·`url_launcher`도 거절). 이어서 `dart test` 1회(PASS 54), `flutter test` 1회(PASS 66). 로그: `.l-stack/retest5_dart.log`, `.l-stack/retest5_flutter.log`.

### 12.2 새 테스트와 변경

| TC | 위치 | 결과 |
|---|---|---|
| TC-86 | `app/test/tc_phase4_widgets_test.dart` | PASS. 주입한 빈 주소에는 "받는 곳"이 없고, 주입한 주소는 선택 가능한 글자로만 보인다. 어느 경우에도 [메일 보내기]가 없다. `supportEmail` 실값은 읽지 않는다 |
| TC-88 | `tool/check_error_report_net.py` | PASS. E1·보고서·매니페스트·pubspec에 mailto/`launchUrl`/`url_launcher`가 없다 |
| TC-101 | `tool/check_single_instance.py` (`tool/test_all.sh`의 `single_instance`) | PASS |
| TC-102 | `app/test/tc_round5_test.dart` | PASS. `hidden`에서 프레임이 꺼진 뒤 폴더·연결·진행률·카운트다운이 `pump()`에 반영되고, `ui_lifecycle` INFO가 남는다 |
| TC-103 | 같은 파일 | PASS. 네트워크 정보 없음과 WiFi 꺼짐 주입 후에도 시작 직후 A1에 저장된 PC가 보인다. 깨진 파일은 `trusted_load_failed` WARN과 빈 목록. 잘못된 항목은 `trusted_entry_skipped` WARN |
| TC-104 | 같은 파일 | PASS. 선택 중 세션이 닫혀도 A4가 현재 화면이다. 복귀 후 resume이면 연결됨, 재연결 실패면 A3이 현재 경로이고 "연결됨"은 눌리지 않는다 |
| TC-105 | 같은 파일 | PASS. 소켓을 닫은 뒤 `pump()` 한 번에 상단 "대기 중", 카드 "전송 실패"와 `CONN_LOST` 문구. 상단에 "연결 끊김"은 없다 |

flutter 스위트는 60에서 66으로 늘었다. dart 스위트는 54 그대로다.

### 12.3 감사

마지막 커밋 이후 테스트에서 단언을 낮춘 곳은 없다. TC-86이 [메일 보내기]와 `supportEmail`가 비어 있음을 기대하던 것을 H2에 맞게 바꿨다. 주소가 있을 때 버튼을 기대하던 단언은 없앴고, 버튼이 없어야 한다는 단언은 빈 주소와 주입 주소 양쪽에 두었다. 다른 TC의 기대값은 그대로다.

### 12.4 FAIL

고친 뒤의 `test_all`과 이어서 돌린 두 스위트에는 남은 FAIL이 없다. 단언은 낮추지 않았다.

### 12.5 흔들림

| TC | 관찰 | 기대 | 의심 |
|---|---|---|---|
| TC-53 (기존, 1회) | 09:29 `flutter test`에서 `_wait` 8초 타임아웃 | 소켓을 닫으면 서버가 `listening` | `app/test/tc_server_test.dart`. 같은 시각 TC-102·TC-104·TC-105가 47823대를 같이 잡고 있었다. 제품 시그니처를 단정하지 않는다. 09:31 `test_all`과 그 뒤 전체 `flutter test`는 PASS |

새 TC는 두 전체 스위트에서 흔들리지 않았다. TC-102의 카운트다운은 화면 문자열이 컨트롤러 `tokenRemaining`과 1초 안에서 같은지만 본다. 1초를 넘는 어긋남은 실패다.

### 12.6 검증 이관

| 항목 | 사유 |
|---|---|
| 실제 HyperOS에서 SAF 선택 중 소켓 종료와 복귀 재연결 | TC-104는 루프백 소켓을 테스트가 닫는다. OS가 백그라운드 소켓을 죽이는 경로는 기기가 필요하다 |
| 최소화·복원 후 W1 갱신 | TC-102는 수명 채널로 `hidden`→`resumed`만 넣는다. 실제 창 최소화는 기기가 필요하다 |
| 두 번째 실행이 기존 창을 앞으로 | TC-101은 `main.cpp`의 이름 있는 뮤텍스·포커스·종료만 본다. 프로세스를 두 번 띄우지는 않았다 |

## 13. 출시 확장 테스트 (2026-11-20)

일자: 2026-11-20 · 대상 브랜치: `feat/release-send-both-ways` · 기준: 설계서 §0.2 ⑭~㉒, §17(§17.11·§17.12 포함), 테스트설계서 §9, 디자인 §7.

### 13.1 단계 결과

`bash tool/test_all.sh` (2026-11-20T14:02:05+09:00 ~ 14:12:19+09:00, 종료 코드 1). 로그: `.l-stack/release_test_all2.log`.

| 단계 | 결과 | 시간/집계 |
|---|---|---|
| analyze_fd_core | PASS | 2s |
| analyze_app | PASS | 6s |
| dart_test | PASS (86) | 28s |
| flutter_test | FAIL (94 PASS / 1 SKIP / 3 FAIL + 타임아웃 부산물 1) | 90s |
| flutter_test_no_userprofile (`env -u USERPROFILE`) | FAIL (동일 집계) | 92s |
| build_apk | PASS | 7s |
| android_activity | PASS | 2s |
| saf_parent | FAIL (`missing fun createDir`) | 1s |
| error_report_net | PASS | 1s |
| crash_recorder | PASS | 1s |
| single_instance | PASS | 0s |
| build_windows | PASS | 11s |

재실행(흔들림 확인): `dart test` PASS 86(`.l-stack/release_dart_rerun.log`), `flutter test` 94 PASS / 1 SKIP / 3 FAIL(`.l-stack/release_flutter_rerun.log`). `flutter test_no_userprofile`도 같은 결과였다. 제품 코드는 수정하지 않았고 커밋하지 않았다.

### 13.2 새 테스트와 TC 대응

| 계층 | 파일 | TC |
|---|---|---|
| L1/L2 (dart) | `packages/fd_core/test/tc_release_test.dart`, `packages/fd_core/test/support/release_rig.dart` | TC-110, TC-111, TC-112, TC-114, TC-115, TC-116, TC-130, TC-131, TC-132, TC-133, TC-136, TC-137, TC-140(progress 간격), TC-144, TC-145, TC-146, TC-150, TC-151(Local), TC-160, TC-161, TC-162(fd_core 로그) |
| L2/L3 (flutter) | `app/test/tc_release_test.dart` | TC-113, TC-117, TC-120, TC-121, TC-122, TC-134, TC-135, TC-138, TC-139, TC-140(컨트롤러 progress), TC-141, TC-142, TC-143, TC-147, TC-151(SAF), TC-152, TC-153, TC-154, TC-155, TC-162(컨트롤러 로그) |

TC-110~TC-162 중 테스트설계서 §9에 정의된 39개를 모두 넣었다(미정의 번호는 구현하지 않음). 이름 겹침은 공개 `numberedName`, Windows 예약 이름은 `validateWindowsRelPath`·`windowsSafeName`, 커스텀 루트는 `BaseRootStore.useBaseAsRoot`, 받는 위치는 `ServerController.defaultReceiveDir` 주입으로 검증했다.

### 13.3 FAIL

| TC | 관찰 | 기대 | 의심 파일(시그니처 기준) |
|---|---|---|---|
| TC-135 (끊긴 클라우드 읽기) | `file_start` 후 35초 동안 `file_error`가 오지 않음. 직접 `openRead`는 30초 뒤 `TimeoutException`을 던지고 핸들을 닫음 | 30초 한도 초과 시 `file_error FILE_READ_FAILED`가 송신侧에서 수신侧로 전달되고 `closeRead` 호출 | `app/lib/android/saf_file_source.dart`(`_readTimeout`, `SafTreeSource.openRead`), `packages/fd_core/lib/src/transfer/sender.dart`(`_handleFile`) |
| TC-139 (A4 수락 대기) | `offerPending=true`에서 [가져오기] 세그먼트를 탭하면 탭이 전환되어 "보내는 중…"이 사라짐 | 수락 대기 중에는 탭 전환 비활성(§17.7, §17.11-1) | `app/lib/android/screens/ready_screen.dart`, `app/lib/android/client_controller.dart` |
| TC-155 (거절 스낵바) | 서버를 `transferring`으로 두고 [보내기]를 누르면 "보내는 중…"만 남고 `RECV_BUSY` 스낵바가 2초간 나타나지 않음 | A4에 머물며 `RECV_BUSY` 문구 스낵바, "연결됨" 유지 | `app/lib/android/client_controller.dart`(`beginSend`), `app/lib/android/screens/ready_screen.dart` |
| saf_parent (정적 검사) | `FAIL: missing fun createDir` | `SafPlugin.kt`에 `createDir` 메서드 존재 | `app/android/app/src/main/kotlin/com/folderdownload/app/SafPlugin.kt` |

세 테스트 모두 단언을 낮추지 않고 실패 상태로 남겼다. `saf_parent`의 실패를 '기존 실패'라고 적은 것은 틀렸다. 이 검사는 이 기능 이전에는 통과했고, 원인은 제품 코드가 아니라 checker의 `strip_comments`가 문자열 리터럴 `"*/*"` 안의 `/*`를 블록 주석 시작으로 오해해 뒤의 코드(약 10k자, `fun createDir` 포함)를 삭제한 것이다(§14에서 수정).

### 13.4 건너뛴 TC

| TC | 사유 |
|---|---|
| TC-152 (알 수 없는 `kind`) | 테스트 불가: 주입 지점 없음 (`Message`가 sealed라 알 수 없는 `kind` 문자열을 담은 `send_offer` 프레임을 보낼 공개 API가 없음) |
| TC-161 | Linux에서 `skip: Windows 전용(ADS 미지원 환경)`. Windows에서는 `:Zone.Identifier`/`ZoneId=3`을 확인했고 PASS |

### 13.5 감사 (16b23e4 이후)

테스트 역할이 갱신한 TC-31(`app/test/tc_saf_test.dart`)과 TC-51(`packages/fd_core/test/tc_transfer_test.dart`)은 테스트설계서보다 느슨해지지 않았다. TC-31은 `^\.fdtmp-\d+-[0-9a-f]{6}$`에 맞는 파일만 삭제하고 사용자 파일(` .fdtmp-stale`, `.fdtmp-note.txt`)은 유지하도록 강화됐다(§17.11-11). TC-51은 `doneBytes`만 보던 조건을 `doneBytes == totalBytes && doneFiles == ok+skipped+failed`로 바꿔 최종 progress까지 확인한다(§7.4.4). 다른 테스트 변경은 없고 제품 코드는 건드리지 않았다.

### 13.6 흔들림

- TC-135는 35초 대기라 매 실행 같은 지점에서 실패했다(결정적).
- `tool/test_all.sh`의 `flutter_test` 단계에서 TC-162가 45초 타임아웃 부산물로 한 번 더 집계됐지만, 단독 재실행에서는 PASS였다. 전체 스위트 부하 시 타이밍 여유가 부족한 것으로 기록한다.
- 기존에 알려진 TC-13/TC-18의 흔들림은 이번 dart 재실행 2회에서 관찰되지 않았다(86개 모두 PASS). 다만 과거 이력이 있으므로 회귀 시 우선 확인한다.

### 13.7 검증 이관 (⑭~㉒)

| 항목 | 이관 사유 |
|---|---|
| ⑭ Windows 파일 열기 창에서 3개 선택 | 파일Picker 창 조작은 Windows GUI 필요 |
| ⑮ SAF 실제 쓰기(저장 위치 바로 아래, 0바이트·한글) | 실기기 SAF 쓰기 필요(루프백은 `LocalDirDestStore`로 대체) |
| ⑯ [변경] 폴더 선택 창, [열기] 탐색기 실행 | Windows GUI·탐색기 필요 |
| ⑰ SAF 트리 선택과 실제文件内容 읽기 | 실기기 SAF 트리 필요 |
| ⑱ SAF 파일 여러 개 선택 창 | 실기기 SAF 파일picker 필요 |
| ⑲ 실제 WiFi 차단·앱 종료 시 끊김 문구 | 실기기·네트워크 차단 필요 |
| ⑳ 실기기 [취소] 확인 버튼 조작 | 실기기 UI 필요 |
| ㉒ 빼낸 USB 드라이브 받는 위치 | 실제 드라이브 제거 필요 |

SCRIPT로 확인한 부분(프로토콜 직렬화, 루프백 전체 복사/재전송/취소/충돌, 예약 이름, 임시 파일 정리, 위젯 문구와 버튼 활성, 로그 이벤트)은 위 TC로 PASS 했다. 실기기에서만 확인 가능한 항목은 위 표로 이관하고 흉내 내지 않았다.

## 14. 재테스트 1 (보완 1차 이후, 2026-11-20)

구현侧 보완 1차(TC-135: 멈춘 읽기를 `file_error FILE_READ_FAILED`로 전환, TC-139: 수락 대기 중 탭 전환 잠금) 반영 후 재테스트. 기준은 설계서 §0.2 ㉒·§17(§17.6 Android 4, §17.11-4, §17.12), 테스트설계서 §9, 디자인 §7이다. 테스트 파일과 `tool/**`만 수정했고 제품 코드는 건드리지 않았으며 커밋하지 않았다. 연결된 안드로이드 기기는 사용하지 않았다.

### 14.1 단계 결과

`bash tool/test_all.sh` (2026-11-20T16:09:48+09:00 ~ 16:12:59+09:00, 종료 코드 0). 콘솔: `.l-stack/retest1_test_all_console.log`, 전체 로그: `.l-stack/test_run.log`.

| 단계 | 결과 | 시간/집계 |
|---|---|---|
| analyze_fd_core | PASS | 3s |
| analyze_app | PASS | 8s |
| dart_test | PASS (86) | 32s |
| flutter_test | PASS (99 PASS / 1 SKIP) | 60s |
| flutter_test_no_userprofile (`env -u USERPROFILE`) | PASS (99 PASS / 1 SKIP) | 61s |
| build_apk | PASS | 10s |
| android_activity | PASS | 2s |
| saf_parent | PASS | 1s |
| error_report_net | PASS | 1s |
| crash_recorder | PASS | 0s |
| single_instance | PASS | 1s |
| build_windows | PASS | 12s |

대상 재실행: 수정 전 TC-135(2건)·TC-139(1건)는 이미 PASS(보완 반영 확인), TC-155는 수정 전 FAIL → 수정 후 PASS였다(`.l-stack/retest1_targeted_before.log`, `.l-stack/retest1_tc155_after.log`).

### 14.2 테스트 변경과 이유

| 대상 | 변경 | 이유 |
|---|---|---|
| `app/test/tc_release_test.dart` TC-155 | 대기 루프를 `pump` 전용 20×100ms에서 `pump` ↔ `tester.runAsync(20ms)` 번갈아 50회로 교체. A4 보내기 탭 요약("선택한 파일 1개")과 스피너 부재("보내는 중…" 없음) 단언을 추가. 거절된 offer 뒤의 `client.disconnect()` 정리를 제거(서버 `dispose()`로 세션 종료는 유지). | `testWidgets`의 fake async에서 `pump`만으로는 실제 루프백 소켓 I/O가 진전하지 않아 `send_offer`에 대한 `RECV_BUSY` 회신을 관찰할 수 없었다. `runAsync`로 실제 이벤트 루프를 번갈아 돌리게 했다. 추가 단언은 테스트설계서 §9 TC-155의 "A4·'연결됨' 유지"를 그대로 확인한다. `client.disconnect()`는 fake async에서 bye 응답을 기다리며 행(hang)해 30초 테스트 타임아웃 부산물을 만들었다(시그니처 확인: `Future<void> disconnect()`, `void dispose()`). |
| `tool/check_saf_parent.py` | `strip_comments`를 문자열·문자·raw 문자열을 보존하는 문자 단위 스캐너로 교체. `"*/*"` 리터럴 회귀 self-test 추가. | 기존 정규식이 `"*/*"`의 `/*`를 블록 주석 시작으로 오해해 뒤의 코드(약 10k자, `fun createDir` 포함)를 삭제하고 `FAIL: missing fun createDir`를 냈다. 기존 검사(`createDir`/`createFile`/`childDocs`의 `parentDocUri` 사용, `getTreeDocumentId` 금지, `asDocumentUri` 분기)는 그대로 유지했고, 블록 주석 자리에 개행을 남겨 검사가 느슨해지지 않게 했다. 이전 구현으로 되돌리면 새 self-test가 `FAIL: self-test: "*/*" literal was stripped as a comment`로 거부한다(검증 완료). |

### 14.3 TC-155 판정: 제품이 아니라 테스트의 대기 방식이 잘못

결론: 제품 코드는 변경하지 않았다. 근거:

- 규격(§17.6 Android 4, §0.2 ㉒): `RECV_BUSY` 수신 시 `closeOffer()` → 상태 `connected`, A4 유지, 스낵바를 3초 이내에 표시. 제품 흐름 자체는 같은 코드로 검증된다.
- 대조 실험: `app/test/devin_tc155_test.dart`는 동일한 단언(스낵바 문구, "연결됨", `connected`, `offerPending false`)을 `pump`↔`runAsync`로 번갈아 기다려 PASS(약 1초). 제품 코드는 동일하다.
- 관찰: 수정 전 20회 `pump(100ms)` 뒤 스낵바 finder는 0개로 실패했고, 수정 후 첫 반복에서 finder 1개가 되어 모든 단언이 통과했다(`.l-stack/retest1_tc155_after.log`).
- `DateTime.now()`도 fake 시계라 `pump(0)`으로 전진하지 않아 시간 기반 마감은 무한 루프가 된다. 반복 횟수(50×20ms = 1초)로 상한을 두어 §0.2 ㉒의 3초 안을 지킨다.

### 14.4 잔여 FAIL

없다. §13.3의 4건은 모두 해소됐다. TC-135·TC-139는 구현 보완으로, TC-155는 §14.2의 테스트 수정으로, `saf_parent`는 checker 수정으로 PASS했다. §13에 `saf_parent`를 "기존 실패"로 적은 문장은 §13에서 정정했다. 미실행 항목은 FAIL이 아니라 TC-161(Windows 전용 ADS, SKIP)과 TC-152(주입 지점 없음, §13.4)뿐이다.

| 항목 | 관찰 | 기대 | 의심 파일(시그니처 기준) |
|---|---|---|---|
| 잔여 FAIL | 없음(전체 스테이지 종료 코드 0) | — | — |

### 14.5 흔들림

`test_all.sh` 이후 `dart test`, `flutter test`, `env -u USERPROFILE flutter test`를 한 번 더 실행했다(`.l-stack/retest1_flakiness.log`): 각각 86 PASS, 99 PASS / 1 SKIP, 99 PASS / 1 SKIP, 세 실행 모두 종료 코드 0. §13.6에 기록한 TC-135의 35초 대기 실패와 TC-162 타임아웃 부산물은 재현되지 않았다. 과거에 기록된 TC-13/TC-18 흔들림도 관찰되지 않았다.

### 14.6 감사

이번 라운드에서 바꾼 테스트는 `app/test/tc_release_test.dart`의 TC-155 하나다. 테스트설계서 §9 TC-155("A4 거절 시 스낵바 문구가 보이고 A4·'연결됨' 유지")보다 단언이 적어지지 않았다. 스낵바는 §8 `RECV_BUSY` 문구(`errorText(FdErrorCode.RECV_BUSY)`), A4 보내기 탭 요약과 버튼 원복, "연결됨", `ConnState.connected`, `offerPending == false`를 모두 확인한다. 대기 상한 1초는 §0.2 ㉒의 3초보다 엄격하다. 제품 코드 변경·커밋·실기기 조작은 없었다.

### 14.7 검증 이관 (⑭~㉒)

이전 라운드(§13.7)와 동일하며 이번 수정으로 이관 범위는 바뀌지 않았다.

| 항목 | 이관 사유 |
|---|---|
| ⑭ Windows 파일 열기 창에서 3개 선택 | 파일Picker 창 조작은 Windows GUI 필요 |
| ⑮ SAF 실제 쓰기(저장 위치 바로 아래, 0바이트·한글) | 실기기 SAF 쓰기 필요(루프백은 `LocalDirDestStore`로 대체) |
| ⑯ [변경] 폴더 선택 창, [열기] 탐색기 실행 | Windows GUI·탐색기 필요 |
| ⑰ SAF 트리 선택과 실제 파일 내용 읽기 | 실기기 SAF 트리 필요 |
| ⑱ SAF 파일 여러 개 선택 창 | 실기기 SAF 파일picker 필요 |
| ⑲ 실제 WiFi 차단·앱 종료 시 끊김 문구 | 실기기·네트워크 차단 필요 |
| ⑳ 실기기 [취소] 확인 버튼 조작 | 실기기 UI 필요 |
| ㉒ 빼낸 USB 드라이브 받는 위치 | 실제 드라이브 제거 필요 |

SCRIPT로 확인한 부분은 이번 재테스트에서도 모두 PASS 했다. 실기기에서만 확인 가능한 항목은 위 표로 이관하고 흉내 내지 않았다.

## 15. 재테스트 2 (보완 2차 이후, 2026-11-20)

구현侧 보완 2차(SAF 소스에 로컬 경로를 요구하던 Sender 조기 검사 제거, Kotlin `runReadIo` 오류 클래스 표기) 반영 후 재테스트다. 기준은 설계서 §0.2 ⑰⑱㉒·§7.2·§17(§17.5, §17.6, §17.7, §17.10~§17.12), 테스트설계서 §9, 디자인 §7이다. 테스트 파일과 이 결과서만 수정했고 제품 코드는 건드리지 않았으며 커밋하지 않았다. 연결된 안드로이드 기기는 사용하지 않았다.

### 15.1 가림 사건과 제거 조치

실기기에서 휴대폰 → PC 전송이 모든 파일에서 "휴대폰에서 파일을 읽을 수 없습니다"(`FILE_READ_FAILED`)로 실패했다. 원인은 `Sender`가 매니페스트 엔트리의 로컬 `absPath`를 요구한 반면 SAF 소스(`SafTreeSource`/`SafFilesSource`)는 §17.5대로 `openRead(id)` 채널에서만 바이트를 읽고 경로가 없다는 점이었다. 이전 라운드는 `app/test/tc_release_test.dart`에 `_WithAbsPathSource`를 두어 SAF 엔트리에 가짜 로컬 경로를 붙임으로써 조기 실패를 우회했고, 제품 버그를 테스트가 가렸다.

| 제거·변경 | 내용 |
|---|---|
| `_WithAbsPathSource` 클래스 | 삭제. SAF 엔트리에 `absPath`를 붙이는 래퍼 자체를 없앴다. |
| TC-135 (app) | `setSource(_WithAbsPathSource(source, real.path))` → `setSource(source)`(SafTreeSource 그대로). 가짜 `cloud.bin`과 그 정리 코드도 제거. 경로 없는 stalled read가 30초 뒤 `FILE_READ_FAILED` + `closeRead`로 떨어지는지 그대로 확인(PASS, 약 30초). |
| TC-137 (fd_core) | 역방향 kind=files를 `LocalFilesSource` 대신 신규 `_SafShapedSource`로 전환. 엔트리에 `absPath == null`, 바이트는 `openRead(id)`만, 0바이트 `zero.bin` 포함(§17.5/§17.10 모양). `every((e) => e.absPath == null)`, `result.failed == 0`, 저장 파일 집합을 단언하고 PASS. |

### 15.2 감사 결과

`app/test/tc_release_test.dart`, `packages/fd_core/test/tc_release_test.dart`, `packages/fd_core/test/support/release_rig.dart`의 래퍼·스텁·느슨한 단언을 전수 점검했다. 제품을 통과시키려고 규격을 낮춘 항목은 위 2건뿐이었고 나머지는 아래와 같이 판정했다.

| 대상 | 판정 | 조치 |
|---|---|---|
| `_WithAbsPathSource` | 제품 실패 은폐 | 제거(§15.1) |
| TC-137의 `LocalFilesSource` | SAF 경로를 로컬 경로로 대체 | 경로 없는 `_SafShapedSource`(0바이트 포함)로 교체 |
| `_FakeSafApi` | 합법적 채널 더블 | 유지. `childDocs/queryDoc/openRead/read/closeRead`가 실제 SAF API 계약을 모델. `sha256`이 상수인 곳은 해시 정확성을 단언하지 않는 테스트이며, 취소 중 해시는 `SlowHashSource`로 별도 검증. |
| `_SlowReadSource`(app, 신규), `SlowReadSource`(rig) | 시간 지연만 | 유지. 매니페스트·바이트는 감싼 소스와 동일. TC-142의 '전송 중 끊김'을 고정한다. |
| `SlowHashSource`(rig) | 시간 지연만 | 유지. §17.11-2의 1초 취소 단언용. |
| `_HangingSource`(app) | 느린 스캔 모델 | 유지. TC-139의 "계산 중…" 검증이며 제품 실패를 숨기지 않음. |
| `_DeclaredSource`/`_RenamedSource`(fd_core) | 공개 API 주입 | 유지. 예약 이름처럼 OS가 만들 수 없는 항목을 §17.10에 따라 주입. `absPath`는 실제 로컬 파일이 있는 항목에만 붙음. |
| `offerFrom`/`infoOf`(rig) | 미사용 주입 오버라이드 | 유지. 호출자가 없어 판정에 영향 없음. |
| `MessageLog`/`waitUntil`/`connectReleaseRig`(rig) | 관찰·폴링 헬퍼 | 유지. 실제 루프백 세션을 쓰며 제품 동작을 대체하지 않음. |
| TC-152 unknown offer kind `skip` | 기존 커버리지 갭 | 유지. `Message`가 sealed여서 공개 API로 알 수 없는 kind 프레임을 보낼 지점이 없음(주석에 근거 명시). 통과를 위한 스텁은 아님. |
| TC-161 `skip` | 플랫폼 한정 | 유지. Windows ADS 전용, 테스트설계서 §9 TC-161 그대로. |

### 15.3 TC-142 판정: 제품 버그(테스트 실패 유지)

- 관찰: `.l-stack/ci_p2e_failed.log` L147~153. 기대 `CONN_LOST`, 실제 `null`.
- 측정: 임시 진단 테스트(측정 후 삭제)로 느린 소스 + 소켓 드롭을 3회 실행했다. `state == listening` 최초 알림 시점의 `lastResult`는 매번 `null`이었고 1~2ms 뒤 `CONN_LOST`가 기록됐다(예: `18:13:06.528731` 전이 → `.530731` 결과). 즉 상태 전이가 결과 기록보다 먼저다.
- 규격: §17.6 Windows 4번은 "run()이 끝나면 `lastResult = 결과` … 상태 `connected`(끊김 시 `listening`)" 순서를 정하고, §17.7 전이 표는 `transferring(phoneToPc)` + `CONN_LOST` → `listening`일 때 전송 카드가 이미 "전송 실패" + `CONN_LOST` 배너여야 한다고 정한다. 결과가 뒤에 오면 그 순간 카드에는 실패가 없다.
- 판정: (b) 제품 버그. 2 MiB가 끊김보다 먼저 끝난 가능성은 느린 소스로 배제했고, 결과 자체는 15초 안에 `CONN_LOST`로 기록된다. 다만 전이 시점 순서가 규격과 반대이므로 단언을 낮추지 않고 실패를 유지한다.
- 테스트 변경: `_SlowReadSource`로 '전송 중'을 고정하고, 리스너로 listening 전이 시점의 `lastResult`를 캡처했다. `lastResult != null`까지 기다려 최종 코드와 `.fdtmp-*` 부재도 확인한 뒤 전이 시점 값을 단언한다(타임아웃 45s → 60s는 대기 추가에 따른 것).

### 15.4 TC-53 판정: 테스트 teardown 경쟁(수정)

- 관찰: `.l-stack/ci_p2e_failed.log` L74~105. `Cannot rename .../trusted.json.tmp`, 스택은 `JsonStore.write` → `TrustedDeviceStore._save` → `ServerController._handleAuth`. 저장은 `dispose()`가 아니라 페어링 처리 중 시작된 것이다.
- 판정: 테스트가 `server.dispose()` 직후 임시 디렉터리를 지워 진행 중이던 atomic rename을 끊은 teardown 경쟁. 제품이 `dispose()` 뒤에도 저장을 남긴다는 증거는 스택에서 보이지 않는다.
- 수정: `app/test/tc_server_test.dart`에 `_TrackingJsonStore`(`JsonStore.write` 오버라이드, 진행 중 write 수 추적)를 주입하고, tearDown에서 `dispose()` 뒤 진행 중 write가 끝날 때까지(상한 5초) 기다린 후 디렉터리를 삭제한다. 정상에서는 즉시 통과한다.
- 결과: `flutter test test/tc_server_test.dart` 15개 전부 PASS(TC-53 포함). CI에서 본 rename 예외는 재현되지 않았다.

### 15.5 단계 결과

`bash tool/test_all.sh` (2026-11-20T18:20:26+09:00 ~ 18:23:22+09:00, 종료 코드 1 = TC-142만 실패). 전체 로그 `.l-stack/test_run.log`.

| 단계 | 결과 | 시간/집계 |
|---|---|---|
| analyze_fd_core | PASS | 2s |
| analyze_app | PASS | 6s |
| dart_test | PASS (87) | 27s |
| flutter_test | FAIL (98 PASS / 1 FAIL / 1 SKIP) | 55s |
| flutter_test_no_userprofile | FAIL (98 PASS / 1 FAIL / 1 SKIP) | 57s |
| build_apk | PASS | 8s |
| android_activity | PASS | 2s |
| saf_parent | PASS | 0s |
| error_report_net | PASS | 0s |
| crash_recorder | PASS | 1s |
| single_instance | PASS | 1s |
| build_windows | PASS | 15s |

요청된 반복 실행(각 2회): `dart test` 87 PASS ×2(`.l-stack/retest2_dart1.log`, `retest2_dart2.log`), `flutter test` 98 PASS / 1 FAIL / 1 SKIP ×2(`retest2_flutter1.log`, `retest2_flutter2.log`), `env -u USERPROFILE flutter test` 98 PASS / 1 FAIL / 1 SKIP ×2(`retest2_flutter_noup1.log`, `retest2_flutter_noup2.log`). 여섯 실행의 유일한 실패는 모두 TC-142였고 다른 TC의 간헐 실패(흔들림)는 없었다. SKIP 1건은 TC-152 unknown offer kind의 기존 사유다.

### 15.6 잔여 FAIL

| 항목 | 관찰 | 기대 | 의심 파일(시그니처 기준) |
|---|---|---|---|
| TC-142 (app) | `listening` 전이 시점 `lastResult == null`, 1~2ms 뒤 `CONN_LOST` | 전이 시점에 이미 `CONN_LOST`(§17.6-4, §17.7) | `app/lib/windows/server_controller.dart` — `_onSessionClosed(void)`, `_syncState(void)`, `dispose(void)`, `start/_handleRequest/_handleAuth/_onSessionMessage(Future<void>)` 시그니처만 확인. 상태 전이와 `lastResult` 대입 순서가 규격과 반대. |

### 15.7 제품 코드·기기 취급

제품 소스는 열지 않고 `trail skeleton`/`trail file_api`로 시그니처만 확인했다. `devin_*` 파일은 수정하지 않았다(자체 점검 `packages/fd_core/test/devin_saf_send_test.dart`는 읽기만 하고 그대로 PASS). 커밋 없음, 연결된 기기 조작 없음.

### 15.8 요약 (6줄)

실기기에서 가렸던 SAF absPath 버그를 테스트에서 드러냈다.
`_WithAbsPathSource`를 삭제하고 TC-135는 SAF 소스 그대로, TC-137은 경로 없는 소스 + 0바이트로 바꿨다.
전수 감사에서 추가 은폐는 없었고 채널 더블·지연 래퍼·플랫폼 skip은 유지했다.
TC-142는 상태 전이가 결과보다 먼저인 제품 버그로 판정해 실패를 유지했다.
TC-53은 teardown 경쟁으로 판정해 저장 완료 대기를 넣어 해결했다.
dart 87 PASS, flutter 98 PASS / 1 FAIL / 1 SKIP이 2회씩 동일했고 잔여 FAIL은 TC-142뿐이다.

## 16. 2차 중계 테스트 (2026-11-24)

날짜: 2026-11-24. 브랜치 `feat/phase2-relay`. 제품 코드는 고치지 않았다. `devin_*`는 수정하지 않았다. 커밋 없음. 연결된 폰은 건드리지 않았다. `wrangler login`/`deploy`는 실행하지 않았다.

### 16.1 단계 결과

`bash tool/test_all.sh`는 끝내지 못했다. flutter 스위트에 끝나지 않는 테스트(TC-205, TC-211, TC-227)가 있어 러너가 그 단계에서 멈춘다. 아래는 같은 날 따로 돌린 단계다.

| 단계 | 결과 | 집계 |
|---|---|---|
| `npx tsc --noEmit` (relay) | PASS | 종료 코드 0 (타입 캐스트 수정 후) |
| `npx vitest run --max-workers=1 --no-isolate` | FAIL | 6 PASS / 5 FAIL / 1 SKIP |
| `dart test` (fd_core 전체) | FAIL | 105 PASS / 1 FAIL. 실패는 TC-240뿐 |
| `flutter test` (tc_relay + tc_connector) | 미완료 | TC-204·206·207·220·221·225 PASS. TC-205 20초 타임아웃. TC-222·223·224 FAIL. TC-211·227은 프레임이 끝나지 않아 스위트가 그 뒤에 진행되지 않음 |
| flutter 재실행(흔들림) | 미실시 | 스위트가 끝나지 않아 2회차를 돌리지 못했다 |
| dart 재실행 | TC-240은 2회 모두 같은 실패. 통과 TC는 반복에서 흔들리지 않았다 |

감시 회귀 `tc_watchdog_test`(13초/500 ms 스케일)는 dart 스위트 안에서 PASS.

### 16.2 새 테스트

가짜 중계: `packages/fd_core/test/support/fake_relay.dart` (§18.3.2·§18.3.3만으로 작성).

| 파일 | TC |
|---|---|
| `packages/fd_core/test/tc_relay_test.dart` | TC-200, 201, 202, 203, 210, 212, 226, 230, 231, 240, 253, 280 |
| `app/test/tc_relay_test.dart` | TC-204, 205, 206, 207, 211, 220~225, 227, 228, 232, 233, 241~248, 250~252, 255, 256, 281~283, 290~293 |
| `relay/test/tc_relay.test.ts` | TC-257, 260~272 |
| `app/test/tc_connector_test.dart` | TC-60~63을 중계 꺼짐(`relayBaseUrl == ''`) 경로에 연결 |

### 16.3 FAIL (단언은 유지)

| TC | 관찰 | 기대 | 의심 파일 (시그니처만) |
|---|---|---|---|
| TC-240 | 리셋된 TCP에 접속하면 로그 `relay_fail.stage=socket`인데 던진 코드는 `RELAY_UNAVAILABLE` | `SocketException`은 `NET_NO_INTERNET` (§18.4.4) | `packages/fd_core/lib/src/transport/relay_transport.dart` — `connectRelay({baseUrl, roomId, role, timeout, httpClientFactory, random})` |
| TC-205 | `connectHost`가 8초·20초 안에 돌아오지 않음 | LAN 소켓 실패 뒤 중계로 연결, `route == relay`, A4 `중계로 연결됨` | `app/lib/android/client_controller.dart` — `connectHost`, `_connectWithRelay` |
| TC-222 (Android 절반) | `connectPair` 결과가 `NET_PC_OFFLINE` | 주입한 승인 대기 뒤 `PAIR_TIMEOUT` | `app/lib/android/client_controller.dart` — `pairApprovalTimeout`, `_connectWithRelay` |
| TC-223 | `pendingApproval`이 8초 안에 열리지 않음 | guest가 끊기면 승인 창이 닫히고 토큰이 바뀌며 배너 없음 | `app/lib/windows/server_controller.dart` — `askApproval`, `pendingApproval` |
| TC-224 | 승인 대기가 열리기 전에 타임아웃 | 두 번째 pair는 `AUTH_TOKEN_INVALID`, 10초 인증 타이머로 닫히지 않음 | `app/lib/windows/server_controller.dart` — `_acceptTransport`, `_handleAuth` |
| TC-263 | 텍스트·바이너리가 상대에 도착하지 않고 5초 타임아웃 | 종류와 바이트 그대로 양방향 전달 | `relay/src/room.ts` — `webSocketMessage` |
| TC-264 | 1 MiB 전달 대기 5초 타임아웃 | 1,048,576 B 전달, 1,048,577 B는 close 1009 | `relay/src/room.ts` — `webSocketMessage` |
| TC-266 | role 교체 시나리오 20초 타임아웃 | 옛 소켓 4101, 반대 role 4102, 새 소켓은 전달 유지 | `relay/src/room.ts` — `fetch`, `webSocketClose` |
| TC-267 | close code 전파 20초 타임아웃 | 1000·4000~4005 그대로, 1001·코드 없음은 4104 | `relay/src/room.ts` — `webSocketClose` |
| TC-269 | hibernation 뒤 전달 20초 타임아웃 | `evictDurableObject` 뒤에도 전달·4101/4102·4001 전파 | `relay/src/room.ts` — attachment/tag 복원 |

TC-257의 `limit` 문구 → `quota`는 vitest에서 PASS(§18.3.2). TC-240의 소켓 매핑만 실패로 남겼다.

### 16.4 이번 실행에서 확인한 PASS

fd_core: TC-200, 201, 202, 203, 210, 212, 226, 230, 231, 253, 280. 기존 TC-01·TC-02·TC-18·TC-52(감시)도 새 기대값으로 PASS.

app (부분): TC-204, 206, 207, 220, 221, 225.

relay: TC-257, 260, 261, 262, 265, 268, 270, 271.

### 16.5 SKIP

| TC | 사유 |
|---|---|
| TC-272 | 테스트 불가: 주입 지점 없음 (workerd에 `child_process` 없음). 판정은 `npx tsc --noEmit`이며 2026-11-24에 PASS |

### 16.6 기존 테스트 변경 (old → new)

| 테스트 | old | new |
|---|---|---|
| `pair_uri_test` 왕복 | `v` 미검사 | `encode`가 `fd1://pair?v=2&`로 시작. `v=1`은 `QR_INVALID`가 아님 |
| `pair_uri_test` 거절 | `v=2` → `QR_INVALID` | `v=3`와 `v` 없음 → `QR_INVALID` |
| `tc_core_test` TC-01 | `fd1://pair?v=1` | `fd1://pair?v=2&` |
| `tc_core_test` TC-02 | `v=2` → `QR_INVALID` | `v=3`와 `v` 없음 → `QR_INVALID` |
| `tc_core_test` TC-18 | `hello.v=2` → 4002 `PROTO_VERSION` | `hello.v=1`과 `v=3` → 4002 `PROTO_VERSION` |
| `tc_watchdog_test` TC-52 | 15초, 틱 1초(주입 불가) | 13초, 틱 500 ms를 10배 축소. 여유는 틱 1회 + 400 ms |
| `widget_test` | `CONN_LOST`에 '연결이 끊어졌습니다' 포함 | 설계 §18.9 문구 전체. `PROTO_VERSION`도 §18.9 문구 전체 |
| `tc_connector_test` TC-60~63 | `connectToHost`만 | 이름에 relay disabled를 달고, `ClientController(relayBaseUrl: '')`가 1차 코드를 내며 중계 함수를 호출하지 않는 검사를 추가. `connectToHost` 단언은 유지 |

### 16.7 흔들림

TC-240은 두 번 같은 코드(`RELAY_UNAVAILABLE`, 로그 stage는 나중 실행에서 `socket`)로 실패했다. 통과한 dart TC는 반복에서 다른 결과가 나오지 않았다. flutter는 스위트가 끝나지 않아 2회차를 돌리지 못했다.

### 16.8 검증 이관 (㉓~㉚, §10.4)

스크립트로 대신하지 않는다.

- ㉓ 다른 망에서 신뢰 기기로 연결: 실제 모바일 데이터 + 사용자가 배포한 Worker.
- ㉔ 중계로 PC → 휴대폰: SAF 실제 쓰기, 확인 창 실기기.
- ㉕ 중계로 휴대폰 → PC: SAF 실제 읽기.
- ㉖ 다른 망에서 첫 페어링: 실제 카메라 스캔 + PC 창.
- ㉗ 중계 전송 중 끊김: 실제 망 차단(비행기 모드).
- ㉘ 연결 불가 안내: 실제 인터넷 끊김·PC 앱 종료.
- ㉙ 같은 망이면 직접: 실제 같은 WiFi.
- ㉚ 신뢰 해제 후 중계 차단: 실기기.
- ⑥·⑪·⑲ 같은 망 회귀, ①~⑤ 간단 회귀.
- 결과서에 적을 항목: ㉔ 전송 1회의 DO 요청 수, 중계 속도(참고 2 MB/s), 설계서 §18.16-6 미확인 사항(DO 한도 예외 문구, Error 1027 상태 코드, 수신 20:1 과금).

## 17. 2차 재테스트 1 (보완 2차-1 이후, 2026-11-24)

제품 코드는 고치지 않았다. `devin_*`는 수정하지 않았다. 커밋 없음. 폰 없음. `wrangler login`/`deploy` 없음.

### 17.1 단계 결과

| 단계 | 결과 | 집계 |
|---|---|---|
| `npx tsc --noEmit` | PASS | 종료 코드 0 |
| `npx vitest run --max-workers=1 --no-isolate` | FAIL | 16 PASS / 5 FAIL / 1 SKIP (22). 실패는 모두 HTTP 429 |
| `dart test` (fd_core) | PASS | 106 PASS |
| `flutter test` | FAIL | 138 PASS / 1 SKIP / 7 FAIL. 추가 1건은 `devin_relay_windows_test` 임시 폴더 삭제 잠금(errno 32) |
| `env -u USERPROFILE flutter test` | FAIL | 139 PASS / 1 SKIP / 6 FAIL. 위 잠금은 재발하지 않음 |

`relay/test`를 `-t TC-26`으로 따로 돌리면 TC-263·264·266·267은 통과한다. TC-269만 같은 프로세스의 접속 수가 30을 넘겨 429가 된다. 단독(`-t TC-269`)은 통과한다.

### 17.2 남은 FAIL

| TC | 관찰 | 기대 | 의심 |
|---|---|---|---|
| TC-211 | A6 [다시 시도] 뒤에 `모바일 데이터 사용` 창이 없다 | `route == relay`이고 모바일 데이터면 A6도 같은 확인 창(§18.6.1) | `app/lib/android/screens/result_screen.dart` `_retry` — 창 없이 Transfer/Connecting으로 교체 |
| TC-224 (a) | 승인 대기 중 LAN pair 세션이 5초 안에 닫히지 않음. (b)(c)는 통과 | LAN 두 번째 pair → `AUTH_TOKEN_INVALID`, 첫 승인 창 유지(§18.16-12, §18.5.4-7) | `app/lib/windows/server_controller.dart` `_handleAuth` — `_approvalPending` 거절이 `room == pair`에만 있음. LAN은 `room == null`이라 잠금을 안 본다 |
| TC-245, TC-283 | LAN 인증까지 끝나면 `state == connected`, 중계 호출 0, `failure == null`, `route == null` | `route == lan`, 중계 0회(§18.6) | `app/lib/android/client_controller.dart` `_connectWithRelay` / `_finishConnect` — LAN 성공 뒤 `route`가 비어 있음 |
| TC-247 | 저장소에서 기기가 사라진 뒤 `pump`해도 카드 `Galaxy S24`가 남음 | 해제 즉시 카드에서 사라짐(§18.5.5) | `app/lib/windows/main_screen.dart` 신뢰 카드 — 해제 후 목록 갱신 |
| TC-252 | `v=1` QR `connectPair` 결과 `RELAY_UNAVAILABLE` | `PROTO_VERSION`(`QR_INVALID` 아님, §18.7) | `app/lib/android/client_controller.dart` `connectPair` — 버전 판정보다 중계 실패가 앞섬 |
| TC-269, `devin_room.test.ts` 4건 | 업그레이드 429 | 101 뒤 규칙 검사 | 테스트가 60초 안에 방 접속 30회를 넘김(`CONNECT_LIMIT`). 제품 전달 버그로 보지 않음. `devin_*`는 수정하지 않음 |

### 17.3 보완 2차-1 §4 판정

| 주장 | 판정 | 이유 |
|---|---|---|
| TC-224 두 번째 중계 guest는 `AUTH_TOKEN_INVALID`가 될 수 없다 | 일부 수용 | §18.16-12와 고친 테스트 설계가 맞다. 중계 절반은 승인 취소·토큰 교체·미페어링으로 고쳤고 통과. LAN 절반은 사양상 가능하므로 유지. 제품이 LAN에서 잠금을 안 본다 |
| TC-228 trusted+`auth{pair}`는 `AUTH_UNKNOWN_DEVICE` | 수용 | §18.5.2. 기대값을 고친 뒤 통과 |
| TC-232 `peerPresent == true`는 구조적으로 불가능 | 수용 | §18.3.3에서 ready 시점 host는 4102로 닫혀 `ready.peer`는 false. 설계의 "3초 안에 세션 성립"으로 바꿈. 통과 |
| TC-242 자기 `close`는 상대 코드가 아니다 | 수용 | `FakeRelay.closeRole`로 중계가 코드를 보내게 함. 기대 코드는 유지. 통과 |
| TC-283 가짜 LAN이 인증을 안 끝내서 중계로 감 | 수용(설정만) | 서버가 `auth_ok`/`share_info`를 보내게 고침. 그 뒤에도 `route`가 null. 단언은 유지 |
| TC-290 쿼리까지 지우는 것은 사양이 아님 | 수용 | §18.16-4 정규식은 43자만 `/v1/room/***`로 바꾼다. `?role=guest`는 남는다. 43자 부재 단언은 유지. 통과 |
| TC-263·264 바이너리는 Blob | 수용 | `arrayBuffer()`로 읽고, 소켓마다 메시지를 버퍼. 단독·필터 실행은 통과 |
| TC-205 연결 후 화면에서 중계 문구를 찾을 수 없다 | 수용 | `_finishConnect`가 stage를 `lan`으로 되돌림(§18.6). 연결 중 단계 순서로 문구를 본다. 통과 |
| testWidgets 14개의 I/O가 fake-async 밖에 있음 | 수용 | `tester.runAsync`로 감쌈. 스위트가 끝남 |
| TC-282 accept/connect 교착 | 수용 | 두 future를 동시에 시작. 통과 |

### 17.4 고친 테스트 (설계보다 느슨하지 않음)

- TC-205: 연결이 끝난 뒤의 `중계 서버로 연결하는 중` 단언 → 연결 중 A3가 `PC에 연결하는 중` 다음 `중계 서버로 연결하는 중`을 그리는지, `route == relay`·A4 `중계로 연결됨`·`auth_ok.hosts`. 설계의 순서·결과와 같음.
- TC-224: 중계 두 번째 guest의 `AUTH_TOKEN_INVALID` → (a) LAN은 `AUTH_TOKEN_INVALID`+창 유지, (b) 4101/4102·승인 취소·토큰 교체·미페어링, (c) 11초 뒤에도 세션이 살아 있음. 고친 설계 §10.3과 같음.
- TC-227: `4817`·`0초`의 `findsOneWidget` → `findsWidgets`. 문구가 있는지는 그대로다.
- TC-228: trusted+`pair` 기대 `AUTH_TOKEN_INVALID` → `AUTH_UNKNOWN_DEVICE`. §18.5.2·고친 설계.
- TC-232: `peerPresent == true` → `peerPresent == false`이고 3초 안에 `peer_joined`와 새 세션, 재접속 지연 0초. "받은 파일 건너뜀"은 전송 하네스가 없어 이번에 단언을 추가하지 않음(기존에도 없었음).
- TC-242: 클라이언트 `transport.close(code)` → 중계 `closeRole`. 기대 코드 표는 그대로. 핸드셰이크 시간 초과 → `NET_PC_OFFLINE`을 더함.
- TC-245·TC-283: LAN 서버가 인증을 마치도록 함. `route == lan`·중계 0회는 유지.
- TC-255: `quota`가 한 마이크로태스크만 보이던 것을, 주입 delay로 그 상태를 붙잡아 카드 문구를 봄. 기대 문구는 그대로.
- TC-256: 즉시 끝나는 delay가 타이머를 굶겨 스위트가 멈추던 것을 1ms yield로 바꿈. 시각 단언은 그대로.
- TC-282: accept와 connect를 동시에 시작. 13초 감시·`CONN_LOST` 문구는 그대로.
- TC-290: `maskRoomPaths` 기대에서 `?role=guest`를 남김. 43자 방 ID 부재·`room: "***"`는 그대로.
- TC-292: 던진 `SocketException`은 서브넷 판정에 안 들어가므로, TC-60과 같이 `connectToHost`+거절 소켓+WiFi 목. `NET_DIFFERENT_NETWORK`·중계 0회는 그대로.
- `app/test/tc_relay_test.dart`의 `testWidgets`: 실제 I/O를 `tester.runAsync`로 감싸고 tearDown I/O도 같은 존에서 닫음. 단언은 그대로.
- `relay/test/tc_relay.test.ts`: 소켓을 연 직후 메시지·close를 버퍼. 바이너리는 Blob이면 `arrayBuffer()`. 바이트·close code 기대는 그대로.
- `fake_relay.dart`: `closeRole`만 추가. 기존 방 동작은 그대로.

### 17.5 건너뜀

- TC-272: vitest `it.skip`. workerd에 `child_process`가 없음. `tsc --noEmit` PASS로 판정.
- TC-152: 기존 skip. sealed `Message`라 알 수 없는 offer kind를 넣을 공개 API가 없음.
- §10.4 실기기·실창(㉓~㉚, 같은 망 ⑥·⑪·⑲, ①~⑤ 회귀): 폰 없음, `wrangler deploy` 안 함.

## 18. 2차 재테스트 2 (보완 2차-2 이후, 2026-11-24)

제품 코드는 고치지 않았다. `devin_*`는 수정하지 않았다. 커밋 없음. 폰 없음. `wrangler login`/`deploy` 없음.

### 18.1 단계 결과

| 단계 | 결과 | 집계 |
|---|---|---|
| `npx tsc --noEmit` | PASS | 종료 코드 0 |
| `npx vitest run --max-workers=1 --no-isolate` | PASS | 21 PASS / 1 SKIP (22). TC-269 포함, 429 없음 |
| `dart analyze --fatal-infos` (fd_core) | PASS | No issues found |
| `dart test` (fd_core) | PASS | 106 PASS |
| `flutter test` | PASS | 145 PASS / 1 SKIP (TC-152) |
| `env -u USERPROFILE flutter test` | PASS | 145 PASS / 1 SKIP (TC-152) |
| `tool/test_all.sh` (2회, TC-256 수정 후) | PASS | 아래 표. 로그 `.l-stack/test_run.log` |

`tool/test_all.sh` 2회 단계:

| 단계 | 결과 |
|---|---|
| analyze_fd_core | PASS 2s |
| analyze_app | PASS 7s |
| relay (`npm ci` + `tsc` + vitest) | PASS 11s. 21 PASS / 1 SKIP |
| dart_test | PASS 27s. 106 PASS |
| flutter_test | PASS 56s. 145 PASS / 1 SKIP |
| flutter_test_no_userprofile | PASS 57s. 145 PASS / 1 SKIP |
| build_apk | PASS 8s |
| android_activity | PASS 2s |
| saf_parent | PASS 1s |
| error_report_net | PASS 0s |
| crash_recorder | PASS 1s |
| single_instance | PASS 1s |
| build_windows | PASS 10s |

1회 `test_all.sh`(수정 전) 는 집계에 안 넣는다. relay는 바로 앞 vitest가 `esbuild.exe`를 잡아 `npm ci`가 EPERM(exit 127)이었다. flutter_test는 TC-256이 `quota` 전에 `connecting`을 보고 실패했다. 나머지 단계는 PASS였다. 잠금이 풀린 뒤 2회는 위 표대로 PASS.

### 18.2 남은 FAIL

없다. 개별 스위트와 2회 `test_all.sh` 모두 통과.

### 18.3 보완 2차-2 주장

「테스트가 틀렸다」는 주장이 없어 기대값을 내리지 않았다. TC-269가 전체 실행에서만 429라는 지적은 맞다. 제품 한계(30회/60초) 코드는 안 봤다. 접속마다 `cf-connecting-ip`를 달리 주고, TC-268은 가짜 limiter의 429 `rate_limited`를 그대로 둔다.

5633eea 이후 바뀐 테스트(§17.4)를 §10과 다시 봤다. 설계보다 느슨해진 단언은 없다. TC-232의 「받은 파일 건너뜀」은 5633eea부터 전송 하네스가 없어 단언이 없다. 이번에도 넣지 않았고, 느슨하게 한 것도 아니다.

### 18.4 고친 테스트 (old → new, 느슨하지 않음)

- `relay/test/tc_relay.test.ts` `upgradeHeaders`: 헤더에 IP 없음(빈 키로 30회 공유) → 업그레이드마다 `172.16.x.x`. devin 스위트의 `10/8`과 안 겹친다. 상태·바이트·close code 기대는 그대로. TC-268은 여전히 429 `x-fd-error: rate_limited`, 바인딩 없으면 101.
- TC-256: sleep이 1 ms 되어 루프가 `connecting`으로 돌아간 뒤에 `state == quota`를 보던 것 → trusted 링크가 `quota`인 채 sleep에 들어갈 때 상태와 지연을 기록. 시각 단언 `|(actual-expected)| < 3초`는 그대로. 기대 시각 공식도 그대로.

### 18.5 ㉓~㉝ 매핑

| 항목 | 스크립트 | 상태 |
|---|---|---|
| ㉓ | TC-200~207 | PASS. 실기기는 §18.6 |
| ㉔ | TC-210, TC-211 | PASS. SAF·실기기는 §18.6 |
| ㉕ | TC-212 | PASS. SAF는 §18.6 |
| ㉖ | TC-220~228 | PASS. 카메라·PC 창은 §18.6 |
| ㉗ | TC-230~233 | PASS. 실제 망 차단은 §18.6. TC-232 「받은 파일 건너뜀」은 단언 없음(§18.3) |
| ㉘ | TC-240~244 | PASS. 실인터넷·앱 종료는 §18.6 |
| ㉙ | TC-245, TC-246 | PASS. 같은 WiFi는 §18.6 |
| ㉚ | TC-247, TC-248 | PASS. 실기기는 §18.6. 연결 중 해제는 `AUTH_REVOKED`+4004·링크 없음. 대기만 하는 close 1000은 따로 없다 |
| ㉛ | TC-250~253 | PASS |
| ㉜ | TC-255~257 | PASS |
| ㉝ | TC-260~271 PASS. TC-272 | SKIP. 사유는 §18.6. 판정은 relay 단계 `tsc --noEmit` PASS |

### 18.6 건너뜀·검증 이관

- TC-272: vitest `it.skip`. workerd에 `child_process`가 없다. `tsc --noEmit` PASS.
- TC-152: 기존 skip. sealed `Message`라 알 수 없는 offer kind를 넣을 공개 API가 없다.
- 스크립트로 대신하지 않는다. 폰 없음, `wrangler deploy` 안 함.
- ㉓ 다른 망에서 신뢰 기기로 연결: 실제 모바일 데이터 + 사용자가 배포한 Worker.
- ㉔ 중계로 PC → 휴대폰: SAF 실제 쓰기, 확인 창 실기기.
- ㉕ 중계로 휴대폰 → PC: SAF 실제 읽기.
- ㉖ 다른 망에서 첫 페어링: 실제 카메라 스캔 + PC 창.
- ㉗ 중계 전송 중 끊김: 실제 망 차단(비행기 모드).
- ㉘ 연결 불가 안내: 실제 인터넷 끊김·PC 앱 종료.
- ㉙ 같은 망이면 직접: 실제 같은 WiFi.
- ㉚ 신뢰 해제 후 중계 차단: 실기기.
- ⑥·⑪·⑲ 같은 망 회귀, ①~⑤ 간단 회귀.
- 결과서에 적을 항목: ㉔ 전송 1회의 DO 요청 수, 중계 속도(참고 2 MB/s), 설계서 §18.16-6 미확인 사항(DO 한도 예외 문구, Error 1027 상태 코드, 수신 20:1 과금).

## 19. 2차 재테스트 3 (보완 2차-3 이후, 2026-11-25)

기준: 설계서 §18(§18.16), 테스트설계서 §10.3, 실기기 `검증_결과서_2차_1회차`(㉖ W2 미닫힘, ㉚ CONN_LOST 문구). 제품 구현 본문은 열지 않고 `trail skeleton`으로 시그니처만 확인했다. 제품 코드·`devin_*` 미수정, 커밋·기기·`wrangler` 조작 없음.

### 19.1 단계 결과 (각 1회)

| 단계 | 결과 | 집계 |
|---|---|---|
| `npx tsc --noEmit` (relay) | PASS | 종료 코드 0 |
| `npx vitest run --max-workers=1 --no-isolate` | PASS | 21 PASS / 1 SKIP (22) |
| `dart analyze --fatal-infos` (fd_core) | PASS | 이슈 0 |
| `dart test` | PASS | 106 PASS |
| `flutter analyze --fatal-infos` | PASS | 이슈 0 |
| `flutter test` | FAIL | 153 PASS / 1 SKIP / 1 FAIL (`tc_relay_test.dart` TC-227) |
| `bash tool/test_all.sh` | FAIL | 11단계 PASS(analyze 2 · relay · dart_test · build_apk · android_activity · saf_parent · error_report_net · crash_recorder · single_instance · build_windows), flutter_test·flutter_test_no_userprofile 2단계 FAIL(각 153 PASS / 1 SKIP / 1 FAIL). `fail=1` |

두 flutter 스위트의 FAIL은 같은 TC-227 한 건이고 SKIP은 기존 TC-152다.

### 19.2 새·강화 테스트 (old → new, 설계보다 느슨하지 않음)

- TC-227(W2 닫힘): 테스트가 `PairApprovalDialog`를 직접 스택하고 `0초`·`4817`을 `findsWidgets`로 느슨하게 둠 → W1 리스너가 띄운 실제 다이얼로그를 쓰고, Esc·바깥 클릭에는 남는지 확인한 뒤 [허용]·[거부]·카운트다운 0 후 `find.byType(PairApprovalDialog)`와 `새 기기 연결 요청`이 **위젯 트리에서 사라짐**을 단언. 기기명·4자리 코드·첫 포커스 [거부]·W1 불투명도 0.3·A3 같은 코드 단언은 그대로다.
- TC-227(대기 중 guest 이탈): 없음 → 실제 pair guest가 승인 대기 중 끊기면 W2가 닫히는 테스트 추가. §10.3 TC-223의 "승인 요청 취소(창 닫힘)"를 위젯 수준에서 확인하며 기대를 낮추지 않았다.
- TC-247(연결 중 해제): 카드·`AUTH_REVOKED`+4004·링크 없음만 확인 → 여기에 `roomLinkFor(deviceId) == null`, 1.5초 뒤에도 그 trusted 룸의 업그레이드 수가 늘지 않음(재접속 없음)을 더함. 기존 단언은 그대로.
- TC-247(대기 중 해제): 없음 → 링크가 `waiting`일 때 W1 [해제] 후 카드 즉시 제거, 중계가 본 host 소켓의 close 1000을 관측, 재접속 없음·업그레이드 수 불변을 확인. `fake_relay.dart`에는 관측용 close-code 맵만 추가했고 라우팅·close 동작은 바꾸지 않았다.
- TC-248: 다른 `Identity`로 붙여 `NET_PC_OFFLINE`을 얻던 것 → **해제된 바로 그 phone identity**로 붙여 trusted 룸에 host가 없음(`peerPresent == false`)과, 같은 컨트롤러로 연결→해제→재탭해도 `NET_PC_OFFLINE`임을 단언. 기대 코드는 §10.3 그대로.
- §4.1 내비게이션: 없음 → 중계 `CONN_LOST` A6에서 [완료] 누르면 A1로 `popUntil(first)`되고 dead A4가 스택에 남지 않으며, A1에서 신뢰 PC 탭이 재연결을 시작함을 확인. 주입 지점이 있어 skip 없음.

### 19.3 남은 FAIL

| TC | 관찰 | 기대 | 의심 파일(시그니처만) |
|---|---|---|---|
| TC-227 카운트다운 0 | `approvalSeconds == 0`·`notifyListeners()` 뒤에도 `PairApprovalDialog` 1개와 `새 기기 연결 요청`이 남고 `server.pendingApproval`도 `PairRequest` 유지 | 0이면 자동 거부되고 W2가 위젯 트리에서 사라짐(§10.3 TC-227). [허용]·[거부]·guest 이탈은 닫힘 | `app/lib/windows/server_controller.dart` `_onTick(void)`, `_clearApproval(void)`, `rejectPairing()`/`approvePairing()`/`_finishApproval(PairDecision)` · `app/lib/windows/pair_approval_dialog.dart` `_closeWhenDone(void)`. 실기기 ㉖ 관찰과 같음 |

보강 관찰: 컨트롤러의 tick을 실제 1.3초 기다리거나 fake clock을 2초 진행해도 `approvalSeconds`는 1에서 내려가지 않았다. 제품 동작을 우회하는 래퍼·완화 단언을 넣지 않고 실패를 유지했다.

### 19.4 건너뜀·이관

- TC-152: 기존 SKIP. `Message`가 sealed라 알 수 없는 offer kind를 넣어 `send_offer`를 보낼 공개 API가 없음.
- TC-272: vitest `it.skip`. workerd에 `child_process` 없음(relay 단계 `tsc --noEmit` PASS로 대체).
- 기기 조작·`wrangler deploy`·커밋 없음. §18.6·§18.5의 실기기 검증 이관 항목은 그대로.

## 20. 2차 재테스트 4 (보완 2차-4 이후, 2026-11-25)

기준: 설계서 §18(§18.16), 테스트설계서 §10.3, 실기기 `검증_결과서_2차_1회차`. 보완 2차-4(`49cf52f`: 승인 카운트다운 0이면 시간 초과와 같이 종료, TC-227·검증 ㉖) 이후 각 단계 1회 재실행. 제품 구현 본문은 열지 않고 시그니처만 확인했다. 제품 코드·`devin_*` 미수정, 커밋·기기·`wrangler` 조작 없음. 이번 재테스트에서 고친 테스트 없음.

### 20.1 단계 결과 (각 1회)

| 단계 | 결과 | 집계 |
|---|---|---|
| `flutter test --plain-name "TC-227"` (app) | PASS | 2 PASS(W2 닫힘, 대기 중 guest 이탈) |
| `npx tsc --noEmit` (relay) | PASS | 종료 코드 0 |
| `npx vitest run --max-workers=1 --no-isolate` | PASS | 21 PASS / 1 SKIP (22) |
| `dart analyze --fatal-infos` (fd_core) | PASS | 이슈 0 |
| `dart test` | PASS | 106 PASS |
| `flutter analyze --fatal-infos` | PASS | 이슈 0 |
| `flutter test` | PASS | 155 PASS / 1 SKIP (156) |
| `bash tool/test_all.sh` | PASS | 13단계 모두 PASS(analyze_fd_core · analyze_app · relay · dart_test · flutter_test · flutter_test_no_userprofile · build_apk · android_activity · saf_parent · error_report_net · crash_recorder · single_instance · build_windows), `fail=0` |

### 20.2 남은 FAIL · 테스트 변경

- 남은 FAIL 없음. §19.3의 TC-227 카운트다운 0 FAIL은 보완 2차-4에서 해소되어 targeted · 전체 flutter 스위트 · `test_all.sh` 세 곳 모두 통과.
- 재테스트 4에서 고친 테스트 없음. 단언 완화·제품 동작 우회 없음. 앱 스위트가 153→155 PASS로 늘어난 것은 보완 커밋의 `devin_pair_fix3_test.dart` 추가분이며, 이 파일은 수정하지 않았다.
- SKIP은 기존 2건 그대로: TC-152(sealed `Message`), TC-272(workerd `child_process`; relay `tsc --noEmit` PASS로 대체).
- 기기 조작·`wrangler deploy`·커밋 없음. §18.5·§18.6의 실기기 검증 이관 항목은 그대로.
