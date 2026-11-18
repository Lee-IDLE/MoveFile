> 검증 1회차 (2026-11-18, 보완 1차 빌드). 블라인드 검증 에이전트(pi 새 세션)가 작성한 원문. 접근 점검: 허용 폴더 밖 파일 열람 기록 없음.

# FolderDownload 블라인드 검증 결과서

- 검증 일시: 2026-11-18 11:49–12:02 (KST)
- PC: DESKTOP-EXAMPLE, Windows 10 Pro 10.0.19045, 유선 192.168.0.10/24
- 폰: Xiaomi 2412DPC0AG, Android 16 (SDK 36), adb 시리얼 DEVICE_SERIAL, USB 연결
- 산출물: `bin\windows\folder_download.exe`, `bin\app-debug.apk` (설치 후 versionName 0.1.0)
- 소스 프로젝트와 구현 보고서는 보지 않았다. 화면과 기기 로그만 사용했다.

## 항목별 판정

| 번호 | 항목 | 판정 | 근거 |
|---|---|---|---|
| ① | Windows 실행 시 QR 표시 | 통과 | `evidence/w1_within3s.png`, `evidence/w1_launch_timing.txt`, `evidence/w1_clean.png`, `evidence/qr_decode.txt`, `evidence/qr_decode_session2.txt` |
| ② | QR 스캔 → 페어링, 양쪽 연결 상태 | 실패 | `evidence/a1_launch2.png`, `evidence/a1_crash_short.txt`, `evidence/a1_relaunch.png`, `evidence/a1_relaunch_runtime.txt` |
| ③ | Windows 폴더 선택 | 실패 | `evidence/w1_folder_dialog.png`, `evidence/w1_after_folder.png` |
| ④ | Android 저장 폴더 선택 | 실패 | ②와 같은 크래시 증거 |
| ⑤ | 전체 구조 복사 | 실패 | 전송을 시작할 화면이 없음 |
| ⑥ | 진행률과 끊김 오류 | 실패 | 전송을 시작할 화면이 없음 |
| ⑦ | 다른 네트워크 실패 메시지 | 실패 | 연결 시도 화면이 없음 |

## ① Windows 실행 시 QR 표시 — 통과

1. `folder_download.exe`를 실행했다. 창 제목은 FolderDownload, 기본 크기는 1000×680이었다.
2. 첫 실행 직후 `Windows 보안 경고` 창이 따로 떴다. 캡처 전에 사라져 대화상자 화면은 남기지 못했다. 이후 `netsh`로 확인한 방화벽 규칙은 이름 `folder_download`, 개인 프로필 TCP/UDP 허용, 공용 프로필 차단이었다.
3. 3초 조건은 재실행으로 확인했다. 프로세스 시작 후 1.848초에 창이 보였고, 2.053초에 화면을 저장했다 (`evidence/w1_launch_timing.txt`).
4. 그 화면(`evidence/w1_within3s.png`)에서 다음이 읽혔다. 다른 창이 일부를 가렸지만 문구는 구분됐다.
   - QR
   - `4:58 후 새로고침`
   - `192.168.0.10:47823`
   - 상단 `대기 중`
5. 같은 세션의 깨끗한 창 캡처(`evidence/w1_clean.png`)에서 QR을 디코딩했다. 결과는 `evidence/qr_decode_session2.txt`.
   - 형식 `fd1://pair?v=1&id=<32자 hex>&n=...&k=<base64url 32바이트>&t=<base64url 16바이트>&p=<포트>&h=<IP,...>`에 맞았다.
   - `n=DESKTOP-EXAMPLE`, `p=47823`
   - `h=192.168.0.10,192.168.254.1,192.168.142.1,172.19.0.1`
6. 첫 실행 캡처(`evidence/w1_launch.png`, 시작 약 33초 뒤, 카운트다운 `4:27`)의 QR도 같은 형식이다 (`evidence/qr_decode.txt`). `id`와 `k`는 재실행 후에도 같았고 `t`만 달랐다.

## ② QR 스캔 → 페어링 — 실패

기대한 것: A1에서 QR 스캔으로 A2에 들어가고, 10초 안에 A4로 이동한 뒤 양쪽에 `연결됨`이 보인다.

실제로 한 일:

1. `adb install -r`은 `INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`로 거절됐다. 폰에 허용 대화상자는 보이지 않았다.
2. `adb install -r -t -g`는 Success. 패키지 `com.folderdownload.app`, 시작 액티비티 `.MainActivity`.
3. `am start -n com.folderdownload.app/.MainActivity` 직후 앱이 바로 죽었다. 화면은 개발자 옵션 위에 `FolderDownload이(가) 계속 중단됨` 대화상자였다 (`evidence/a1_launch2.png`). 신고는 누르지 않고 취소를 눌렀다.
4. 제거 후 다시 설치하고 한 번 더 실행해도 같은 예외로 죽었다 (`evidence/a1_relaunch_runtime.txt`). 두 번째에는 대화상자가 스크린샷 시점에 안 보였고, 로그만 남았다.
5. logcat 원인 (`evidence/a1_crash_short.txt`):

```
java.lang.ClassCastException: com.folderdownload.app.MainActivity cannot be cast to androidx.activity.ComponentActivity
    at com.folderdownload.app.SafPlugin.<init>(SafPlugin.kt:31)
    at com.folderdownload.app.MainActivity.configureFlutterEngine(MainActivity.kt:10)
```

A1, A2, A3, A4는 한 번도 나타나지 않았다. QR을 비추는 사람 도움 단계는 시작하지 않았다. 페어링과 `연결됨` 문구는 확인하지 못했다.

## ③ Windows 폴더 선택 — 실패

Windows 쪽만 동작했다. 통과 조건의 A4 갱신은 확인하지 못했고, 앱이 그 화면에 도달하지 못했다.

1. W1의 [폴더 선택]을 눌렀다. `보낼 폴더 선택` 창이 열렸다 (`evidence/w1_folder_dialog.png`).
2. 폴더 입력란에 `REPO_ROOT_verify\source_sample\검증용폴더`를 넣고 [폴더 선택]을 눌렀다. 대화상자가 닫혔다.
3. W1 보낼 폴더 카드 (`evidence/w1_after_folder.png`):
   - 경로 `REPO_ROOT_verify\source_sample\검증용폴더\`
   - `파일 6개 · 21.4 MB · 폴더 9개`
   - [변경] 표시
4. 샘플 폴더를 직접 세면 파일 6개, 하위 폴더 9개, 합계 22,468,268바이트(1024 기준 21.4 MB)라 화면 통계와 같다.
5. A4의 PC 폴더 카드는 앱이 뜨지 않아 갱신 여부를 볼 수 없었다. 그래서 항목 전체는 실패다.

## ④ Android 저장 폴더 선택 — 실패

기대한 것: [저장 위치 선택] → SAF 창 → A4에 label, 저장 경로, 여유 공간.

앱이 시작 직후 종료되어 버튼을 누를 화면이 없었다. SAF 창은 열리지 않았다.

## ⑤ 전체 구조 복사 — 실패

기대한 것: `검증용폴더`를 받은 뒤 상대경로 집합과 파일별 SHA-256이 소스와 같다.

가져오기를 누를 A4가 없어서 전송을 시작하지 못했다. PC·폰 해시 비교는 하지 않았다. 폰의 `Download/FD_verify`도 만들지 않았다.

## ⑥ 진행률과 끊김 오류 — 실패

기대한 것: 전송 중 A5와 W1에 진행률, 파일 수, 바이트, 속도가 1초 안에 갱신되고, 끊으면 15초 안에 `CONN_LOST`, 임시 파일 `.fdtmp-*`가 남지 않는다.

전송이 시작되지 않아 진행률도 끊김도 재현하지 못했다. WiFi를 끄거나 Windows 앱을 종료하는 시험은 하지 않았다.

## ⑦ 다른 네트워크 실패 메시지 — 실패

기대한 것: WiFi를 끈 뒤 연결을 시도하면 약 5초 후 A3에 `NET_DIFFERENT_NETWORK` 또는 `NET_NO_WIFI`.

연결을 시도할 화면이 없었다. WiFi는 끄지 않았고, 시험 후 다시 켤 일도 없었다.

## 관찰 사항 (필수 통과 외)

- W1 상단 안내 배너 문구는 디자인 예시보다 길다. 화면에 보인 문장: `Windows 방화벽 창이 뜨면 '개인 네트워크'를 허용하세요. 휴대폰에서 연결되지 않으면 방화벽 설정을 확인하세요.` [닫기]가 있다. 디자인 문장은 `Windows 방화벽 창이 뜨면 '개인 네트워크'를 허용하세요`까지다.
- 그 외 W1에서 확인한 문구는 디자인과 같다. `대기 중`, `Android 앱에서 스캔하세요`, `n:nn 후 새로고침`, `보낼 폴더를 선택하세요`, `휴대폰에서 '가져오기'를 누르면 전송이 시작됩니다`, `신뢰 기기`.
- QR의 `h`에 환경 설명의 NordLynx 주소 100.64.0.7은 없었다. 형식 자체는 맞다.
- 통계를 계산하는 동안의 `계산 중…` 스피너는 캡처하지 못했다. 폴더 선택 직후 이미 통계가 보였다.
- Android는 A1 빈 상태(`PC와 연결하세요`)까지 가지 못하고 시스템 충돌 대화상자만 보였다.
- 검증이 끝날 때 Windows 앱은 폴더가 선택된 채로 켜 두었다. 폰은 홈 화면으로 돌아갔고, 시험 중 켠 화면 유지(`svc power stayon true`)는 끄고 끝냈다.

통과 1 / 실패 6 / 미확인 0
