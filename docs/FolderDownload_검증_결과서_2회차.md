> 검증 2회차 (2026-11-18, 보완 2차 빌드). 블라인드 검증 에이전트(pi 새 세션) 원문. 접근 점검: 허용 폴더 밖 파일 열람 기록 없음.

# FolderDownload 블라인드 검증 결과서

- 검증 일시: 2026-11-18 12:16–12:41 (PC 로컬 시각)
- PC: DESKTOP-EXAMPLE, Windows 10 Pro (버전 2009), 이더넷 192.168.0.10/24
- 폰: POCO X7 Pro (모델 2412DPC0AG), Android 16, adb 시리얼 DEVICE_SERIAL, WiFi 192.168.1.100/24
- 대상: `bin\windows\folder_download.exe`, `bin\app-debug.apk` (패키지 `com.folderdownload.app`, versionName 0.1.0)
- 프로젝트 소스와 구현 보고서는 열지 않았다. 아래 판정은 화면과 폰에 실제로 생긴 파일만 근거로 한다.

## 항목별 판정

| 번호 | 항목 | 판정 | 근거 |
|---|---|---|---|
| ① | Windows 실행 시 QR 표시 | 통과 | `evidence\w1_launch_timing.txt`, `evidence\w1_t_under_3s.png`, `evidence\qr_decoded_restart.txt` |
| ② | QR 스캔 → 페어링, 양쪽 연결 상태 | 통과 | `evidence\a2_timed.png`, `evidence\pair_watch_log.txt`, `evidence\a4_timed.png`, `evidence\w1_timed_pair.png` |
| ③ | Windows 폴더 선택 | 통과 | `evidence\folder_dialog.png`, `evidence\w1_folder_stats_after_select.png`, `evidence\a4_after_folder_select.xml` |
| ④ | Android 저장 폴더 선택 | 통과 | `evidence\a_saf_created.png`, `evidence\a4_save_selected.png`, `evidence\a4_save_selected.xml` |
| ⑤ | 전체 구조 복사 | 실패 | `evidence\source_manifest.txt`, `evidence\phone_ls_R.txt`, `evidence\phone_hashes.txt` |
| ⑥ | 진행률과 끊김 오류 | 실패 | `evidence\xfer\`, `evidence\drop2\`, `evidence\drop2_log.txt`, `evidence\fdtmp_search.txt`, `evidence\wifidrop\` |
| ⑦ | 다른 네트워크 실패 메시지 | 실패 | `evidence\a7_t5.png`, `evidence\a7_texts.txt` |

통과 4 / 실패 3 / 미확인 0

## 항목별 상세

### ① Windows 실행 시 QR 표시 — 통과

앱을 종료한 뒤 다시 실행했다. 프로세스 시작 후 2.446초에 창이 잡혔고, 그 창의 스크린샷 명령은 3.162초에 끝났다 (`w1_launch_timing.txt`). 그 화면(`w1_t_under_3s.png`)에 QR, `4:57 후 새로고침`, `192.168.0.10:47823`, 상단 `대기 중`이 있었다. 카운트다운이 5:00에서 약 3초 줄어 있어, 창이 뜬 시점부터 QR과 카운트다운이 그려져 있었다고 본다.

QR을 디코딩한 문자열 (`qr_decoded_restart.txt`):

`fd1://pair?v=1&id=bb783e794c89e8b5f832af91f287f162&n=DESKTOP-EXAMPLE&k=B2KZ6Lo8HSYrfznKXm_5b6fKp__GgEqoTrQ0NuQMbm8&t=TuOnp8Wfzwem2z6IbX_9SA&p=47823&h=192.168.0.10,192.168.254.1,192.168.142.1,172.19.0.1`

형식 확인: `v=1`, `id` 32자 hex, `n`은 PC 이름, `k`는 base64url 32바이트, `t`는 base64url 16바이트, `p=47823`, `h`에 이더넷 IP가 포함된다.

### ② QR 스캔 → 페어링 — 통과

처음에는 스캔을 보기 전에 폰이 이미 연결 화면으로 넘어가 있어, 그 연결은 ②의 근거로 쓰지 않았다. Windows에서 신뢰 기기를 해제한 뒤(대화상자 `Xiaomi 2412DPC0AG의 연결을 해제할까요?`) 폰에 `PC에서 이 기기의 연결을 해제했습니다.`가 나왔다. 그다음 A2 카메라(`QR 스캔`, `PC 화면의 QR을 맞춰주세요`, `a2_timed.png`)를 연 상태에서 폴링했다.

`pair_watch_log.txt`: 카메라 문구가 12:27:58에 보였고, 다음 UI 변화(12:28:24)는 이미 A4였다. 그 사이 폴링 간격은 약 5초라, QR 인식 후 A4 도달은 한 주기(약 5초) 안이다. 10초 조건은 만족한다. 연결 중 화면(A3)은 그 주기에 잡히지 않았다.

A4 (`a4_timed.png`): 상단 `DESKTOP-EXAMPLE`, `연결됨`. PC 폴더 `검증용폴더`, `파일 6개 · 21.4 MB`.
W1 (`w1_timed_pair.png`): 상단 `연결됨: Xiaomi 2412DPC0AG`. 신뢰 기기 카드에 `Xiaomi 2412DPC0AG 연결됨`과 `해제`. QR은 연결 후에도 남아 있었다.

### ③ Windows 폴더 선택 — 통과

앱을 처음 열었을 때 보낼 폴더는 이미 `REPO_ROOT_verify\source_sample\검증용폴더`로 저장돼 있어, 빈 상태의 `폴더 선택` 버튼은 보지 못했다. 대신 `변경`을 눌렀다.

`보낼 폴더 선택` 창이 열렸고, 주소가 `…\source_sample\검증용폴더`였다 (`folder_dialog.png`). `폴더 선택`을 눌렀다.

이후 W1 (`w1_folder_stats_after_select.png`): 경로와 `파일 6개 · 21.4 MB · 폴더 9개`. 샘플 폴더를 직접 세면 파일 6개, 폴더 9개, 22,468,268바이트(21.4 MB)라 통계와 같다.
A4 (`a4_after_folder_select.xml`): `PC 폴더 / 검증용폴더 / 파일 6개 · 21.4 MB`. 이름과 파일 수·용량은 Windows와 같다. A4에는 폴더 개수가 없다.

### ④ Android 저장 폴더 선택 — 통과

`저장 위치 선택`을 눌렀다. 시스템 폴더 선택 창이 열렸고, 저장소 루트는 `이 폴더를 사용할 수 없음`이었다. `Download`로 들어간 뒤 `새 폴더 만들기`로 `FD_verify`를 만들고 `이 폴더 사용` → `허용`을 눌렀다 (`a_saf_created.png`).

A4 (`a4_save_selected.png`, `a4_save_selected.xml`):

- 라벨: `내장 저장공간/Download/FD_verify`
- 저장 경로: `내장 저장공간/Download/FD_verify/검증용폴더`
- 여유 공간: `327.6 GB`
- `가져오기`가 활성(파란 버튼)이 되었다. 선택 전에는 비활성이었다.

### ⑤ 전체 구조 복사 — 실패

`가져오기`를 눌렀다. Windows는 `전송 완료 / 성공 6 · 건너뜀 0 · 실패 0`, 폰 결과 화면(`evidence\xfer\a_06_6.8s.png`)은 `가져오기 완료`, 성공 6, 건너뜀 0, 실패 0, 총 용량 21.4 MB, 소요 시간 5초였다.

기대 위치는 `/sdcard/Download/FD_verify/검증용폴더/` 아래의 소스와 같은 상대경로다. 실제 `ls -R` (`phone_ls_R.txt`)은 파일과 경로 조각이 `FD_verify` 바로 아래에 펼쳐져 있었다.

- 파일은 `FD_verify/deep.txt`, `FD_verify/빈파일.txt`, `FD_verify/random.jpg`, `FD_verify/한글 이름 파일.txt`, `FD_verify/큰파일_20MB.bin`, `FD_verify/정확히_256KB.bin`처럼 파일명만 남았다.
- `검증용폴더`, `깊은`, `a`, `b`, `c`, `문서`, `사진`, `2026`, `여름`, `빈폴더`는 같은 레벨의 빈 폴더였다. `검증용폴더` 안은 비어 있었다.

파일 6개의 SHA-256은 소스와 같다 (`source_manifest.txt`, `phone_hashes.txt`). 크기(0바이트, 6바이트, 31바이트, 1,234,567, 262,144, 20,971,520)도 같다. 상대경로 집합은 같지 않다. 빈 폴더도 올바른 상대경로에 있지 않다.

### ⑥ 진행률과 끊김 오류 — 실패

진행률 표시 자체는 봤다. 첫 전송에서 약 1초 간격 캡처가 양쪽 모두 바뀌었다.

| 시각(탭 이후) | A5 | W1 |
|---|---|---|
| 약 2.0초 | `2/6 파일 · 37 B/21.4 MB`, `0%`, `37 B/s` (`xfer\a_01_1.0s.png`) | `3/6 파일 · 256.0 KB/21.4 MB`, `1%` (`xfer\w_01_1.0s.png`) |
| 약 3.4초 | `4/6`, `1.4 MB/21.4 MB`, `7%`, `730.5 KB/s` (`a_02_2.0s.png`) | `4/6`, `2.4 MB/21.4 MB`, `11%`, `876.8 KB/s` (`w_02_2.0s.png`) |
| 약 4.9초 | `4/6`, `4.2 MB`, `19%`, `1.5 MB/s` (`a_03_3.4s.png`) | `4/6`, `6.7 MB`, `31%`, `2.3 MB/s` (`w_03_3.4s.png`) |
| 약 5.8초 | `4/6`, `15.9 MB`, `74%`, `5.3 MB/s` (`a_04_4.9s.png`) | `5/6`, `21.4 MB`, `100%` (`w_04_4.9s.png`) |

파일 수, 바이트, %, 속도가 1초 안팎으로 갱신됐다.

끊김은 조건을 충족하지 못했다.

- 전송 중(A5 `10%`, `4/6`, `2.2 MB`, `987.0 KB/s`, `drop2\during.png` / W1 `17%`, `drop2\during_win.png`) Windows 앱을 강제 종료했다. 2.62초 뒤 A6에 `전송이 중단되었습니다`와 `연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요.`가 나왔다 (`drop2\after_00.png`, `drop2_log.txt`). 화면과 UI 덤프 어디에도 `CONN_LOST` 문자열은 없었다.
- `/sdcard/Download`에서 `*fdtmp*` 검색 결과는 없었다 (`fdtmp_search.txt`). `.fdtmp-` 임시 파일은 남지 않았다.
- 다시 연결한 뒤 전송 중(A5 11%, W1 29%)에 폰 WiFi를 껐다. W1은 끄고 15.47초, 17.34초, 19.19초까지 `전송 중` 58%로 멈춰 있었다 (`wifidrop\win_08.png`~`win_10.png`). 배너는 20.99초 샷에서야 보였다 (`win_11.png`): `연결이 끊어졌습니다. …`, 전송 카드 `연결 끊김`. `CONN_LOST`는 없었다. 15초 안이 아니다.

검증이 끝난 뒤 WiFi는 다시 켰고, `wlan0`이 `192.168.1.100/24`로 올라온 것을 확인했다.

### ⑦ 다른 네트워크 실패 메시지 — 실패

폰 모바일 데이터는 등록되지 않은 상태(OUT_OF_SERVICE, 비상 전용)였다. WiFi만 끄고(wlan0에 IPv4 없음) 결과 화면의 `다시 시도`를 눌렀다. 5초 샷(`a7_t5.png`)과 8초 샷, UI 덤프(`a7_texts.txt`) 모두 다음 문장만 있었다.

`휴대폰이 WiFi에 연결되어 있지 않습니다. PC와 같은 WiFi에 연결한 뒤 다시 시도하세요.`

`NET_DIFFERENT_NETWORK`와 `NET_NO_WIFI` 문자열은 없었다. 약 5초 안에 실패 문구가 나온 것은 맞지만, 통과 조건이 적은 코드 문구는 보이지 않았다.

끝난 뒤 WiFi를 다시 켰고 `192.168.1.100/24`를 확인했다.

## 실패 항목에서 기대한 것과 보인 것

- ⑤: `<저장 위치>/검증용폴더/` 아래 상대경로(하위 폴더, 빈 폴더, 0바이트, 한글 이름)가 소스와 같기를 기대했다. 파일 내용 해시는 맞았지만, 경로가 풀리고 `검증용폴더`는 빈 폴더로 남았다.
- ⑥: 진행률은 기대대로 갱신됐다. 끊김 때는 15초 안에 `CONN_LOST`를 기대했다. Windows를 끊으면 2.6초 안에 중단 화면은 나왔으나 코드는 없었다. 폰 WiFi를 끄면 배너가 약 21초에 나왔고 코드는 없었다.
- ⑦: `NET_DIFFERENT_NETWORK` 또는 `NET_NO_WIFI`를 기대했다. WiFi 없음 안내 문장은 5초 안에 나왔지만 그 코드는 없었다. 모바일 데이터는 꺼져 있어 “모바일 데이터만” 상태는 아니었다.

## 관찰 사항 (필수 통과 외)

- 첫 실행 화면에 방화벽 안내 배너(`Windows 방화벽 창이 뜨면…`)는 없었다. Windows 방화벽 창도 뜨지 않았다.
- 창 기본 크기는 1000×680이었다. Windows는 밝은 테마, 폰은 어두운 테마였다.
- 연결 뒤에도 QR은 남아 있고 카운트다운이 이어졌다.
- 기기명은 `Xiaomi 2412DPC0AG`로 표시됐다. SAF 창 제목은 `POCO X7 Pro`였다.
- 속도 단위가 `B/s`, `KB/s`, `MB/s`로 섞였다. 전송 초반 남은 시간이 `10120분`, `12336분`처럼 나왔다.
- 성공 결과 화면 앱바는 `결과`, 제목은 `가져오기 완료`였다. 그 화면은 잠시 보이다가 A4로 돌아갔다.
- 끊김·QR 만료·신뢰 해제 문구는 코드 없이 문장만 있었다. 예: `QR 코드가 만료되었습니다. PC 화면의 새 QR을 다시 스캔하세요.`
- A4의 PC 폴더 카드는 폴더 개수를 보여 주지 않는다. Windows는 `폴더 9개`까지 보여 준다.
- 저장 위치를 고르기 전에는 `가져오기`가 비활성이었다.

통과 4 / 실패 3 / 미확인 0
