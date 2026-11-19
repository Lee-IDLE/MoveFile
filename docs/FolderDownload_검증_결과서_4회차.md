# FolderDownload 블라인드 검증 결과서

검증 일시: 2026-11-18 23:53 ~ 2026-11-19 00:36 (로컬)

## 환경

- PC: DESKTOP-EXAMPLE, Windows 10.0.19045 (앱 보고서 표기). 이더넷 192.168.0.10. 화면 1개 2560×1440.
- 폰: Xiaomi 2412DPC0AG, Android 16, adb 시리얼 DEVICE_SERIAL. WiFi 192.168.1.100 (`HOME_WIFI_5G`). 검증 종료 시 WiFi는 켜져 있고 같은 SSID에 연결됨.
- 실행 파일: `bin\windows\folder_download.exe`, `bin\app-debug.apk` (`com.folderdownload.app`, `adb install -r` 성공).
- 프로젝트 소스와 구현 보고서는 열지 않았다.

## 항목별 표

| 번호 | 항목 | 판정 | 근거 |
|---|---|---|---|
| ① | Windows 실행 시 QR 표시 | 통과 | `evidence/w1_fast_1797.png`, `evidence/qr_decoded.txt`, `evidence/w1_within3s.png` |
| ② | QR 스캔 → 페어링, 양쪽 연결 상태 | 미확인 | `evidence/a2_after_rescan.png`, `evidence/a_now.png`, `evidence/w1_now.png` |
| ③ | Windows 폴더 선택 | 실패 | `evidence/w_folder_picker.png`, `evidence/a4_after_folder.png`, `evidence/w1_resized.png` |
| ④ | Android 저장 폴더 선택 | 통과 | `evidence/a4_saf2.png`, `evidence/a4_saf_confirm.png`, `evidence/a4_after_folder.png` |
| ⑤ | 전체 구조 복사 | 통과 | `evidence/a_xfer_now.png`, `evidence/source_hashes.txt`, `evidence/phone_hashes_raw.txt`, `evidence/phone_dirs.txt` |
| ⑥ | 진행률과 끊김 오류 | 실패 | `evidence/a5_prog_live2.png`, `evidence/w1_prog_live1.png`, `evidence/a6_error.png`, `evidence/w1_after_wifioff_late.png` |
| ⑦ | 다른 네트워크 실패 메시지 | 미확인 | `evidence/a1_wifioff.png`, `evidence/a_qrwifi2_texts.txt` |
| ⑧ | 오류 보기 화면과 복사 | 미확인 | `evidence/a_menu.png`, `evidence/e1_android.png`, `evidence/e1_android_copied.png`, `evidence/e1_windows_copied.png`, `evidence/clip_windows.txt` |
| ⑨ | 보고서 가림 | 통과 | `evidence/clip_windows.txt`, `evidence/e1_android_ui.xml` |
| ⑩ | 예상하지 못한 오류 기록 | 통과 | `evidence/a7_settings.png`, `evidence/e1_after_dart_ui.xml`, `evidence/a1_after_native.png`, `evidence/e1_native_ui.xml`, `evidence/e1_after_win_dart.png` |
| ⑪ | 신뢰 기기 재연결 | 미확인 | `evidence/a1_trusted.png`, `evidence/a4_reconnect.png`, `evidence/a1_wifioff.png` |
| ⑫ | W1 상태 갱신 | 실패 | `evidence/w1_after_timeout.png`, `evidence/w1_live_desktop.png`, `evidence/w1_after_retry.png` |
| ⑬ | 기억된 저장 위치 여유 공간 | 미확인 | `evidence/a4_after_folder.png`, `evidence/a_retry_texts.txt` |

한 줄 요약: 통과 5 / 실패 3 / 미확인 5

## 항목별 상세

### ① 통과

`folder_download.exe`를 시작하고 창 핸들이 생긴 직후 화면을 찍었다. 시작 후 1797ms 캡처(`w1_fast_1797.png`)에 QR, `4:59 후 새로고침`, `192.168.0.10:47823`이 보였다. 같은 실행의 깨끗한 창 캡처(`w1_within3s.png`, `w1_start.png`)에서 QR을 디코딩했다.

디코딩 결과(`qr_decoded.txt`):

`fd1://pair?v=1&id=bb783e794c89e8b5f832af91f287f162&n=DESKTOP-EXAMPLE&k=B2KZ6Lo8HSYrfznKXm_5b6fKp__GgEqoTrQ0NuQMbm8&t=…&p=47823&h=192.168.0.10,172.25.16.1,192.168.254.1,192.168.142.1`

`id`는 32자 hex, `k`는 32바이트, `t`는 16바이트 base64url이었다. `t`는 새로고침마다 바뀌었다.

### ② 미확인

폰 A1은 처음 "PC와 연결하세요" / "PC에서 FolderDownload를 실행한 뒤 QR을 스캔하세요" / [QR 스캔]이었다 (`a1_start2.png`, `a1_start_ui.xml`). Windows에는 이미 신뢰 기기 "Xiaomi 2412DPC0AG"가 있었다.

A2를 열자 카메라와 "PC 화면의 QR을 맞춰주세요"가 보였다 (`a2_after_rescan.png`). 카메라는 PC 화면이 아니라 방 안을 비추고 있었다. `NEED_USER.txt`로 QR을 비춰 달라고 요청하고 5초 간격으로 10분을 기다렸으나 화면은 A2 그대로였고 `USER_DONE.txt`는 생기지 않았다. 요청 파일은 지웠다.

그 전에 양쪽이 한 번 연결된 화면은 있었다. A4 상단 "연결됨"과 `DESKTOP-EXAMPLE` (`a_now.png`), W1 상단 "연결됨: Xiaomi 2412DPC0AG", 신뢰 기기 카드 "Xiaomi 2412DPC0AG 연결됨" (`w1_now.png`). A2에서 QR을 인식해 10초 안에 A4로 가는 과정은 보지 못했다. 그래서 ②는 통과로 치지 않는다.

### ③ 실패

W1 [변경]으로 "보낼 폴더 선택" 창이 열렸다 (`w_folder_picker.png`). `source_sample\검증용폴더`를 고르고 [폴더 선택]을 눌렀다.

A4 PC 폴더 카드는 `검증용폴더`, `파일 6개 · 21.4 MB`로 바뀌었다 (`a4_after_folder.png`, `a4_after_folder_texts.txt`).

같은 시각 W1 보낼 폴더 카드는 `REPO_ROOT_verify\large_sample\`, `파일 4개 · 470.0 MB · 폴더 0개` 그대로였다. 창 크기를 바꿔 다시 그린 뒤에도 같았다 (`w1_resized.png`). 기대는 Windows에도 같은 경로와 통계가 보이는 것이었다.

### ④ 통과

A4 [변경]으로 SAF(DocumentsUI)가 열리고 현재 폴더는 `FD_verify`였다 (`a4_saf2.png`). [이 폴더 사용] 후 "FolderDownload에서 폴더에 액세스하도록 허용하시겠습니까?" / `"FD_verify"에 대한 액세스를 허용합니다.` [취소] [허용]이 나왔다 (`a4_saf_confirm.png`). [허용]을 눌렀다.

그 직전·직후 A4에는 `내장 저장공간/Download/FD_verify`, 저장 경로 `…/FD_verify/검증용폴더` 또는 `…/large_sample`, 여유 공간 `326.6 GB`가 보였다 (`a4_after_folder.png`, `a_retry_texts.txt`). label, 저장 경로, 여유 공간 숫자가 모두 있었다.

### ⑤ 통과

폰의 기존 `Download/FD_verify/검증용폴더`를 지운 뒤 [가져오기]를 눌렀다. 결과 화면: "가져오기 완료", 성공 6, 건너뜀 0, 실패 0, 총 용량 21.4 MB, 소요 시간 5초 (`a_xfer_now.png`).

소스(`source_hashes.txt`)와 폰(`phone_hashes_raw.txt`, `phone_find.txt`, `phone_dirs.txt`)을 비교했다.

- 상대 경로 파일 6개 SHA-256과 크기가 같다. 빈 파일 `빈파일.txt` (0바이트), 한글 이름 `문서/한글 이름 파일.txt`, `사진/2026/여름/정확히_256KB.bin` (262144), `사진/2026/큰파일_20MB.bin` (20971520) 포함.
- 빈 폴더 `빈폴더/`가 폰에 있다.
- 하위 폴더 `깊은/a/b/c`, `문서`, `사진/2026/여름`이 같다.

### ⑥ 실패

큰 폴더(`large_sample`, A4 표시 파일 4개 · 470.0 MB) 전송 중 A5에 진행 정보가 보였다.

- `a_after_longpress.png`: 전송 중, `0/4 파일 · 111.0 MB/470.0 MB`, `24%`, `big.bin · 4.7 MB/s · 1분 남음`
- `a5_prog_live2.png`: `2/4 파일 · 301.5 MB/470.0 MB`, `64%`, `big3.bin · 4.5 MB/s · 38초 남음`

두 캡처 간격은 1초보다 길어서, "1초 안의 간격으로 갱신"까지는 확인하지 못했다. 표시 항목(%, 파일 수, 바이트, 속도)은 A5에 있었다.

같은 전송 중 W1은 진행률이 없었다. `w1_prog_live1.png`는 여전히 "휴대폰에서 '가져오기'를 누르면 전송이 시작됩니다"이고 상단은 "연결됨: Xiaomi 2412DPC0AG"였다. 기대는 A5와 W1 둘 다 진행률이 보이는 것이다. W1이 없어서 ⑥은 실패다.

Windows 앱을 종료한 뒤(00:22:30) 폰은 결과 화면에 "전송이 중단되었습니다"와 "연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요."를 보였다 (`a6_error.png`, `a6_error_texts.txt`). 폴링이 종료 약 8초 뒤에 시작됐고, 그 첫 확인(약 11초 시점)에 이미 문구가 있었다. 오류 코드 이름은 화면에 없었다. `/sdcard/Download/FD_verify` 아래에 `.fdtmp-`로 시작하는 파일은 없었다. 끝난 파일 `big.bin`, `big2.bin`만 남아 있었다.

폰 WiFi를 끈 뒤 W1 배너는 35초 시점 캡처에서 같은 문구로 보였다 (`w1_after_wifioff_late.png`). 16초 안의 창 캡처는 다른 창에 가려 확인하지 못했다. 이 부분의 시간 조건은 미확인이다.

### ⑦ 미확인

폰 WiFi를 끄고(`cmd wifi status`: Wifi is disabled) 연결을 시도하려 했다. A1은 신뢰 PC 카드 없이 "PC와 연결하세요"만 보였다 (`a1_wifioff.png`). PC를 탭할 수 없었다. [QR 스캔]은 카메라 화면("PC 화면의 QR을 맞춰주세요")으로 갔고, 약 5초 뒤 A3의 WiFi 문구는 나오지 않았다 (`a_qrwifi2_texts.txt`). 기대한 "PC와 같은 WiFi에 연결되어 있지 않습니다…" 또는 "휴대폰이 WiFi에 연결되어 있지 않습니다…"는 보지 못했다. 검증 끝에 WiFi는 다시 켜 `HOME_WIFI_5G`에 연결됨을 확인했다.

### ⑧ 미확인

Android 앱바 메뉴는 "설정", "오류 보기", "정보"만 있었다. "로그 공유"는 없었다 (`a_menu.png`). E1 안내 문구에 "이메일"과 "자동으로 전송되지 않습니다"가 있다 (`e1_android.png`). 보고서에 `앱: 0.1.0+1 (debug)`, `OS: Android 16 · 2412DPC0AG`, 최근 로그가 보였다. [복사] 후 스낵바 "복사했습니다" (`e1_android_copied.png`). 폰 클립보드는 `dumpsys clipboard`가 비어 읽히지 않았고, 메모 앱 붙여넣기는 기존 메모를 건드리지 않기 위해 하지 않았다. Android 클립보드와 화면 보고서의 일치 비교는 미확인이다.

Windows [오류 보기]로 E1이 열렸다. 안내 문구, `앱: 0.1.0+1 (debug)`, `OS: Windows 10.0.19045`, 최근 오류, 최근 로그가 보였다 (`e1_windows_try.png`). [복사] 후 "복사했습니다" (`e1_windows_copied.png`). 클립보드를 `evidence/clip_windows.txt`에 저장했다. 내용은 화면 보고서 본문(버전, OS, 최근 오류, 최근 로그)과 같다. Android 쪽 클립보드를 확인하지 못해 항목 전체는 미확인이다.

### ⑨ 통과

연결·전송 뒤에 복사·표시된 보고서를 검색했다.

- Windows 클립보드(`clip_windows.txt`): `192.168.0.10`, `192.168.1.100`, `DESKTOP-EXAMPLE`, `content://`, `E:\` 경로 없음. `192.168.x.x`가 19회, `172.25.x.x`가 5회 있다.
- Android E1 UI 덤프(`e1_android_ui.xml`): 전체 IPv4, `DESKTOP`, `content://`, `FolderDownload_verify` 없음. `hosts`는 `192.168.x.x,172.25.x.x,…` 형태다.

`PC-1`이나 `…/<이름>` 형태는 두 보고서에서 보이지 않았다. PC 이름과 폴더 경로는 마스킹 문자열 대신 빠져 있었다. 금지된 원문은 없었다.

### ⑩ 통과

A7 맨 아래에 "개발자"와 [Dart 오류 발생] [네이티브 크래시 발생]이 있다 (`a7_settings.png`).

[Dart 오류 발생] 뒤에도 설정 화면에 머물렀다. E1 최근 오류에 `ERROR crash StateError: Bad state: FD test error`가 있다 (`e1_after_dart_ui.xml`).

[네이티브 크래시 발생] 뒤 프로세스 `com.folderdownload.app`가 사라졌다. 다시 실행하니 A1에 "지난번에 앱이 비정상 종료되었습니다."와 [오류 보기] [닫기]가 떴다 (`a1_after_native.png`). E1 최근 오류에 `ERROR native_crash java.lang.RuntimeException: FD test native crash`가 있다 (`e1_native_ui.xml`).

Windows [⋯] 메뉴에 "Dart 오류 발생"이 있다 (`w_overflow2.png`). 누른 뒤 앱은 종료되지 않았고, E1 최근 오류에 `ERROR crash StateError: Bad state: FD test error`가 추가됐다 (`e1_after_win_dart.png`).

### ⑪ 미확인

한 번은 A1의 `DESKTOP-EXAMPLE` 카드("마지막 연결 1분 전")를 눌러 A4 "연결됨"이 됐다 (`a1_trusted.png`, `a4_reconnect.png`). 탭부터 "연결됨"까지의 시간을 초 단위로 재지 못했다. 뒤로 가기로 끊고 3회, Windows 재실행 후 3회라는 절차는 하지 않았다.

WiFi를 끈 뒤 앱을 다시 열자 A1에서 그 PC 카드가 사라졌다 (`a1_wifioff.png`). WiFi를 다시 켠 뒤에도 A1은 "PC와 연결하세요"만 보였다 (`a1_after_native.png`). QR 없이 10초 안 재연결 3회 연속은 확인하지 못했다. `pm clear`는 하지 않았다.

### ⑫ 실패

첫 실행이 오래 떠 있는 동안 폰은 "연결이 끊어졌습니다…"를 보이고 있었는데, W1 상단은 계속 "연결됨: Xiaomi 2412DPC0AG"였다 (`w1_after_timeout.png`, `w1_live_desktop.png`). 그 상태는 10분 이상 유지됐다. 기대는 연결이 끊긴 뒤 2초 안에 "대기 중"으로 돌아가는 것이다.

앱을 다시 실행한 직후에는 상단이 "대기 중"이었다 (`w1_relaunch2.png`). 폰에서 다시 연결한 뒤 W1은 "연결됨: Xiaomi 2412DPC0AG"로 바뀌었다 (`w1_after_retry.png`). 이 갱신이 2초 안인지는 재지 못했고, 3회 연속도 하지 않았다. 위에 본 장시간 "연결됨" 유지 때문에 실패로 둔다.

### ⑬ 미확인

저장 위치를 고른 뒤 A4에 `내장 저장공간/Download/FD_verify`와 `여유 공간 326.6 GB`가 보였다 (`a4_after_folder.png`). 홈으로 나갔다가 다시 연결했을 때도 `326.6 GB`였다 (`a_retry_texts.txt`). `-`로 남아 있지는 않았다.

지정된 절차(`am force-stop` 후 다시 실행, PC 탭, 2초 안에 같은 위치와 여유 공간)는 하지 않았다. 네이티브 크래시 뒤 재실행에서는 A4까지 다시 들어가지 못했다.

## 실패·미확인에서 기대와 실제

- ②: QR 인식 후 10초 안 A4를 기대했다. 사람은 10분 안에 스캔하지 않았고, A2에 머물렀다. 그 전 연결은 양쪽 "연결됨"만 확인됐다.
- ③: Windows 카드도 `검증용폴더`와 같은 통계를 기대했다. A4만 바뀌고 Windows는 `large_sample` / 470.0 MB로 남았다.
- ⑥: 전송 중 W1에도 %, 파일 수, 바이트, 속도가 보이길 기대했다. W1은 대기 문구였다. 폰 WiFi를 끈 뒤 16초 안 W1 배너는 창이 가려 확인하지 못했고, 35초 시점에는 문구가 있었다.
- ⑦: WiFi 없이 연결을 시도하면 A3 문구를 기대했다. 신뢰 PC가 목록에 없어 탭할 수 없었고, QR은 카메라만 열렸다.
- ⑧: Android [복사] 클립보드를 화면 보고서와 맞추길 기대했다. 클립보드를 읽지 못했다. Windows 쪽은 일치했다.
- ⑪: QR 없이 10초 안 A4를 각 3회 기대했다. 카드가 사라진 뒤 절차를 끝내지 못했다.
- ⑫: 끊긴 뒤 2초 안 "대기 중"을 기대했다. 한 세션에서는 수 분 이상 "연결됨"이었다.
- ⑬: force-stop 뒤 2초 안 여유 공간을 기대했다. 그 절차를 실행하지 못했다. 다른 재연결에서는 326.6 GB가 보였다.

## 관찰 사항

- 첫 Windows 프로세스에서 만료 카운트다운이 `4:13 후 새로고침`에 멈춰 있었다. 창 크기를 바꿔도 같았다. 프로세스를 다시 띄우면 `4:46`에서 줄어들었다 (`w1_relaunch2.png`의 4:46, 나중 `w1_after_e1_back.png`의 2:34).
- 그 세션의 W1은 폴더 변경과 전송 진행도 화면에 반영하지 않았다. 폰에는 반영됐다. 재실행 뒤에는 폴더 경로 `large_sample`과 연결 상태가 화면에 맞았다.
- SAF를 여는 동안 폰 연결이 끊기고 A3에 "연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요."가 나왔다 (`a4_after_saf.png`).
- WiFi를 끈 뒤 A1에서 신뢰 PC 카드가 사라졌다. WiFi를 다시 켠 뒤에도 빈 상태였다. 앱 데이터는 지우지 않았다.
- A2 안내 문구는 디자인과 같다. Windows 방화벽 창은 이번 실행에서 보지 못했다.
- 홈으로 나갔을 때 폰은 연결 끊김 문구를 보였고, 그때 W1은 아직 "연결됨"이었다.
- 끊김 후 W1 상단은 "대기 중"인데 전송 카드 제목은 "연결 끊김"인 상태가 있었다 (`w1_after_wifioff_late.png`).
- Android [가져오기] 등 일부 버튼은 `input tap`에 반응하지 않고, 같은 좌표의 짧은 `input swipe`에 반응했다.
- Git Bash에서 `adb exec-out screencap`을 리다이렉트하면 PNG가 깨졌다. 이후에는 `screencap` 후 `adb pull`만 썼다.

한 줄 요약: 통과 5 / 실패 3 / 미확인 5
