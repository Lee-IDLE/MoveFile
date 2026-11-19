---
title: "보완 6차는 폰 WiFi 끊김 감지 시간(⑥)만 고치고 Android 오류 보기 보고서 잘림은 그대로 둔다"
author: Lee-IDLE
date: 2026-11-19
branch: feat/phase1-lan
cost: { minutes: 17, tokens: 207585 }
id: l-a24f6d1d
scope: repo
status: active
src: agent
touches:
  - app/android/app/build.gradle.kts
  - app/android/app/src/main/kotlin/com/folderdownload/app/CrashRecorder.kt
  - app/android/app/src/main/kotlin/com/folderdownload/app/MainActivity.kt
  - app/android/app/src/main/kotlin/com/folderdownload/app/SafPlugin.kt
  - app/lib/android/client_controller.dart
  - app/lib/android/connector.dart
  - app/lib/android/saf_channel.dart
  - app/lib/android/saf_dest_store.dart
  - app/lib/android/screens/connecting_screen.dart
  - app/lib/android/screens/home_screen.dart
---

## Decided
검증 5회차 뒤 사용자가 보완 6차 범위를 ⑥ 하나로 정했다. 폰 WiFi를 끈 뒤 W1에 CONN_LOST 배너가 15초(+1초 허용) 안에 여유 있게 떠야 한다. 5회차 측정값은 16.25초였고, 4회차에는 35초였다.

## Tried and ruled out
- ⑥과 Android E1 보고서 줄바꿈을 같이 고치는 안: 사용자가 고르지 않았다. ⑧⑨⑩은 Android E1 보고서가 오른쪽에서 잘리고 폰 클립보드를 읽을 수 없어 미확인으로 남는다. Windows 쪽 E1·복사·가림은 화면에서 확인됐다.

## Watch out
- 다음 검증에서 ⑧⑨⑩이 Android 보고서 잘림 때문에 또 미확인이 되어도 새 실패로 보지 않는다. 이미 알고 둔 상태다.
- ②가 미확인인 이유는 검증 담당이 QR 스캔 전에 시각 측정을 시작하지 않았기 때문이다. 앱 결함이 아니다.

In the code: 검증 결과 docs/FolderDownload_검증_결과서_5회차.md (⑥ 상세: wifi6b_w1_28/29 캡처, +15.70s 배너 없음, +16.25s 배너 있음).
