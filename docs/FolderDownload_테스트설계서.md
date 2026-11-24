# FolderDownload 테스트 설계서 (1차)

작성일: 2026-11-17 · 기준: `FolderDownload_설계서.md` §0 필수 통과 목록, `00-결정사항.md`

## 1. 원칙

- **7단계 테스트는 스크립트로만 한다.** 실제 앱 화면 조작은 8단계 검증에서 하며, 스크립트 테스트가 모두 통과한 뒤에만 시작한다(사용자 지시, 2026-11-17).
- 실행기: pi(grok). 테스트 로그가 길면 `headroom_compress`로 압축한다.
- 각 필수 통과 항목(①~⑦)은 하나 이상의 테스트 케이스(TC)에 연결된다. 스크립트로 확인할 수 없는 부분은 사유와 함께 "검증 이관"으로 표시한다.

## 2. 테스트 환경과 제약

| 항목 | 상태 | 영향 |
|---|---|---|
| Flutter 3.29.3, Dart SDK | 있음 | `dart test`, `flutter test` 가능 |
| Visual Studio C++ 워크로드 | **없음** | `flutter build windows` 불가. Windows 화면 검증 전에 설치가 필요하다. 위젯 테스트(`flutter test`)는 flutter_tester에서 실행되므로 가능 |
| Android 기기 | 미연결(사용자가 검증 시 연결 예정) | SAF, 카메라, 실제 WiFi 동작은 검증 단계로 이관 |
| Android 라이선스 | 일부 미승인 | APK 빌드가 실패할 수 있음. 빌드 실패는 테스트 결과서에 기록 |

## 3. 테스트 계층

| 계층 | 도구 | 위치 | 대상 |
|---|---|---|---|
| L1 단위 | `dart test` | `packages/fd_core/test/` | URI, 암호, 프레임, 경로, 스캐너, 수신기 로직 |
| L2 통합(루프백) | `dart test` | `packages/fd_core/test/loopback_*` | 127.0.0.1 실제 WebSocket, 서버 세션 ↔ 클라이언트 세션, LocalFileSource → LocalDirDestStore/MemoryDestStore |
| L3 위젯 | `flutter test` | `app/test/` | W1/A4/A5/A6/A7 상태별 표시, 오류 문구, 설정 저장 |
| L4 빌드·정적 | 스크립트 | `tool/test_all.sh` | `dart analyze`, `flutter analyze`, `flutter build apk --debug` |

전체 실행 스크립트 `tool/test_all.sh`(테스트 단계에서 작성): L4 정적 분석 → L1/L2 → L3 → APK 빌드 순서로 실행하고, 단계별 결과(PASS/FAIL, 소요 시간)를 `.l-stack/test_run.log`에 남긴다.

## 4. 필수 통과 항목 ↔ 테스트 케이스 매핑

| 필수 통과 | 스크립트 TC | 검증 이관(사유) |
|---|---|---|
| ① QR 표시 | TC-01, TC-02, TC-03 | 실제 Windows 창에 QR이 표시되는지(VS 필요) |
| ② 페어링, 양쪽 연결 상태 | TC-10~TC-18 | 실제 카메라 스캔(기기 필요) |
| ③ Windows 폴더 선택 | TC-20~TC-24 | 폴더 선택 창 조작(VS 필요) |
| ④ Android 저장 폴더 선택 | TC-30, TC-31 | SAF 선택 창과 Kotlin 채널 동작(기기 필요) |
| ⑤ 전체 구조 복사 | TC-40~TC-49 | SAF 실제 쓰기(기기 필요) |
| ⑥ 진행률과 끊김 오류 | TC-50~TC-56 | 실제 네트워크 차단 시 화면 표시(기기와 VS 필요) |
| ⑦ 다른 네트워크 실패 | TC-60~TC-63 | 실제 다른 WiFi나 모바일 데이터 환경(기기 필요) |

## 5. 테스트 케이스

표기: 입력 → 기대 결과. 계층은 괄호 안에 적는다.

### ① QR 표시

- **TC-01 (L1)** `PairUri` 생성 → 파싱 왕복: 필드가 모두 일치. `k`는 32B, `t`는 16B, `h`는 1~4개, `v=1`.
- **TC-02 (L1)** 잘못된 URI(스킴 오류, `v=2`, `k` 31B, `t` 누락, `h` 빈 값) → `QR_INVALID`.
- **TC-03 (L3)** W1 위젯을 `listening` 상태(가짜 컨트롤러)로 렌더링 → `QrImageView`, 카운트다운 텍스트, `IP:포트` 텍스트가 존재. `NET_NO_LAN`이면 QR이 없고 배너가 표시됨.
- **TC-04 (L1)** 토큰 수명: 5분이 지나면(가짜 시계) 새 토큰이 생성되고 이전 토큰은 무효. IP 후보가 바뀌어 QR을 갱신해도 토큰은 유지.

### ② 페어링과 연결 상태

- **TC-10 (L1)** 핸드셰이크 키 유도: 양쪽이 같은 `k_a2w`/`k_w2a`를 얻음. sW를 바꾸면 키가 달라짐.
- **TC-11 (L1)** 프레임 암복호 왕복. counter 건너뜀이나 재전송 → 오류. 변조된 태그 → 오류.
- **TC-12 (L2)** pair 성공: 루프백 서버(현재 토큰) ← 클라이언트 `auth{pair, token}` → `auth_ok{deviceId, deviceName, hosts, port}`. 서버 신뢰 목록에 클라이언트가 추가되고 토큰이 교체됨. 클라이언트는 `share_info`를 수신.
- **TC-13 (L2)** 같은 토큰으로 두 번째 pair → `AUTH_TOKEN_INVALID`, close 4001.
- **TC-14 (L2)** 만료된 토큰 → `AUTH_TOKEN_INVALID`.
- **TC-15 (L2)** resume: 신뢰된 기기 → `auth_ok`. 신뢰되지 않은 기기 → `AUTH_UNKNOWN_DEVICE`.
- **TC-16 (L2)** 클라이언트가 잘못된 sW로 연결 → 서버 복호 실패 → close 4001 → 클라이언트 오류 `AUTH_KEY_MISMATCH`.
- **TC-17 (L2)** 활성 세션 A가 있을 때: 다른 기기 B가 연결 → `SESSION_BUSY`(4003). 같은 기기 A가 재연결 → 옛 세션 4005, 새 세션 활성.
- **TC-18 (L2)** `hello.v=2` → `hello_err PROTO_VERSION` + 4002. 신뢰 해제 → `AUTH_REVOKED` + 4004, 클라이언트 오류 코드 매핑 확인(§5.2 표 전체를 파라미터화 테스트).
- **TC-19 (L3)** 컨트롤러 상태 `connected(device)` → W1 상단 "연결됨: <기기명>", A4 상단 "연결됨" + PC 이름.

### ③ Windows 폴더 선택

- **TC-20 (L1)** 스캐너: 임시 폴더 트리(중첩 3단계, 빈 폴더, 0B 파일, 한글 이름, `Thumbs.db`, `desktop.ini`) → 엔트리 순서가 전위 DFS(파일 먼저, 이름순), 제외 항목은 `excluded`에 집계, 통계 정확.
- **TC-21 (L1)** 링크와 정션 제외: `Link` 생성(Windows에서 권한이 없으면 skip 표시) → 매니페스트에 없음.
- **TC-22 (L1)** 루트 이름: `D:\` → `Drive_D`. 금지 문자 치환, 빈 결과 → `PC_Folder`.
- **TC-23 (L2)** 서버에서 폴더 선택 → 연결된 클라이언트가 `share_info(scanning)` → `share_info(ready, files, dirs, bytes)`를 수신.
- **TC-24 (L2)** `manifest_req` 때마다 다시 스캔: 파일을 추가한 뒤 요청 → 새 `shareId`와 추가 파일이 포함됨. 이전 `shareId`로 `file_req` → `SHARE_CHANGED`(세션 유지). 전송 중 폴더 선택 API 호출 → 거부.

### ④ Android 저장 폴더 선택

- **TC-30 (L3)** `SafChannel`을 가짜 MethodChannel로 대체 → `pickTree` 결과가 A4에 label/저장 경로/여유 공간으로 표시. `hasPermission=false`면 `lastTreeUri`가 초기화됨.
- **TC-31 (L1)** `SafDestStore` 로직(가짜 채널): 경로 해석 캐시, `.fdtmp-*` 정리, 대소문자 무시 `stat`, `createFile`/`rename` 이름 불일치 → `FILE_WRITE_FAILED`, `SecurityException` 코드 → `DEST_NO_PERMISSION`.

### ⑤ 전체 구조 복사

- **TC-40 (L2) 핵심** TC-20 트리 + 큰 파일(20 MiB, 청크 경계 아님) + 정확히 256 KiB 파일 → 루프백 전송 → `LocalDirDestStore` 결과의 상대경로 집합(빈 폴더 포함)이 소스와 같고, 파일마다 크기와 SHA-256이 일치. 결과 `completed`.
- **TC-41 (L2)** 재실행: 같은 대상으로 다시 전송 → 모든 파일 skipped, 결과 `completed`, `ok=0`.
- **TC-42 (L2)** 충돌 `copy`(기본): 대상에 내용이 다른 같은 이름 파일 → `이름 (1).ext` 생성, 원본 보존. 확장자 없음/점 파일 이름 규칙.
- **TC-43 (L2)** 충돌 `overwrite`: 같은 상황 → 대상 파일이 새 내용으로 교체되고 사본 없음. 해시 불일치를 주입하면 기존 파일이 **보존**됨(검증 후에만 삭제).
- **TC-44 (L2)** 종류 충돌: 대상에 파일 `x`가 있는데 소스는 디렉터리 `x/` → `x (1)/` 아래에 자손 생성. 반대 경우도 확인.
- **TC-45 (L1)** 경로 검증: `..`, 절대경로, `\`, `:`, 제어문자, 255바이트 초과 세그먼트 → `DEST_INVALID_PATH`. 디렉터리가 실패하면 자손도 실패.
- **TC-46 (L2)** 해시 불일치 주입(송신 측이 틀린 sha256을 보냄) → 1회 재시도 → 또 불일치 → `FILE_HASH_MISMATCH`, 결과 `partial`, 임시 파일 없음.
- **TC-47 (L2)** 전송 중 소스 파일 크기 변경 → `FILE_CHANGED`, 나머지 파일은 계속 전송.
- **TC-48 (L2)** 페이지 분할: 엔트리 2,500개(긴 경로 포함) → 페이지가 1000개 이하이고 각 JSON ≤ 512 KiB, 전체 수신 정확.
- **TC-49 (L1)** 결과 판정표: (failed 0) completed, (failed>0, ok+skip>0) partial, (failed>0, ok+skip=0) failed, 파일 0개 → completed.

### ⑥ 진행률과 끊김 오류

- **TC-50 (L1)** 진행률 계산: `processedBytes`에 ok/skip/fail 크기와 현재 수신량이 포함, 재시도하면 현재 수신량 리셋, `totalBytes=0`일 때의 계산식.
- **TC-51 (L2)** 전송 중 `progress` 메시지가 서버에 500 ms ± 200 ms 간격으로 도착하고, 값이 단조 증가하며, 마지막 값이 총계와 일치.
- **TC-52 (L2)** 감시 타임아웃: 서버가 응답을 멈추도록(가짜 transport가 pong과 데이터를 보류) → 15초(테스트에서는 주입한 짧은 값) 후 클라이언트 `CONN_LOST`.
- **TC-53 (L2)** 전송 중 서버 소켓 강제 종료 → 클라이언트 결과 `failed(CONN_LOST)`, 대상에 `.fdtmp-*`가 없음, 서버 상태 `listening`.
- **TC-54 (L2)** 취소: 큰 파일 전송 중 `transfer_cancel` → `transfer_cancelled` 수신, 그 뒤 청크 없음, 임시 파일 삭제, 결과 `cancelled`, 서버 `connected`.
- **TC-55 (L2)** 흐름 제어: ack를 보류하면 송신 측의 미확인 바이트가 16 MiB를 넘지 않음.
- **TC-56 (L3)** A5와 W1 위젯이 진행률(%), 파일 수, 바이트, 속도를 표시. A6에 `CONN_LOST` 문구 표시.

### ⑦ 다른 네트워크 실패

- **TC-60 (L1)** `Connector` 판정(휴대폰 IP와 연결 함수 주입): 휴대폰 `192.168.1.5`, 후보 `192.168.0.12` 모두 실패 → `NET_DIFFERENT_NETWORK`.
- **TC-61 (L1)** 같은 /24 후보 실패 → `NET_UNREACHABLE`. 휴대폰 IP null + 실패 → `NET_NO_WIFI`.
- **TC-62 (L2)** 실제 소켓: 닫힌 포트의 127.0.0.1과 라우팅 불가 주소 `192.0.2.1`(TEST-NET-1)을 후보로 → 약 5초 안에 실패 판정(타임아웃 주입 가능). 하나라도 살아 있으면 그 연결을 사용.
- **TC-63 (L3)** A3 실패 화면에 코드별 문구(§8)와 [다시 시도]/[QR 다시 스캔] 버튼 표시.

### 공통·보안·로그

- **TC-70 (L1)** 로그 마스킹: `token`/`key`/`priv`/`secret` → `***`, deviceId 축약, 경로는 INFO에서 기록되지 않음. 5 MiB 순환으로 최대 5개 파일.
- **TC-71 (L1)** JSON 저장소: 원자적 저장, 모르는 `version` → `.bak`으로 옮기고 빈 상태. `conflictPolicy` 키가 없으면 `copy`.
- **TC-72 (L3)** A7 설정: 기본 선택 "같은 이름 사본 저장". 덮어쓰기 선택 → 확인 대화상자 → [사용]을 누르면 저장, [취소]를 누르면 유지.
- **TC-73 (L1)** DH 결과가 전부 0이면 연결 거부(저차수 점).
- **TC-74 (L4)** `dart analyze`, `flutter analyze` 경고 0. `flutter build apk --debug` 성공(실패하면 원인 기록).

## 6. 통과 기준

- 모든 L1~L3 TC가 PASS이고 L4 정적 분석 경고가 0이면 → 8단계 검증으로 넘어간다.
- APK 빌드 실패가 환경 문제(라이선스, SDK)라면 테스트 결과서에 "환경 차단"으로 기록하고, 검증 전에 사용자 조치를 요청한다.
- 실패한 TC는 원인을 기록하고 9단계(보완)로 보낸다.

## 7. 검증 단계(8단계) 이관 항목 요약

| 항목 | 필요 조건 |
|---|---|
| Windows 창에서 QR, 폴더 선택 창, 진행률, 끊김 배너(①③⑥) | Visual Studio C++ 워크로드 설치 → `flutter run -d windows`, agent-desktop으로 조작 |
| Android QR 스캔, SAF 선택, 실제 복사, 끊김, 다른 네트워크(②④⑤⑥⑦) | 사용자의 Android 폰을 USB(adb)로 연결 + PC와 같은 WiFi |

## 8. 1차 보강 테스트 (2026-11-18, 설계서 §0.1, §16)

①~⑦의 기존 TC는 모두 회귀로 다시 돌린다.

### ⑧⑨ 오류 보기와 보고서 가림

- **TC-80 (L1)** `buildErrorReport`: 머리(앱 버전·빌드 종류, OS, 기기 모델, 생성 시각), `[최근 오류]`, `[최근 로그 50줄]` 순서. 로그 80줄을 넣으면 마지막 50줄만 들어감. 오류 줄이 없으면 `[최근 오류]` 아래 "없음".
- **TC-81 (L1)** `[최근 오류]` 선별: ERROR 줄과 `crash`/`native_crash`/`connect_fail`/`auth_fail`/`conn_lost`/`error`/`file_fail` 이벤트만, 최근 10개, 오래된 것이 위. 스택은 두 칸 들여 최대 20줄.
- **TC-82 (L1)** `redactForReport` IPv4: `192.168.0.10` → `192.168.x.x`, `10.0.0.5` → `10.0.x.x`, `127.0.0.1`·`0.0.0.0` 유지. 버전 문자열 `0.1.0+1`은 바뀌지 않음.
- **TC-83 (L1)** 이름 가림: `pcNames: ['DESKTOP-EXAMPLE']`이면 모든 등장이 `PC-1`, 두 번째 PC 이름은 `PC-2`, 기기 이름은 `기기-1`. 로그 JSON의 `name`/`deviceName` 값도 가려짐.
- **TC-84 (L1)** 경로 가림: `C:\Users\me\Pictures\a.jpg`, JSON 이스케이프된 `C:\Users\me\b.png`, `/storage/emulated/0/Download/FD/c.txt`, `content://com.android.externalstorage.documents/tree/primary%3ADownload%2FFD` → 각각 `…/a.jpg`, `…/b.png`, `…/c.txt`, `…/FD`. 원문 경로 조각(`Users\me`, `emulated`, `content://`)이 결과에 없음.
- **TC-85 (L1)** 보고서 길이 상한 60,000자. 넘으면 로그 앞부분이 잘리고 머리와 `[최근 오류]`는 유지.
- **TC-86 (L3)** E1 위젯: 앱바 오른쪽 [복사] → 클립보드(모의) 내용이 화면 보고서와 같고 스낵바 "복사했습니다". 안내에 "이메일", "자동으로 전송되지 않습니다" 포함. 주입한 email이 빈 값이면 "받는 곳" 줄이 없고, 값이 있으면 그 주소가 보임. 어느 경우에도 [메일 보내기] 버튼이 없음(결정 H2). 테스트는 실제 `supportEmail` 값에 의존하지 않는다.
- **TC-87 (L3)** Android A1 메뉴에 "오류 보기"가 있고 "로그 공유"가 없음. A3 실패와 A6 일부 실패/중단에 [오류 보기]. Windows W1 상단에 [오류 보기].
- **TC-88 (L4)** 정적 검사: `app/lib`에서 E1·보고서 코드가 `HttpClient`, `http`, `WebSocket`, `Socket` 등 네트워크 API를 쓰지 않음. 의존성에 원격 오류 수집 패키지(sentry, firebase_crashlytics 등)가 없음.

### ⑩ 예상하지 못한 오류 기록

- **TC-90 (L1/L3)** `installCrashCapture` 후 `FlutterError.onError`와 `PlatformDispatcher.onError` 호출 → 로그에 `crash` ERROR(kind, type, msg, stack ≤ 4,000자), `last_crash.flag` 생성. 1초 안의 같은 오류 반복은 한 번만 기록.
- **TC-91 (L1)** `consumePrevious`: `native_crash.txt`가 있으면 `native_crash` 이벤트로 옮기고 파일 삭제, `hadCrashLastRun == true`. flag만 있어도 true, 아무것도 없으면 false. 두 번째 호출은 false.
- **TC-92 (L3)** `hadCrashLastRun`이면 A1/W1에 "지난번에 앱이 비정상 종료되었습니다" 배너와 [오류 보기]. [닫기] 후 사라짐.
- **TC-93 (L4)** 정적 검사: `CrashRecorder.kt`가 기본 예외 처리기를 감싸고 원래 처리기를 호출함. `fd/debug` 채널이 `BuildConfig.DEBUG` 조건 안에서만 등록됨. A7 개발자 섹션은 `kDebugMode` 조건 안.
- 검증 이관: 실제 네이티브 크래시 → 재실행 배너(⑩).

### ⑪⑫⑬ 후속 개선

- **TC-95 (L2)** 루프백 resume: 페어링 후 연결 끊기(`bye`) → resume 성공. 서버를 닫고 같은 신원으로 다시 연 뒤 resume 성공. 서버에 같은 deviceId의 옛 세션이 남아 있어도 resume 성공(옛 세션은 4005).
- **TC-96 (L1/L2)** resume 재시도: 첫 소켓 시도 실패(주입) → 1초 뒤 재시도 성공. `AUTH_UNKNOWN_DEVICE` 거부는 재시도하지 않고 그 코드로 실패. 전체 15초 상한.
- **TC-97 (L1)** 오류 코드 보존: 서버 `error SESSION_BUSY`/close 4003 → `SESSION_BUSY`(NET_UNREACHABLE 아님). 로그에 `connect_fail{mode,stage,code}`.
- **TC-98 (L2)** Windows 서버 로그에 `conn_open`, `hello`, 교체 시 `session_replace` 기록.
- **TC-99 (L3)** W1: 서버 컨트롤러가 `connected`(기기명)로 바뀐 뒤 `pump()` 한 번 안에 "연결됨: <기기명>", 끊김(`bye`) 뒤 한 번 안에 "대기 중".
- **TC-100 (L3)** A4: 기억된 저장 위치(권한 유효, freeBytes 주입)로 연결되면 여유 공간 숫자 표시. freeBytes가 실패하면 "알 수 없음"(`-` 아님).
- 검증 이관: 실기기 재연결 3회×2(⑪), W1 2초(⑫), SAF 실제 여유 공간(⑬).

### 보완 5차 (설계서 §16.6)

- **TC-101 (L4)** 정적 검사: `windows/runner/main.cpp`가 이름 있는 뮤텍스로 단일 실행을 보장하고, 이미 있으면 기존 창을 앞으로 가져온 뒤 종료함.
- **TC-102 (L3)** W1: 앱 수명 상태를 `hidden` → `resumed`로 바꾼 뒤 컨트롤러 변경(폴더, 상태, 진행률)과 카운트다운이 화면에 반영됨. `ui_lifecycle` 로그 기록.
- **TC-103 (L3/L1)** Android: 신뢰 호스트 파일이 있으면 시작 직후 A1에 그 PC가 보임(네트워크 정보 없음/WiFi 꺼짐 주입 상태 포함). 깨진 파일 → `trusted_load_failed` WARN, 빈 목록.
- **TC-104 (L2/L3)** SAF 선택 중 끊김 모의: 저장 위치 선택 진행 중 세션이 닫히면 A4 유지, 선택 완료(앱 복귀) 후 resume 재연결 → 연결됨. 재연결 실패면 A3 실패.
- **TC-105 (L3)** W1 전송 중 끊김: 상단 "대기 중", 전송 카드 "전송 실패" + `CONN_LOST` 문구.
- 검증 이관: 실제 HyperOS 소켓 종료와 복귀 재연결, 최소화/복원 후 W1 갱신, 두 번째 실행 시 창 앞으로.

## 9. 출시 전 확장 테스트 (2026-11-20, 설계서 §0.2, §17)

①~⑬의 기존 TC는 회귀 테스트로 계속 실행한다. 용어: 정방향 = PC → 휴대폰, 역방향 = 휴대폰 → PC(설계서 §17.1). 역방향 루프백은 서버 쪽에 `Receiver` + `LocalDirDestStore`(임시 폴더), 클라이언트 쪽에 `Sender`(`announceShareInfo:false`, `requireOffer:true`) + 가짜 `FileSource`를 둔다.

| 필수 통과 | 스크립트 TC | 검증 이관(사유) |
|---|---|---|
| ⑭ Windows 파일 여러 개 선택 | TC-110~TC-113 | Windows 파일 열기 창 조작 |
| ⑮ 선택 파일 가져오기 | TC-114~TC-117 | SAF 실제 쓰기 |
| ⑯ Windows 받는 위치 | TC-120~TC-122 | 폴더 선택 창, 탐색기 열기 |
| ⑰ 휴대폰 폴더 보내기 | TC-130~TC-136 | SAF 트리 선택 창과 실제 읽기 |
| ⑱ 휴대폰 파일 여러 개 보내기 | TC-137~TC-139 | SAF 파일 선택 창 |
| ⑲ 보내기 진행률과 끊김 | TC-140~TC-143 | 실제 네트워크 차단 |
| ⑳ 보내기 취소 | TC-144~TC-147 | 실기기 조작 |
| ㉑ PC 쪽 같은 이름 충돌 | TC-150, TC-151 | — |
| ㉒ 받기 거절 문구 | TC-152~TC-155 | 빼낸 USB 드라이브 |

### ⑭⑮ PC → 휴대폰 파일 선택

- **TC-110 (L1)** `LocalFilesSource.scan`: 파일 3개(0바이트, 한글 이름 포함) → `kind=files`, 엔트리 모두 `d:false`, `p`에 `/` 없음, 이름순, `i`는 1부터, `files=3`, `dirs=0`, `bytes` 합계 일치.
- **TC-111 (L1)** 제외: 없는 경로, 디렉터리, 링크는 `excluded`로 세고 엔트리에 없음. 직접 고른 `Thumbs.db`·`desktop.ini`는 **포함**(결정 I5). 유효 파일 0개 → `ShareState.error`(§17.11-8).
- **TC-112 (L1)** 이름 겹침(§17.11-5): `a.txt`, `A.txt`, `a (1).txt`(서로 다른 폴더) → `p`가 서로 다르고 `a (1).txt`라는 원래 이름과 겹치지 않음. `numberedName` 규칙(확장자 있음/없음/점으로 시작).
- **TC-113 (L2/L3)** `share_info`에 `kind:"files"`, `name:null`, `dirs:0`. `kind`가 없는 `share_info`는 `folder`로 읽힘. `manifest_page.kind`가 들어감. W1 보낼 항목 카드: "선택한 파일 n개", 이름 최대 3개 + "외 n개", [폴더 선택] [파일 선택]. `selectFiles` 후 `lastSharePath == null`.
- **TC-114 (L2) 핵심** 정방향 루프백 kind=files: 대상 `LocalDirDestStore` 기준 위치 **바로 아래**에 파일이 생기고 새 폴더 없음, 크기·SHA-256 일치, 결과 `completed`.
- **TC-115 (L2)** 같은 선택으로 다시 전송 → 모두 skipped.
- **TC-116 (L2)** 루트 처리 종류는 `manifest_page.kind`가 기준(§17.2-3): 생성자 `shareInfo.kind=folder`인데 매니페스트가 `files`면 `useBaseAsRoot` 동작.
- **TC-117 (L3)** A4 가져오기 탭 PC 항목 카드: kind=files → "선택한 파일 n개", 저장 경로 줄에 폴더명 없음. 카드 제목 "PC 항목".

### ⑯ Windows 받는 위치

- **TC-120 (L1/L3)** 설정 `receiveDir:null` → 기본값 `<USERPROFILE>\Downloads\FolderDownload`. 값이 있으면 그 값. 저장 후 다시 읽어도 유지.
- **TC-121 (L3)** W1 받는 위치 카드: 경로, 설명 문구, [열기] [변경]. 전송 중(방향 무관)에는 [변경]만 비활성, 정방향 스캔 중에는 활성.
- **TC-122 (L2)** 쓸 수 없는 폴더(읽기 전용 또는 없는 드라이브)를 받는 위치로 설정 시도 → 저장하지 않고 오류 표시(§17.4).

### ⑰⑱ 휴대폰 → PC

- **TC-130 (L2) 핵심** 역방향 루프백 kind=folder: 하위 폴더, 빈 폴더, 0바이트, 한글 이름, 20 MiB 파일 → 서버 받는 위치 `/<폴더명>/` 아래 상대경로 집합 일치, 크기·SHA-256 일치, `completed`. 흐름 `send_offer` → `manifest_req` → … → `transfer_end`(W→A).
- **TC-131 (L2)** 같은 폴더 다시 보내기 → 모두 skipped.
- **TC-132 (L1)** `validateWindowsRelPath`: `CON`, `nul.txt`, `COM1`, `LPT9.log`, 끝이 `.`/공백 → 거짓. `CONSOLE`, `com10` → 참. `windowsSafeName`: `CON`→`_CON`, `nul.txt`→`_nul.txt`, `a:b`→`a_b`, `abc. `→`abc`, null/빈 값→`Phone_Folder`.
- **TC-133 (L2)** 역방향에서 Windows 예약 이름 파일 → 그 파일만 `DEST_INVALID_PATH` 실패, 나머지 계속, 결과 `partial`. 예약 이름 디렉터리 → 자손까지 실패.
- **TC-134 (L1)** `SafTreeSource`(가짜 채널 주입): 순서(파일 먼저, 이름순), 금지 문자 이름·크기 -1·`virtual` 문서·`Thumbs.db` 제외 수, 같은 폴더 NFC 겹침 이름 번호 처리, `rootName`(label 마지막 부분, 빈 값 → `Phone_Folder`).
- **TC-135 (L1)** `SafTreeSource.openRead`: `read`를 빈 배열까지 반복, 끝나면 `closeRead`. `read`가 30초 넘게 멈추면 `FILE_READ_FAILED` + `closeRead`(§17.11-4).
- **TC-136 (L2)** `Sender(requireOffer:true)`: offer가 닫힌 상태의 `manifest_req` → `error OFFER_EXPIRED`, 세션 유지(§17.11-1). Windows 정방향 `Sender.blocked=true`이면 `manifest_req`/`transfer_begin` → `error RECV_BUSY`.
- **TC-137 (L2)** 역방향 루프백 kind=files: 받는 위치 바로 아래 생성, 크기·SHA-256 일치.
- **TC-138 (L1)** `SafFilesSource`: `queryDoc` null/크기 -1/`virtual` → 제외. 유효 0개 → `error`. 이름 겹침 번호 처리.
- **TC-139 (L3)** A4 보내기 탭: 선택 전 EmptyState와 두 버튼, 선택 후 이름·통계·"제외 n개", 스캔 중 `계산 중…`, [보내기] 활성 조건(§17.7 표), 수락 대기 중 버튼 안 스피너 "보내는 중…"과 탭 전환 비활성.

### ⑲ 진행률과 끊김

- **TC-140 (L2)** 역방향 중 Windows `Receiver`가 500 ms마다 `progress`를 Android로 보냄(간격 ≤ 1 s). Android 컨트롤러 `progress` 갱신.
- **TC-141 (L3)** W1 전송 카드 방향 배지 "휴대폰 → PC"/"PC → 휴대폰", 진행률 표시. 완료 후 [받는 위치 열기](역방향만).
- **TC-142 (L2)** 역방향 중 클라이언트 소켓을 끊음 → 서버 `Receiver`가 `CONN_LOST`(15초 이내), 받는 위치에 `.fdtmp-*` 없음. 서버 상태 `listening`, 전송 카드 "전송 실패" + `CONN_LOST` 문구.
- **TC-143 (L2)** 역방향 중 서버를 닫음 → Android 결과 `failed(CONN_LOST)`. 수락 대기 중(manifest_req 전) 끊김이면 A3 경로(§17.6 Android 7번).

### ⑳ 취소

- **TC-144 (L2) 핵심** 역방향 중 `cancel_req` → Windows `Receiver.cancel()` → `transfer_cancelled` → `transfer_end{cancelled}` → Android 결과 `cancelled`, 10초 이내. 받는 위치에 `.fdtmp-*` 없음, 이미 받은 파일 유지.
- **TC-145 (L2)** 해시 계산이 오래 걸리는 소스(가짜 `sha256`이 20초 지연)에서 취소 → 송신 측이 1초 안에 `transfer_cancelled`, 늦은 `file_hash`는 보내지 않음(§17.11-2).
- **TC-146 (L2)** `cancelGraceCloses:false` Receiver: `transfer_cancelled`가 오지 않아도 `bye`를 보내지 않고 5초 뒤 `transfer_end{cancelled}`. 매니페스트 단계 취소 → `transfer_end{cancelled}`(failed 아님).
- **TC-147 (L2)** `cancel_req` 뒤 Android가 `bye`로 닫음 → Windows 결과 `cancelled`, 문구 "휴대폰에서 전송을 취소했습니다". `cancel_req` 없이 역방향 중 `bye` → `CONN_LOST`. 취소 중 `transfer_end{completed}`가 먼저 오면 결과 `completed`.

### ㉑㉒ 충돌과 거절

- **TC-150 (L2)** 역방향, 받는 위치에 같은 이름·다른 내용 파일 → `이름 (1).ext`로 저장, 기존 파일 내용 불변(Windows는 항상 copy, 결정 I8).
- **TC-151 (L1)** 남은 임시 파일 정리: `.fdtmp-12-a1b2c3`는 삭제, `.fdtmp-note.txt`(사용자 파일)는 유지(§17.11-11). SAF와 Local 모두.
- **TC-152 (L2)** `send_offer` 거절: 서버가 전송 중 → `error RECV_BUSY`, 받는 위치 쓰기 불가 → `error RECV_DIR_UNAVAILABLE`, 둘 다 세션 유지, `send_reject` 로그. 알 수 없는 `kind` → `PROTO_BAD_FRAME` close 4002.
- **TC-153 (L2)** offer 무응답: 서버가 `send_offer`를 무시 → Android 10초 뒤 `RECV_NO_RESPONSE`, 세션 유지. 이후 늦은 `manifest_req` → `OFFER_EXPIRED`.
- **TC-154 (L1/L3)** 오류 문구: `RECV_BUSY`, `RECV_DIR_UNAVAILABLE`, `RECV_NO_RESPONSE`, `OFFER_EXPIRED`가 §8 문구. 역방향 `direction`이면 `SHARE_NONE`, `SHARE_CHANGED`, `DEST_NO_SPACE`, `DEST_INVALID_PATH`, `FILE_READ_FAILED`, `FILE_WRITE_FAILED`가 §17.11-3 문구. 화면에 코드 이름이 보이지 않음. 역방향 결과 코드에 `DEST_NO_PERMISSION`이 나오지 않고 `RECV_DIR_UNAVAILABLE`.
- **TC-155 (L3)** A4 거절 시 스낵바 문구가 보이고 A4·"연결됨" 유지.

### 공통

- **TC-160 (L1)** 메시지 직렬화: `send_offer`, `cancel_req` 왕복. `transfer_end.failures` 51개 실패 → 메시지에 50개, `failed=51`. `failures.p`는 매니페스트 원래 경로, 디렉터리 실패 시 자손 각각 포함. A6/W1 실패 목록 "외 n개".
- **TC-161 (L2)** 역방향으로 받은 파일에 `:Zone.Identifier`(ZoneId=3)가 있음(Windows에서만 실행, ADS 미지원이면 건너뜀)(§17.11-12).
- **TC-162 (L1)** 로그 이벤트 `share_selected`, `send_offer`, `send_reject`, `recv_begin`, `cancel_req`, `transfer_end.dir`. INFO 이상에 경로·URI가 없음.
- 검증 이관: Windows 파일 열기 창과 폴더 선택 창, SAF 트리·파일 선택 창, 실제 폰 파일 읽기, 실제 WiFi 끊김, PC 쪽 실제 파일 확인(⑭~㉒ 실기기 전체).

## 10. 2차 중계 테스트 (2026-11-24, 설계서 §18, 결정 J1~J23)

①~㉒의 기존 TC는 회귀 테스트로 계속 실행한다. 단, 설계서 §18.0이 의도적으로 바꾼 것은 **테스트 담당이 기대값을 고친다**(구현 담당은 테스트를 고치지 않는다, 결정 F1):
- 프로토콜 버전 1 → 2(`hello.v`, `hello_ack.v`, QR `v`). TC-01·TC-02의 `v` 기대값.
- 감시 15초 → 13초, 확인 간격 1초 → 500 ms(§18.8). ⑥·⑲ 관련 TC의 시간 기대값.
- `CONN_LOST`, `PROTO_VERSION` 문구(§18.9).
- ⑦ TC-60~TC-63: **중계 기능이 꺼진 빌드**(`kRelayBaseUrl == ''`)에서만 1차 판정이 나와야 한다. 켜진 경우는 TC-2xx로 대체.
- 기존 테스트 기대값을 고칠 때는 **검사 조건이 설계서보다 느슨해지지 않게** 한다(보완 재테스트 감사 규칙).

### 10.1 테스트 계층 추가

| 계층 | 도구 | 위치 | 대상 |
|---|---|---|---|
| L1 | `dart test` | `packages/fd_core/test/` | 방 ID, 확인 코드, `RelayTransport` 걸러내기, `connectRelay` 응답 → 오류 코드, 로그 방 ID 치환, v2 판정 |
| L2 | `dart test` | `packages/fd_core/test/` + 테스트 지원 **가짜 중계** | 같은 프로세스에서 host ↔ 가짜 중계 ↔ guest. 핸드셰이크·인증·정/역방향 전송·교체·전파 |
| L3 | `flutter test` | `app/test/` | `RelayHub` 상태·재시도·동시 접속 수, `ServerController` 방 종류별 인증·승인 절차, Android 연결 절차·시간 예산·오류 매핑, W1/W2/A3/A4 표시, 모바일 데이터 확인 |
| L5 Worker | `vitest` + `@cloudflare/vitest-pool-workers` | `relay/test/` | Worker·DO 규칙(§18.3), 금지 패턴, `wrangler.toml` |

- **가짜 중계**(`packages/fd_core/test/support/fake_relay.dart`, 테스트 담당 작성): `HttpServer` + `WebSocketTransformer`로 설계서 §18.3.2(400/404/426, `x-fd-error` 응답을 설정으로 강제 가능)와 §18.3.3(ready/peer_joined, role 교체 4101·4102, retired, 1009, 4103, close code 전파)을 그대로 구현한다. Worker 구현 코드를 보지 않고 설계서만으로 만든다.
- 전체 실행 스크립트 `tool/test_all.sh`에 `relay` 단계(`npm ci` → `tsc --noEmit` → `vitest run --max-workers=1 --no-isolate`)를 더한다.

### 10.2 필수 통과 ↔ TC 매핑

| 필수 통과 | 스크립트 TC | 검증 이관(사유) |
|---|---|---|
| ㉓ 다른 망에서 신뢰 기기로 연결 | TC-200~TC-207 | 실제 모바일 데이터 + 배포된 Worker |
| ㉔ 중계로 PC → 휴대폰 | TC-210, TC-211 | SAF 실제 쓰기, 확인 창 실기기 |
| ㉕ 중계로 휴대폰 → PC | TC-212 | SAF 실제 읽기 |
| ㉖ 다른 망에서 첫 페어링 | TC-220~TC-228 | 실제 카메라 스캔 + PC 창 |
| ㉗ 중계 전송 중 끊김 | TC-230~TC-233 | 실제 망 차단 |
| ㉘ 연결 불가 안내 | TC-240~TC-244 | 실제 인터넷 끊김·PC 앱 종료 |
| ㉙ 같은 망이면 직접 | TC-245, TC-246 | 실제 같은 WiFi |
| ㉚ 신뢰 해제 후 중계 차단 | TC-247, TC-248 | 실기기 |
| ㉛ 버전 불일치 안내 | TC-250~TC-253 | — (테스트 판정) |
| ㉜ 중계 한도 초과 안내 | TC-255~TC-257 | — (테스트 판정) |
| ㉝ 중계 서버 보안 규칙 | TC-260~TC-272 | — (테스트 판정) |
| ⑥⑲ 회귀(감시 13초) | TC-280~TC-282 | 실제 망 차단 |
| ⑪ 회귀(QR 없이 재연결) | 기존 ⑪ TC + TC-283 | 실기기 |
| 로그·보안 공통 | TC-290~TC-293 | — |

### 10.3 테스트 케이스

#### ㉓ 신뢰 기기 원격 연결

- **TC-200 (L1)** `trustedRoomId`: A(sA_priv, sW_pub)와 W(sW_priv, sA_pub)가 같은 값. 43자, 정규식 `^[A-Za-z0-9_-]{43}$`. 다른 키쌍이면 다른 값. 전부 0인 DH 결과(저차수 공개키) → `PROTO_BAD_FRAME`.
- **TC-201 (L1)** `pairRoomId(token)`: 같은 토큰은 같은 값, 다른 토큰은 다른 값, `trustedRoomId`와 salt·info가 달라 겹치지 않음(같은 32B 입력을 넣어도 다름).
- **TC-202 (L1)** `RelayTransport`: 텍스트 `{"relay":"peer_joined"}`는 `events`로만, `hello` JSON·바이너리는 `incoming`으로만. 모르는 `relay` 값은 버림. `connectRelay`는 `ready`를 받은 뒤 반환하고 `peerPresent`가 `ready.peer`와 같다.
- **TC-203 (L1)** `connectRelay` 업그레이드 요청: 헤더 `Sec-WebSocket-Version: 13`, 키 있음, `Sec-WebSocket-Extensions` 없음, URL `https://…/v1/room/<id>?role=guest`(ws면 http). `Sec-WebSocket-Accept` 불일치 → `RELAY_UNAVAILABLE`. 101 뒤 10초 안에 `ready` 없음 → `RELAY_UNAVAILABLE`.
- **TC-204 (L2)** 가짜 중계에서 host(Windows 측 `_acceptTransport` 경로 또는 `SecureSession.accept`)와 guest(`SecureSession.connect`) resume → `auth_ok`, `share_info` 수신. 세션 `route == relay`.
- **TC-205 (L3)** Android 연결 절차: LAN 후보 모두 소켓 실패(가짜) → 중계 접속 → 연결. A3 문구가 "PC에 연결하는 중…" → "중계 서버로 연결하는 중…" 순서. 결과 `route == relay`, A4에 `중계로 연결됨` 줄. `auth_ok.hosts`가 저장된 hosts가 됨(§18.6).
- **TC-206 (L3)** LAN 경로 실패 정의(§18.6): 업그레이드 실패, LAN 인증 5초 초과, `AUTH_KEY_MISMATCH` 각각 → 중계로 넘어감. 반면 `AUTH_UNKNOWN_DEVICE`/`SESSION_BUSY`(서버가 보낸 error) → 넘어가지 않고 그 코드.
- **TC-207 (L3)** `RelayHub`: 신뢰 기기 N개 → 링크 N개 + pair 1개. `connecting` 동시 최대 4개. `ready.peer=false` → `waiting`, `peer_joined` → 세션 시작 → `inSession`. 세션 종료 → 1초 뒤 재접속, 4102 종료 → 0초 뒤 재접속. 오류 → 2·4·8…60초 백오프(가짜 시계). 망 변경 신호 → `offline`/`connecting`/`waiting` 링크 즉시 재접속, `inSession`은 유지. 중계 기능 꺼짐 → `RelayHub` 없음.

#### ㉔㉕ 중계로 전송

- **TC-210 (L2)** 가짜 중계 위 정방향: 하위 폴더·빈 폴더·0B·한글 이름 → 상대경로 집합·크기·SHA-256 일치. 청크는 256 KiB 이하(§18.7), 메시지 1 MiB 이하.
- **TC-211 (L3)** 모바일 데이터 확인: `route == relay` && `isOnMobileData() == true` → [가져오기]/[보내기]에 확인 창(제목 "모바일 데이터 사용", 본문에 §5 형식 용량). [취소] → 전송 시작 안 함. [계속] → 시작. WiFi이거나 `route == lan`이면 창 없음. A6 [다시 시도]도 같은 규칙.
- **TC-212 (L2)** 가짜 중계 위 역방향: 폴더 1개, 파일 3개 각각 → PC 받는 위치(`LocalDirDestStore`)에 같은 구조, 해시 일치.

#### ㉖ 원격 첫 페어링

- **TC-220 (L2)** pair 방 세션: `auth{pair, token}` → `pair_pending{timeoutSec:30}` → 승인 콜백 allow → `auth_ok`, 신뢰 목록 추가, 토큰 교체, 그 기기 trusted 링크 생성.
- **TC-221 (L2)** reject → `error PAIR_REJECTED` + close 4001, 신뢰 목록 불변, 토큰 교체. Android 결과 `PAIR_REJECTED`.
- **TC-222 (L2)** 무응답 30초(주입한 짧은 시간) → `error PAIR_TIMEOUT` + 4001, 토큰 교체. Android는 `pair_pending` 뒤 인증 대기를 35초(주입값)로 늘리고, 그 시간이 지나면 `PAIR_TIMEOUT`.
- **TC-223 (L2)** 승인 대기 중 guest 끊김 → 승인 요청 취소(창 닫힘), 토큰 교체, W1 배너 없음.
- **TC-224 (L2)** (a) 승인 대기 중 같은 토큰의 두 번째 pair가 **LAN**으로 오면 → `AUTH_TOKEN_INVALID`, 첫 요청의 승인 창은 유지. (b) 두 번째 guest가 **같은 pair 방(중계)**으로 오면 중계가 첫 guest를 4101, host를 4102로 닫으므로 → 첫 요청의 승인은 취소되고 토큰이 교체되며, 두 번째 guest는 페어링되지 않는다(설계서 §18.16-12). (c) 대기 중에도 Windows 인증 10초 타이머로 닫히지 않음.
- **TC-225 (L2)** 다른 기기와 세션 중에 원격 pair → 창 없이 `SESSION_BUSY` + 4003, 토큰 유지. 승인 대기 중 다른 기기가 활성화된 뒤 allow → 등록 없이 `SESSION_BUSY`, 토큰 교체.
- **TC-226 (L1)** 확인 코드: 양쪽 `SecureSession.transcriptHash`가 같고 `confirmCode`(4자리 0 채움)가 같다. 계산식이 §18.5.4-2와 같다(알려진 벡터 1개 이상).
- **TC-227 (L3)** W2 창: 기기 이름, 확인 코드 4자리, 남은 초가 1초마다 줄어듦, 0이면 거부. 첫 포커스 [거부]. 바깥 클릭·Esc로 닫히지 않음. 대기 중 W1 QR 불투명도 0.3 + "연결 요청을 확인하는 중입니다". A3에 "PC 화면에서 [허용]을 눌러 주세요"와 같은 확인 코드.
- **TC-228 (L3)** pair 링크 수명: 토큰 교체 때 `inSession` 링크는 유지되고 세션이 끝나면 재접속하지 않음. 새 토큰 링크는 즉시 생성. LAN 페어링으로 토큰이 바뀔 때도 같음. trusted 방에 `auth{pair}` → `AUTH_UNKNOWN_DEVICE`(설계서 §18.5.2, 2026-11-24 정정), pair 방에 `auth{resume}` → `AUTH_TOKEN_INVALID`, trusted 방에 다른 기기의 resume → `AUTH_UNKNOWN_DEVICE`.

#### ㉗ 중계 끊김

- **TC-230 (L2)** 중계 전송 중 guest 소켓을 응답 없이 멈춤(가짜 중계가 guest 쪽 전달을 중단) → host 감시 13초(주입 시 비율 유지) 안에 `CONN_LOST`, 수신 측 `.fdtmp-*` 없음.
- **TC-231 (L2)** guest가 1006으로 끊김 → 가짜 중계가 host를 4104로 닫음 → host `CONN_LOST` 즉시(감시 대기 없음).
- **TC-232 (L2)** 같은 guest가 다시 접속(role 교체) → 옛 guest 4101, host 4102 → host 즉시 재접속 → 새 guest의 3초 대기 안에 세션 성립(§16.3-6, §18.3.3). 다시 같은 폴더를 가져오면 받은 파일은 건너뜀.
- **TC-233 (L3)** 인증 뒤 close code 해석(§18.4.3): 1000 → 정상 종료(전송 중이면 `CONN_LOST`), 4000~4005 → §5.2 표, 4101/4102/4103/4104/1009 → `CONN_LOST`. 화면 문구는 새 `CONN_LOST` 문구.

#### ㉘ 연결 불가 안내

- **TC-240 (L1)** `connectRelay` 실패 매핑(§18.4.4, `httpClientFactory` 주입): DNS 실패·소켓 실패·`HandshakeException` → `NET_NO_INTERNET`. 503+`quota`, 429/503 헤더 없음 → `RELAY_QUOTA`. 429+`rate_limited`, 503+`unavailable`, 500, 업그레이드 검증 실패, 시간 초과 → `RELAY_UNAVAILABLE`. 로그 `relay_fail{stage}`가 `dns|socket|tls|http|upgrade|timeout` 중 맞는 값.
- **TC-241 (L3)** 방에 host 없음: `peerPresent=false`, 3초 안에 `peer_joined` 없음 → `NET_PC_OFFLINE`, guest 소켓 close 1000.
- **TC-242 (L3)** 인증 전 close 해석(§18.4.3 둘째 표): 4102·4104·1000·1001·핸드셰이크 시간 초과 → `NET_PC_OFFLINE`, 4101 → `CONN_LOST`, 4103·1009 → `PROTO_BAD_FRAME`, 4001~4005 → §5.2.
- **TC-243 (L3)** 전체 30초 타이머(주입): 단계가 계속 늦으면 `NET_PC_OFFLINE`으로 끝나고 열린 소켓을 모두 닫음. 승인 대기 동안은 타이머가 멈춤. 중계 기능이 켜져 있으면 §16.3-4 자동 재시도를 하지 않음.
- **TC-244 (L3)** A3 문구: `NET_NO_INTERNET`, `NET_PC_OFFLINE`, `RELAY_UNAVAILABLE`, `RELAY_QUOTA`, `PAIR_REJECTED`, `PAIR_TIMEOUT`이 디자인 §8.4 문구 그대로. 화면에 코드 이름 없음. 중계 기능이 켜진 빌드에서는 `NET_DIFFERENT_NETWORK`/`NET_NO_WIFI`가 나오지 않음.

#### ㉙ 같은 망 직접, ㉚ 신뢰 해제

- **TC-245 (L2/L3)** LAN 성공 시 중계 접속을 시도하지 않음(`connectRelayFn` 호출 0회), `route == lan`, A4에 `중계로 연결됨` 없음, W1 `직접` 배지.
- **TC-246 (L3)** W1 상단 배지: 연결 시에만 `직접`/`중계`, 대기·끊김에는 없음.
- **TC-247 (L3)** W1 신뢰 해제 → 그 기기 링크 close 1000, 재접속 안 함, 카드에서 즉시 사라짐. 연결 중이었으면 `error AUTH_REVOKED` + 4004가 guest에 그대로 전달(가짜 중계).
- **TC-248 (L2)** 해제 뒤 guest가 trusted 방에 접속 → host 없음 → `NET_PC_OFFLINE`. 같은 망 resume → `AUTH_UNKNOWN_DEVICE`.

#### ㉛ 버전 불일치

- **TC-250 (L2)** Windows가 `hello.v=1` 수신 → `hello_err PROTO_VERSION` + 4002, W1 InfoBanner(warning) §18.16-3 문구 10초(같은 배너 재발생 시 시간만 다시 셈). LAN·중계 모두.
- **TC-251 (L2)** Android가 `hello_ack.v=1` 또는 `hello_err PROTO_VERSION` 수신 → `PROTO_VERSION`, A3 문구 "앱 버전이 맞지 않습니다. 상대 기기의 앱을 최신 버전으로 업데이트하세요."
- **TC-252 (L1/L3)** QR `v=1` → A3 `PROTO_VERSION` 문구(`QR_INVALID` 아님). `v=3` 또는 없음 → `QR_INVALID`. 생성 QR은 `fd1://pair?v=2&…`.
- **TC-253 (L2)** v2 ↔ v2는 정상(회귀).

#### ㉜ 한도 초과

- **TC-255 (L1/L3)** 중계 접속 응답 503+`quota` → Android A3 `RELAY_QUOTA` 문구. Windows 링크 상태 `quota`, 카드 `원격 대기 안 됨 · 오늘 중계 사용량을 모두 썼습니다`.
- **TC-256 (L3)** `quota` 재시도 시각 = min(다음 00:00 UTC + 1분, 지금 + 1시간)(가짜 시계).
- **TC-257 (L5)** `relayErrorResponse(e)`: 메시지에 `exceeded`가 있으면 503 `x-fd-error: quota`, 아니면 503 `unavailable`. 본문 빈 문자열.

#### ㉝ 중계 서버 규칙 (L5, Worker 구현 본문을 보지 않고 설계서 기준)

- **TC-260** `GET /v1/health` → 200 `ok`. 그 밖 경로·메서드 → 404.
- **TC-261** `/v1/room/<42자>`, 43자에 금지 문자, `role` 없음·`role=admin` → 400. 업그레이드 헤더 없음 → 426.
- **TC-262** host·guest 접속 → 각자 `{"relay":"ready","peer":…}`(먼저 온 쪽 false, 나중 쪽 true), 먼저 온 쪽에 `{"relay":"peer_joined"}`.
- **TC-263** 텍스트·바이너리 메시지를 종류와 바이트 그대로 상대에 전달(양방향).
- **TC-264** 1,048,576 B 메시지는 전달, 1,048,577 B → 보낸 소켓 close 1009.
- **TC-265** 상대 없는 방에서 메시지 → close 4103.
- **TC-266** 같은 role 재접속 → 옛 소켓 4101, 반대 role 4102. 이후 새 소켓 ↔ 새로 들어온 상대 정상 전달. 옛 소켓의 close 처리 때문에 새 소켓이 끊기지 않음(retired).
- **TC-267** close code 전파: 한쪽이 1000·4000·4001·4002·4003·4004·4005로 닫으면 상대가 같은 code로 닫힘. 1001·코드 없음 → 상대 4104.
- **TC-268** 속도 제한: 바인딩 가짜로 `success:false` → 429 `x-fd-error: rate_limited`. 바인딩이 없으면 통과.
- **TC-269** hibernation 뒤에도 규칙 유지: `evictDurableObject`(또는 동등 기능) 후 메시지 전달·4101/4102·전파가 그대로 동작(태그·attachment로 복원).
- **TC-270** 소스 금지 패턴(설계서 §18.16-9 목록)이 `relay/src/**/*.ts`에 없음.
- **TC-271** `wrangler.toml`: 관측성 3개 값이 꺼짐, DO 바인딩 `ROOM`/`Room`, `new_sqlite_classes = ["Room"]`, `[[ratelimits]] CONNECT_LIMIT` limit 30 period 60.
- **TC-272** `npx tsc --noEmit` 통과.

#### 회귀

- **TC-280 (L1)** `SecureSession` 감시: 마지막 프레임 후 13초(주입 시 같은 비율) 지나면 `CONN_LOST`, 확인 간격 500 ms라 감지 지연이 0.5초 이내. 12.5초에는 아직 살아 있음.
- **TC-281 (L3)** W1: 감시 만료 → 같은 `pump()` 안에 전송 카드 "전송 실패" + 새 `CONN_LOST` 문구(§16.4, §18.8). 상단은 "대기 중".
- **TC-282 (L2)** LAN 전송 중 끊김(⑥⑲) 기존 TC들이 새 시간·문구로 통과.
- **TC-283 (L3)** 중계 기능 켜진 빌드에서 신뢰 PC 재연결(⑪): LAN이 되면 10초 안에 연결되고 중계를 시도하지 않음. LAN이 안 되면 중계로 넘어감.

#### 로그·보안 공통

- **TC-290 (L1)** 로그 방 ID 치환: `/v1/room/<43자>`가 든 메시지·예외·스택 → `/v1/room/***`. `data`의 `room` 키 → `"***"`. E1 보고서에도 43자 방 ID가 없음.
- **TC-291 (L1)** 로그 이벤트 `relay_connect`, `relay_ready`, `relay_peer_joined`, `relay_fail`, `relay_link`, `route`, `pair_pending`, `pair_approval`, `mobile_data_confirm`이 정해진 필드로 기록. 토큰·방 ID 없음.
- **TC-292 (L3)** 중계 기능 꺼짐(`kRelayBaseUrl == ''`): 원격 대기 문구·"다른 네트워크에서도…" 줄 없음, 연결 절차는 1차 §7.6 그대로(TC-60~TC-63 통과), 중계 접속 시도 0회.
- **TC-293 (L1)** `trusted_devices.json`, `trusted_hosts.json`, secure storage 형식이 1차와 같음(J1: 키 형식 불변). 1차 형식 파일을 그대로 읽어 방 ID를 계산할 수 있음.

### 10.4 검증 단계(8단계) 이관

- 실제 Cloudflare 배포본(사용자 `wrangler deploy` 후 `kDefaultRelayUrl` 채운 빌드)으로 ㉓~㉚ 전부. 폰 모바일 데이터(adb `svc wifi disable`), 비행기 모드, QR 촬영(사람 도움), PC 창 조작(agent-desktop).
- ⑥·⑪·⑲ 회귀(같은 망), ①~⑤ 간단 회귀.
- 결과서 기록: ㉔ 전송 1회의 DO 요청 소비량(대시보드), 중계 전송 속도(참고 2 MB/s), 설계서 §18.16-6 미확인 사항.
