# FolderDownload 블라인드 검증 결과서

- 검증 일시: 2026-11-19 12:10~12:54 (KST)
- PC: DESKTOP-EXAMPLE, 유선 192.168.0.10. Windows 앱 `bin\windows\folder_download.exe`
- 폰: Xiaomi 2412DPC0AG, Android 16, adb `DEVICE_SERIAL`, WiFi 192.168.1.100 (SSID HOME_WIFI_5G)
- 모바일 데이터: 검증 중 `mDataRegState=OUT_OF_SERVICE` / `POWER_OFF`. WiFi를 끄면 다른 망이 아니라 망이 없는 상태였다
- 앱 데이터는 지우지 않았다 (`pm clear` 없음). 폰에 신뢰 PC `DESKTOP-EXAMPLE`(마지막 연결 11시간 전)이 이미 있었다
- 판정은 화면·UI 덤프·해시·클립보드에서 직접 본 것만 통과로 적었다

## 항목별 판정

| 번호 | 항목 | 판정 | 근거 |
|---|---|---|---|
| ① | Windows 실행 시 QR | 통과 | `evidence/w1_t3.png`, `evidence/w1_t3_timing.txt`, `evidence/qr_decoded_t3.txt` |
| ② | QR 스캔 → 페어링 | 미확인 | `evidence/a2_scan2.png`, `evidence/a4_connected.png`, `evidence/w1_connected.png`, `evidence/qr_wait_log.txt` |
| ③ | Windows 폴더 선택 | 통과 | `evidence/w1_folder_dialog.png`, `evidence/w1_after_folder.png`, `evidence/a4_after_folder.png` |
| ④ | Android 저장 폴더 선택 | 통과 | `evidence/a4_saf_picker.png`, `evidence/a4_after_allow2.png` |
| ⑤ | 전체 구조 복사 | 통과 | `evidence/source_manifest.txt`, `evidence/phone_find.txt`, `evidence/phone_hashes.txt`, `evidence/a6_result.png` |
| ⑥ | 진행률과 끊김 오류 | 실패 | `evidence/prog6_a_0.png`~`prog6_a_4.png`, `evidence/prog6_w1.png`, `evidence/prog6_w1b.png`, `evidence/disc6_a6.png`, `evidence/wifi6b_w1_28.png`, `evidence/wifi6b_w1_29.png` |
| ⑦ | 다른 네트워크 실패 메시지 | 통과 | `evidence/net7_labs_0.txt`, `evidence/net7_now.png`, `evidence/net7_wifi_status.txt` |
| ⑧ | 오류 보기와 복사 | 미확인 | `evidence/e1_windows_copied.png` 없음(스낵바는 `e1_wider_copied.png`), `evidence/clip_windows.txt`, `evidence/e1_android_snack3.png`, `evidence/a1_overflow.png` |
| ⑨ | 보고서 가림 | 미확인 | `evidence/clip_windows.txt`, `evidence/e1_android_open.png` |
| ⑩ | 예상하지 못한 오류 기록 | 미확인 | `evidence/w1_menu_try.png`, `evidence/e1_after_dart.png`, `evidence/e1_android_dart_result.png`, `evidence/a1_native_banner.png`, `evidence/e1_native_crash.png` |
| ⑪ | 신뢰 기기 재연결 | 통과 | `evidence/re_ok_time.txt`, `evidence/re_a23_log.txt`, `evidence/re_b_log.txt`, `evidence/w1_re_ok.png`, `evidence/w1_a2.png`, `evidence/w1_a3.png`, `evidence/w1_b1.png`~`w1_b3.png` |
| ⑫ | W1 상태 갱신 | 통과 | 위 ⑪ 스크린샷과 `evidence/w1_disc_1.png`, `evidence/w1_a2_disc.png`, `evidence/w1_a3_disc.png` |
| ⑬ | 기억된 저장 위치 여유 공간 | 통과 | `evidence/a4_before_clear.txt`, `evidence/a13_connected.txt`, `evidence/a13_space.png` |

## 항목별 상세

### ① 통과

`folder_download.exe`를 종료한 뒤 다시 띄우고, 창이 생긴 시점부터 스크린샷이 성공할 때까지 재었다. `evidence/w1_t3_timing.txt`의 `success_ms 2259`. 그 화면(`w1_t3.png`)에 QR, `4:58 후 새로고침`, `192.168.0.10:47823`, 상단 `대기 중`이 있었다.

QR 디코드 결과(`qr_decoded_t3.txt`):

`fd1://pair?v=1&id=bb783e794c89e8b5f832af91f287f162&n=DESKTOP-EXAMPLE&k=...&t=...&p=47823&h=192.168.0.10,192.168.254.1,192.168.142.1,172.23.160.1`

`id` 32자 hex, `k` 32바이트, `t` 16바이트, 포트와 IP 목록이 지정 형식과 맞았다. NordVPN 주소 `100.64.0.7`은 `h`에 없었다.

### ② 미확인

연결 상태 자체는 봤다. A2(`a2_scan2.png`)에 카메라 가이드와 `PC 화면의 QR을 맞춰주세요`가 있었다. 이후 A4(`a4_connected.png`, 12:15) 상단에 `DESKTOP-EXAMPLE`과 `연결됨`, W1(`w1_connected.png`) 상단에 `연결됨: Xiaomi 2412DPC0AG`, 신뢰 기기 카드에 `Xiaomi 2412DPC0AG 연결됨`이 있었다. `USER_DONE.txt`도 생겼다.

다만 A2에서 QR을 인식한 시각부터 A4까지 10초인지는 재지 못했다. 스캐너를 연 뒤 폴링을 시작했을 때 이미 A4였다. 인식 시각이 없어서 이 항목은 통과로 적지 않았다.

### ③ 통과

W1 [변경]으로 `보낼 폴더 선택` 창이 열렸다. `REPO_ROOT_verify\source_sample\검증용폴더`를 지정했다.

- W1: 경로 `...\source_sample\검증용폴더\`, `파일 6개 · 21.4 MB · 폴더 9개`
- A4: `검증용폴더`, `파일 6개 · 21.4 MB`

PC에서 센 소스도 파일 6, 폴더 9, 22,468,268바이트(21.4 MB)였다.

### ④ 통과

이미 저장 위치가 있어서 버튼 문구는 [저장 위치 선택]이 아니라 [변경]이었다. [변경]을 누르자 DocumentsUI 폴더 선택 창이 열렸고, 위치는 `POCO X7 Pro > Download > FD_verify`였다. [이 폴더 사용] 뒤 `FolderDownload에서 폴더에 액세스하도록 허용하시겠습니까?`가 떠서 [허용]을 눌렀다.

돌아온 A4(`a4_after_allow2.png`)는 그대로 `연결됨`이었고, 라벨 `내장 저장공간/Download/FD_verify`, 저장 경로 `.../FD_verify/검증용폴더`, `여유 공간 326.9 GB`가 보였다.

### ⑤ 통과

폰의 기존 `/sdcard/Download/FD_verify/검증용폴더`를 지운 뒤 [가져오기]를 눌렀다. A6(`a6_result.png`)는 `가져오기 완료`, 성공 6, 건너뜀 0, 실패 0, 총 용량 21.4 MB, 소요 시간 5초. W1은 `전송 완료 / 성공 6 · 건너뜀 0 · 실패 0`.

상대경로(빈 폴더 `빈폴더` 포함)가 소스와 같았다. 파일 SHA-256과 크기도 모두 같았다.

| 상대경로 | 크기 | SHA-256 |
|---|---|---|
| 빈파일.txt | 0 | e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 |
| 깊은/a/b/c/deep.txt | 6 | 5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03 |
| 문서/한글 이름 파일.txt | 31 | e3bf4261d69a7e900a231f81fcde20d7be6b694d29411793aff20d4dd28e01b1 |
| 사진/random.jpg | 1234567 | 66a8805267316e0102ab437f2999202ef5aaaa7d15166542da73d48abb85c6ae |
| 사진/2026/여름/정확히_256KB.bin | 262144 | f85b11a1038cb6eac44a4945da46845f2ba446cd9182e3439420c15e3daaa565 |
| 사진/2026/큰파일_20MB.bin | 20971520 | 3b80ea7c020f6126f8dabf64f8c6316b45ad66d65e4d66f95ff77237cb5a68d9 |

`find`로 `.fdtmp-*`는 없었다.

### ⑥ 실패

진행률과 Windows 종료 쪽은 맞았다. 폰 WiFi를 끈 쪽은 허용 시간을 넘겼다.

진행률: `large_sample`(470.0 MB) 전송 중 폰 화면을 약 0.45초 간격으로 찍었다(`prog6_times.txt`).

- 12:26:12.5 `0/4 · 2.3 MB/470.0 MB · 0% · 1.8 MB/s · 4분 남음`
- 12:26:13.4 `0/4 · 4.5 MB/470.0 MB · 1% · 2.2 MB/s · 3분 남음`
- 12:26:14.3 `0/4 · 9.0 MB/470.0 MB · 2% · 3.3 MB/s · 2분 남음`

W1도 0.7초 간격으로 바뀌었다. `prog6_w1.png`는 `13.0 MB · 3% · 4.0 MB/s`, `prog6_w1b.png`는 `19.0 MB · 4% · 5.5 MB/s`. 상단은 `전송 중`. 파일 수, 바이트, %, 속도가 1초 안에 갱신됐다.

Windows 앱 강제 종료(12:26:35.732): 종료 후 2.88초에 끝난 UI 덤프에 이미 `전송이 중단되었습니다`와 `연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요.`가 있었다. 화면(`disc6_a6.png`)에도 같은 문구가 있고 오류 코드 이름은 없었다. `/sdcard/Download`에서 `.fdtmp-*` / `*fdtmp*`는 나오지 않았다.

폰 WiFi 끄기: 전송이 진행 중인 것(`wifi6b_progress.png`, `4.3 MB · 1%`)을 확인한 뒤 `svc wifi disable`(12:31:10.036). W1을 약 0.55초마다 찍었다.

- +15.70초 `wifi6b_w1_28.png`: 아직 `전송 중`, 배너 없음 (`6.3 MB`에서 멈춘 상태)
- +16.25초 `wifi6b_w1_29.png`: 상단과 전송 카드에 `연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요.` 배너, `전송 실패`, 상단 `대기 중`

허용은 15초+1초=16초다. 15.70초에는 없고 16.25초에 처음 보였다. 이 항목은 실패다. 시험 뒤 WiFi는 다시 켰고 `192.168.1.100`으로 붙는 것까지 확인했다.

### ⑦ 통과

WiFi를 끄고(`Wifi is disabled`) A1에서 PC를 탭했다(12:32:27.337). 탭 후 3.8초 UI 덤프(`net7_labs_0.txt`)에 다음 문구가 있었다.

`휴대폰이 WiFi에 연결되어 있지 않습니다. PC와 같은 WiFi에 연결한 뒤 다시 시도하세요.`

화면(`net7_now.png`)에도 같은 문구, [QR 다시 스캔] [다시 시도] [오류 보기]가 있고 오류 코드 이름은 없었다. 직전 프레임(`net7_a_0.png`)은 `PC에 연결하는 중... (192.168.0.10)` 스피너였다. 모바일 데이터가 없어서 "다른 WiFi"가 아니라 "WiFi 없음" 문구가 나온 것이다. 시험 뒤 WiFi를 다시 켰다.

### ⑧ 미확인

Windows E1은 열렸다. 안내 문구에 `이메일`과 `자동으로 전송되지 않습니다`가 있다. 보고서에는 `앱: 0.1.0+1 (debug)`, `OS: Windows 10.0.19045`, 최근 오류와 최근 로그가 있다. [복사] 후 스낵바 `복사했습니다`(`e1_wider_copied.png`)가 떴고, 클립보드(`clip_windows.txt`, 6179자)가 화면에 보이던 보고서와 같다.

Android 앱바 메뉴(`a1_overflow.png`)는 `설정`, `오류 보기`, `정보`만 있다. `로그 공유`는 없다. E1 안내 문구도 같고 [복사] 후 `복사했습니다`(`e1_android_snack3.png`)가 떴다. 폰 클립보드는 `cmd clipboard`, `dumpsys clipboard`로 읽히지 않았고, 메모 앱을 열자 기존 메모에 개인 정보가 보여 붙여넣기를 진행하지 않았다. Android 클립보드와 화면 보고서의 일치 여부는 확인하지 못했다.

### ⑨ 미확인

Windows 클립보드를 검색했다. `192.168.0.10`, `192.168.1.100`, `192.168.254.1`, `192.168.142.1`, `172.23.160.1`, `100.64.0.7`, `DESKTOP-EXAMPLE`, `content://`, `FolderDownload_verify`, `large_sample`, `E:\` 경로, IPv4 전체 주소는 없었다. 대신 `hosts":"192.168.x.x,192.168.x.x,192.168.x.x,172.23.x.x"`, `remote":"192.168.x.x"`가 있다. PC 이름은 가려진 `PC-1` 형태가 아니라 보고서에서 빠졌다.

Android 화면 보고서는 카드 오른쪽에서 잘린다. 가로로 밀어 봐도 잘린 채였다. 클립보드를 읽지 못해 전체 주소·경로·`content://` 유무를 확인하지 못했다. Windows만 맞고 Android를 끝내지 못해 항목은 미확인이다.

### ⑩ 미확인

Windows [⋯]에 `정보`, `Dart 오류 발생`이 있다(`w1_menu_try.png`). [Dart 오류 발생] 뒤에도 앱은 살아 있었고, E1 최근 오류에 `2026-11-19T03:41:17.114928Z ERROR crash StateError: Bad state: FD test error`가 생겼다(`e1_after_dart.png`).

Android A7 맨 아래에 `개발자` 섹션과 [Dart 오류 발생] [네이티브 크래시 발생]이 있다(`a7_dev.png`). [Dart 오류 발생] 뒤 앱은 계속 켜져 있었고, E1에 `2026-11-19T03:43:36.100875Z ERROR crash`가 추가됐다. 줄이 카드 너비에서 잘려 그 뒤 예외 이름은 화면에서 다 읽지 못했다.

[네이티브 크래시 발생](12:44:14) 뒤 프로세스가 없고 런처가 앞에 왔다. 다시 실행하니 A1 배너 `지난번에 앱이 비정상 종료되었습니다.`와 [오류 보기] [닫기]가 떴다(`a1_native_banner.png`, `a1_after_native_labs.txt`). E1 최근 오류 맨 아래는 `2026-11-19T03:44:21.942087Z ERROR nativ`에서 잘리고, 다음 줄은 `java.lang.RuntimeException: FD test r`에서 잘렸다. `native_crash` 전체와 예외 이름 전체를 화면에서 읽지 못했다. 그래서 이 항목은 통과로 적지 않았다.

### ⑪ 통과

이미 페어링된 PC를 A1에서 탭했다. QR 스캔은 쓰지 않았다.

(a) A4에서 뒤로 가면 `연결 끊기 / PC와 연결을 끊을까요?` [취소] [끊기]가 뜬다(`disc_dialog.txt`). [끊기] 후 A1에서 PC를 탭한 시각부터 UI 덤프에 `연결됨`이 나온 시각:

1. 4.92초 (`re_ok_time.txt`, `w1_re_ok.png`)
2. 3.67초 (`re_a23_log.txt`, `w1_a2.png`)
3. 4.21초 (`w1_a3.png`)

(b) Windows 앱을 종료하고 다시 실행한 뒤 A1에서 PC를 탭:

1. 3.68초 (`w1_b1.png`)
2. 3.61초 (`w1_b2.png`)
3. 3.68초 (`w1_b3.png`)

여섯 번 모두 10초 안에 A4 `연결됨`이었다. 폰이 A3에서 실패한 적은 이 재연결에서는 없었다.

### ⑫ 통과

위 여섯 번 모두, 폰 덤프에서 `연결됨`을 본 뒤 0.6초 안에 찍은 W1이 `연결됨: Xiaomi 2412DPC0AG`였다. 신뢰 기기 카드도 `연결됨`이었다.

A4에서 [끊기]를 누른 뒤 W1이 `대기 중`으로 돌아온 시각은 1.62초, 1.62초, 1.64초(`w1_disc_1.png`, `w1_a2_disc.png`, `w1_a3_disc.png`)로 2초 안이었다.

### ⑬ 통과

force-stop 직전 A4(`a4_before_clear.txt`): `내장 저장공간/Download/FD_verify`, `여유 공간 327.2 GB`.

`am force-stop` 후 다시 실행하면 A1에 같은 PC가 남아 있었다. PC를 탭한 뒤 처음 `연결됨`이 보인 덤프(+4.16초, `a13_connected.txt`)에 이미 같은 위치와 `여유 공간 327.2 GB`가 있었다. `-`가 아니었다. 화면(`a13_space.png`)도 같다. `연결됨`을 본 시점과 여유 공간이 같은 덤프에 있으므로 2초 조건 안이다.

## 실패·미확인에서 기대와 실제

- ②: 인식 후 10초 안에 A4인지를 기대했다. A4와 양쪽 `연결됨`은 보였으나 인식 시각을 잡지 못했다.
- ⑥: 폰 WiFi를 끈 뒤 16초 안에 W1 배너를 기대했다. 15.70초 화면에는 배너가 없고 16.25초 화면에 처음 있었다. 문구 자체는 기대한 문장과 같았다. Windows를 종료한 쪽은 3초 안에 같은 문구가 나왔다.
- ⑧⑨: Android [복사] 스낵바는 봤다. 클립보드 원문을 읽지 못해 화면 보고서와 같은지, 전체 IP·경로·`content://`가 없는지 확인하지 못했다.
- ⑩: 네이티브 크래시 후 배너와 `ERROR nativ...`, `java.lang.RuntimeException: FD test r...`까지는 봤다. 카드 너비에서 잘려 `native_crash`와 예외 이름 전체를 확인하지 못했다.

## 관찰 사항 (필수 통과 외)

- 최소화 후 복원: 복원 직후 카운트다운 `3:48 후 새로고침`, 약 3초 뒤 `3:44`. 상단 `연결됨: Xiaomi 2412DPC0AG`와 폴더 경로는 유지됐다(`w1_restored1.png`, `w1_restored2.png`). 전송 중이 아니라서 진행률이 바뀌는지는 보지 못했다.
- SAF에서 돌아와 A4 `연결됨`이 유지됐다(`a4_after_allow2.png`).
- 이미 실행 중인 `folder_download.exe`를 한 번 더 실행해도 창은 1개, 같은 창 id였다(`evidence/single_instance.txt`). 기존 창이 앞으로 왔는지는 포커스를 따로 기록하지 못했다.
- 첫 실행 W1에 `지난번에 앱이 비정상 종료되었습니다.` 배너가 있었다. 이번 검증에서 누르기 전의 이전 실행 기록이다. taskkill로 끈 뒤 다시 띄운 `w1_b1.png`에도 같은 배너가 다시 떴다.
- 전송이 끊긴 뒤 다시 연결돼도 W1 전송 카드의 `전송 실패`와 `연결이 끊어졌습니다...` 배너가 남았다. 상단 상태는 `연결됨`으로 바뀌었다.
- 끊긴 전송의 A6는 성공 0, 건너뜀 0, 실패 0이었다. 중단인데 실패 수가 0이다.
- A3 제목은 `연결`이다. 디자인 예시의 연결 중 문구 `PC에 연결하는 중… (IP)`는 실패 직전에 보였다.
- 저장 위치가 있으면 버튼이 [저장 위치 선택]이 아니라 [변경]이다.
- Android E1 보고서 본문은 오른쪽으로 잘리고, 가로로 밀어도 더 보이지 않았다.
- Windows 오류 보고서에 `받는 곳: nidus0526@gmail.com`이 있다.
- QR의 `h`에 이더넷과 가상 어댑터 IP는 있고 NordVPN `100.64.0.7`은 없다.

통과 8 / 실패 1 / 미확인 4
