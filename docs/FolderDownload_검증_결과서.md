> 검증 3회차 (2026-11-18, 보완 3차 빌드 ee51e28). 블라인드 검증 에이전트(pi 새 세션) 원문. 접근 점검: 허용 폴더 밖 파일 열람 기록 없음.

# FolderDownload 블라인드 검증 결과서

- 검증 일시: 2026-11-18 17:49–18:28 (로컬)
- PC: DESKTOP-EXAMPLE, Windows 10 Pro 10.0.19045.6466, 유선 192.168.0.10
- 폰: Xiaomi 2412DPC0AG (POCO X7 Pro), Android 16, adb 시리얼 DEVICE_SERIAL, WiFi 192.168.1.100 (SSID HOME_WIFI_5G)
- 산출물: `bin\windows\folder_download.exe`, `bin\app-debug.apk` (설치 후 패키지 `com.folderdownload.app`)
- 소스 프로젝트 폴더는 열지 않았다. 화면·UI 덤프·해시만 근거로 했다.

## 항목별 판정

| 번호 | 항목 | 판정 | 근거 |
|---|---|---|---|
| ① | Windows 실행 시 QR 표시 | 통과 | `w1_within3s.png`, `qr_decoded.txt` |
| ② | QR 스캔 → 페어링, 양쪽 연결 상태 | 통과 | `scan_poll.log`, `a2_scanner.png`, `a_timed_transition.png`, `w1_recheck2.png` |
| ③ | Windows 폴더 선택 | 통과 | `w_folder_picker.png`, `w1_after_pick_sourcesample.png`, `a4_after_sourcesample.png`, `w1_reselected_verifyfolder.png`, `a4_after_reselect_ui.txt` |
| ④ | Android 저장 폴더 선택 | 통과 | `a_saf.png`, `a_saf_typed2.png`, `a_saf_fdverify.png`, `a4_after_saf.png`, `a_rescan_result.png` |
| ⑤ | 전체 구조 복사 | 통과 | `source_manifest.txt`, `phone_find.txt`, `phone_hashes.txt`, `xfer_phone_1.png` |
| ⑥ | 진행률과 끊김 오류 | 통과 | `prog_phone_1.png`, `prog_win_1.png`, `killprep_phone_a.png`, `killprep_phone_b.png`, `killprep_win_1.png`, `killprep_win_2.png`, `a5_before_kill.png`, `a6_connlost.png`, `connlost2_last.txt`, `wifi_off_win_16.png`, `wifi_off_win_17.png` |
| ⑦ | 다른 네트워크 실패 메시지 | 통과 | `a3_net7.png`, `net7_last.txt`, `net7.log` |

## 항목별 상세

### ① Windows 실행 시 QR 표시

1. `folder_download.exe`를 실행했다. 창은 1000×680, 제목 FolderDownload.
2. 3초 조건을 맞추려고 종료 후 다시 실행했다. launch 명령이 창을 돌려준 시점은 시작 후 2.46초, 스크린샷은 시작 후 3.90초였다. 그 화면의 카운트다운은 `4:57 후 새로고침`이라, QR은 창이 뜬 직후부터 있었다.
3. 화면에 QR, `Android 앱에서 스캔하세요`, `4:57 후 새로고침`, `192.168.0.10:47823`, 상단 `대기 중`이 보였다 (`w1_within3s.png`).
4. QR을 디코딩했다 (`qr_decoded.txt`).

```
fd1://pair?v=1&id=bb783e794c89e8b5f832af91f287f162&n=DESKTOP-EXAMPLE&k=B2KZ6Lo8HSYrfznKXm_5b6fKp__GgEqoTrQ0NuQMbm8&t=-Wr2DNDy2zkeH_7sRUQ0tg&p=47823&h=192.168.0.10,192.168.254.1,192.168.142.1,172.25.16.1
```

- `id`는 32자 hex, `k`는 base64url 32바이트, `t`는 base64url 16바이트, `p=47823`, `h`는 IP 목록. §5.1 형식과 같다.
- 재시작 후 `t`만 바뀌고 `id`와 포트는 유지됐다.

### ② QR 스캔 → 페어링

1. 폰 첫 화면은 A1 빈 상태였다. `PC와 연결하세요`, `PC에서 FolderDownload를 실행한 뒤 QR을 스캔하세요`, `[QR 스캔]` (`a_initial2.png`). Windows에는 이미 `Xiaomi 2412DPC0AG` 신뢰 기기 카드가 있었다.
2. 연결을 끊은 뒤 A2를 열었다. 카메라, 정사각 가이드, `PC 화면의 QR을 맞춰주세요` (`a2_scanner.png`).
3. `NEED_USER.txt`로 QR을 비춰 달라고 요청했다. 폴링 (`scan_poll.log`):
   - 17:55:15 A2
   - 17:55:23 A2
   - 17:55:30 A4
4. A2가 아직 보이던 시각부터 A4까지 7초 이하다. 10초 조건 안이다.
5. A4 상단: `DESKTOP-EXAMPLE`, `연결됨` (`a_timed_transition.png`).
6. Windows 상단은 직후 캡처에서는 `대기 중`이었고, 약 40초 뒤 `연결됨: Xiaomi 2412DPC0AG`와 신뢰 기기 카드 `Xiaomi 2412DPC0AG 연결됨`이 보였다 (`w1_recheck2.png`). 문구 자체는 조건과 같다. 반영이 늦었다는 점은 관찰 사항에 적는다.

### ③ Windows 폴더 선택

1. 실행 직후 보낼 폴더는 이미 `검증용폴더`였다. 빈 상태의 `[폴더 선택]`은 보이지 않고 `[변경]`이었다.
2. `[변경]`으로 `보낼 폴더 선택` 창을 열었다. 주소는 `...\source_sample\검증용폴더`, 목록에 `깊은`, `문서`, `빈폴더`, `사진` (`w_folder_picker.png`).
3. 한 단계 위로 가서 `source_sample`을 `[폴더 선택]`했다.
   - Windows: `REPO_ROOT_verify\source_sample\`, `파일 6개 · 21.4 MB · 폴더 10개` (`w1_after_pick_sourcesample.png`)
   - A4 PC 폴더 카드: `source_sample`, `파일 6개 · 21.4 MB` (`a4_after_sourcesample.png`)
4. 다시 선택 창에서 경로를 `...\검증용폴더`로 넣고 `[폴더 선택]`했다.
   - Windows: `...\검증용폴더\`, `파일 6개 · 21.4 MB · 폴더 9개` (`w1_reselected_verifyfolder.png`)
   - A4: `검증용폴더`, `파일 6개 · 21.4 MB` (`a4_after_reselect_ui.txt`)

이름과 파일 수·용량이 양쪽에서 같이 바뀌었다. A4 카드에는 폴더 개수가 없다. 디자인 A4 예시에도 폴더 개수는 없다.

### ④ Android 저장 폴더 선택

1. 연결 직후 저장 위치는 기억된 `내장 저장공간/Download/FD_verify`였고, 여유 공간은 `-`였다. 폰 저장소에는 그 폴더가 없었다.
2. `[변경]`으로 시스템 문서 선택 창(SAF)이 열렸다. 저장소 루트는 `이 폴더를 사용할 수 없음` (`a_saf.png`).
3. Download로 들어가 `새 폴더`로 `FD_verify`를 만들고 (`a_saf_typed2.png`) `[이 폴더 사용]` → `허용`을 눌렀다 (`a_saf_fdverify.png`, `a4_after_saf.png`).
4. 그 사이 연결이 끊겨 A4를 바로 보지 못했다. QR로 다시 연결한 뒤 A4에 다음이 보였다 (`a_rescan_result.png`).
   - 라벨: `내장 저장공간/Download/FD_verify`
   - 저장 경로: `내장 저장공간/Download/FD_verify/검증용폴더`
   - 여유 공간: `327.5 GB`

### ⑤ 전체 구조 복사

1. Windows에서 `검증용폴더`가 선택된 상태로 A4 `[가져오기]`를 눌렀다.
2. 결과 화면: `가져오기 완료`, 성공 6, 건너뜀 0, 실패 0, 총 용량 21.4 MB, 소요 시간 5초 (`xfer_phone_1.png`). Windows도 `전송 완료 / 성공 6 · 건너뜀 0 · 실패 0` (`xfer_win_1.png`).
3. PC 상대경로·크기·SHA-256은 `source_manifest.txt`. 폰 목록은 `phone_find.txt`, 해시는 `phone_hashes.txt`.

| 상대경로 | 크기 | SHA-256 | 폰 |
|---|---:|---|---|
| `깊은/` `깊은/a/` `깊은/a/b/` `깊은/a/b/c/` | 폴더 | — | 있음 |
| `깊은/a/b/c/deep.txt` | 6 | `5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03` | 일치 |
| `문서/` | 폴더 | — | 있음 |
| `문서/한글 이름 파일.txt` | 31 | `e3bf4261d69a7e900a231f81fcde20d7be6b694d29411793aff20d4dd28e01b1` | 일치 |
| `빈파일.txt` | 0 | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` | 일치 |
| `빈폴더/` | 빈 폴더 | — | 있음 |
| `사진/` `사진/2026/` `사진/2026/여름/` | 폴더 | — | 있음 |
| `사진/2026/여름/정확히_256KB.bin` | 262144 | `f85b11a1038cb6eac44a4945da46845f2ba446cd9182e3439420c15e3daaa565` | 일치 |
| `사진/2026/큰파일_20MB.bin` | 20971520 | `3b80ea7c020f6126f8dabf64f8c6316b45ad66d65e4d66f95ff77237cb5a68d9` | 일치 |
| `사진/random.jpg` | 1234567 | `66a8805267316e0102ab437f2999202ef5aaaa7d15166542da73d48abb85c6ae` | 일치 |

저장 위치는 `/sdcard/Download/FD_verify/검증용폴더/`. 추가 파일은 없었다.

이 전송은 첫 UI 덤프 전에 끝나 진행률 화면은 못 잡았다. 진행률은 ⑥에서 따로 봤다.

### ⑥ 진행률과 끊김 오류

진행률을 보기 위해 `large_sample`(180MB, 이후 120MB·80MB 추가)을 보냈다. 샘플 폴더 자체는 바꾸지 않았다.

**진행률**

- A5 `prog_phone_1.png` (18:14): `전송 중`, `0/1 파일 · 79.3 MB/180.0 MB`, `44%`, `big.bin · 6.8 MB/s · 15초 남음`, 경고 `전송 중에는 앱을 닫거나 다른 앱으로 전환하지 마세요`.
- W1 `prog_win_1.png`: 상단 `전송 중`, `0/1 파일 · 87.8 MB/180.0 MB`, `49%`, `big.bin · 6.7 MB/s · 14초 남음`.
- A5를 0.43초 간격으로 두 장 (`killprep_phone_a.png`, `killprep_phone_b.png`, 18:19:42.515–42.943):
  - `2/3 파일 · 310.0 MB/380.0 MB`, `82%`, `3.3 MB/s`, `21초 남음`
  - `2/3 파일 · 313.5 MB/380.0 MB`, `83%`, `4.4 MB/s`, `16초 남음`
- W1을 0.47초 간격으로 두 장 (`killprep_win_1.png`, `killprep_win_2.png`):
  - `1/3 파일 · 180.0 MB/380.0 MB`, `47%`, 속도 `계산 중…`
  - `2/3 파일 · 300.8 MB/380.0 MB`, `79%`, `big3.bin · 계산 중…`
- 같은 전송의 다음 프레임에서 Windows 속도는 `1.1 MB/s`로 바뀌어 있었다 (`killprep_win_5.png`).

%, 파일 수, 바이트, 속도가 양쪽에 보였고, 바뀌는 값은 1초 안에 갱신됐다. 측정 전 속도는 `계산 중…`이었다.

**Windows 앱 종료**

1. 전송 중 화면을 확인했다. A5 `1/4 파일 · 180.0 MB/470.0 MB`, `38%` (`a5_before_kill.png`, 캡처 18:22:09.693).
2. 18:22:09.755에 Windows 앱을 강제 종료했다.
3. 직후 첫 폴링(종료 후 1초 이내)에 A6이 보였다 (`a6_connlost.png`, `connlost2_last.txt`).
   - 제목 `전송이 중단되었습니다`
   - 문구 `연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요.`
   - 오류 코드 이름은 없었다.
4. `/sdcard/Download` 아래에서 `.fdtmp-*` 와 `*fdtmp*` 를 찾았다. 없었다. `large_sample`에는 이미 끝난 `big.bin`, `big2.bin`, `big3.bin`만 있고, 끊긴 `big4.bin`은 남지 않았다.

**폰 WiFi 끄기**

1. 다시 연결한 뒤 전송을 시작했다. A5는 `전송 중`, `38%` (`a5_before_wifi_off.png`). Windows도 `전송 중`, `38%` (`wifi_off_win_00.png`).
2. 18:27:19.694에 `svc wifi disable` (`settings get global wifi_on` = 0).
3. Windows를 약 0.9초 간격으로 찍었다.
   - `wifi_off_win_16.png` (+약 14.3초): 아직 `전송 중`, 배너 없음.
   - `wifi_off_win_17.png` (WiFi를 끈 뒤 약 15.1초): 상단과 전송 카드에 `연결이 끊어졌습니다. 같은 WiFi에 있는지 확인한 뒤 다시 연결하세요.` 상태 `대기 중`, 전송 카드 `연결 끊김`. 오류 코드 이름은 없었다.
4. 허용 한도(15초+1초) 안이다.
5. 18:27:37에 `svc wifi enable`. 이후 WiFi는 HOME_WIFI_5G, 192.168.1.100으로 다시 붙었다.

### ⑦ 다른 네트워크 실패 메시지

1. 폰이 결과 화면에 있는 상태에서 18:28:27.701에 WiFi를 껐다. `wifi_on=0`.
2. 18:28:29.059에 `[다시 시도]`를 눌렀다.
3. 약 1초 뒤 A3에 다음이 보였다 (`a3_net7.png`, `net7_last.txt`). 상태 표시줄의 WiFi 아이콘은 꺼져 있었다.
   - `휴대폰이 WiFi에 연결되어 있지 않습니다. PC와 같은 WiFi에 연결한 뒤 다시 시도하세요.`
   - 버튼 `[QR 다시 스캔]` `[다시 시도]`
   - 오류 코드 이름은 없었다.
4. 18:28:33에 WiFi를 다시 켰다. `wifi_on=1`, HOME_WIFI_5G 연결 확인.

조건의 “약 5초 뒤”보다 빨리 나왔다. WiFi가 없는 경우는 타임아웃을 기다리지 않고 바로 문구를 보여 준 것으로 보였고, 문구 자체는 NET_NO_WIFI 사용자 문구와 같다.

## 실패·미확인

없다. ①~⑦ 모두 화면에서 통과 조건을 확인했다.

## 관찰 사항 (필수 통과 외)

- 첫 실행 화면에 방화벽 안내 배너는 없었다. Windows 방화벽 허용 창도 뜨지 않았다. 신뢰 기기와 보낼 폴더가 이미 채워져 있었다.
- 연결 전이 아닐 때 신뢰 기기 카드는 `Xiaomi 2412DPC0AG`만 있고 `연결됨` 글자는 없다. 연결되면 `Xiaomi 2412DPC0AG 연결됨`이 된다.
- QR 인식 후 폰은 곧 `연결됨`이 됐지만, Windows 상단이 `연결됨: …`으로 바뀌기까지 한 번은 약 40초 걸렸다.
- 기억된 저장 위치의 여유 공간은 `-`였다. SAF로 다시 고른 뒤에야 `327.5 GB`가 나왔다. 그때 폰 저장소에는 `Download/FD_verify`가 없었다.
- 폴더·저장 위치가 이미 있으면 버튼은 `[폴더 선택]` `[저장 위치 선택]`이 아니라 `[변경]`이다.
- A4 PC 폴더 카드는 `파일 n개 · x.x MB`만 보여주고 폴더 개수는 빠진다. Windows는 `폴더 n개`까지 보여 준다.
- 뒤로 가기를 누르면 `연결 끊기` / `PC와 연결을 끊을까요?` / `[취소]` `[끊기]`가 뜬다.
- 연결이 SAF 조작 중에 끊겼을 때 Windows는 오류 배너 없이 `대기 중`으로 돌아갔다. 전송 중 끊김과는 달랐다.
- 저장된 기기로 `[다시 시도]`만 했을 때, 한 번은 `PC에 연결할 수 없습니다. PC 앱이 실행 중인지, Windows 방화벽에서 '개인 네트워크'가 허용되어 있는지 확인하세요. 공유기의 AP 격리(게스트 WiFi)도 원인일 수 있습니다.`가 나왔다. 같은 상태에서 QR 스캔은 연결됐다 (`a_retry_result.png`).
- 전송 중 파일 수는 그 파일이 끝나기 전에는 `0/1`, `1/3`처럼 완료 건수만 올라간다. 바이트와 %는 그 사이 올라간다.
- 용량·속도 표기는 1024 기준 소수 1자리였다. 예: `21.4 MB`, `6.8 MB/s`, `1.1 MB/s`.
- QR의 `h`에는 안내된 유선 IP 외에 `192.168.254.1`, `192.168.142.1`, `172.25.16.1`이 들어 있었다. 화면에 보이는 주소는 `192.168.0.10:47823` 하나다.
- 검증 중 한글 키보드 때문에 폰 `Download` 아래에 `로_ㅍㄷ갸료` 폴더가 하나 생겼다. 앱이 만든 전송 결과가 아니다. Gboard 자판이 영어로 남아 있을 수 있다.

## 요약

통과 7 / 실패 0 / 미확인 0
