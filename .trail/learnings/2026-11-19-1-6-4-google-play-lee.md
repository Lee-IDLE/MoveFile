---
title: 1차 보강은 ⑥ 실패와 미확인 4개를 남긴 채 멈추고 Google Play 출시로 넘어갔다
author: Lee-IDLE
date: 2026-11-19
branch: feat/phase1-lan
cost: { minutes: 9, tokens: 151464 }
id: l-4dc33376
scope: repo
status: active
src: agent
touches:
  - app/lib/common/screens/error_screen.dart
---

## Decided
검증 5회차(통과 8 / 실패 1 / 미확인 4) 뒤 사용자가 보강 반복을 멈추고 Google Play 출시 준비로 넘어가기로 했다. 남은 항목은 결과서 §7에 적어 두었다. 다시 손대면 보완 6차는 ⑥(폰 WiFi를 끈 뒤 W1 끊김 배너가 16.25초, 허용 16초)만 고친다.

## Tried and ruled out
- 블라인드 검증에서 Android 클립보드 읽기: 이 폰(HyperOS, Android 16)에서는 adb `cmd clipboard`와 `dumpsys clipboard`로 읽히지 않았다. 메모 앱에 붙여넣는 방법은 기존 메모에 개인 정보가 보여 검증 담당이 중단했다. 그래서 ⑧의 Android 클립보드 일치는 테스트(TC-86)를 근거로 삼거나 사람이 직접 확인해야 한다.

## Watch out
- ⑧⑨⑩이 미확인인 것은 Android E1 보고서 줄이 카드 너비에서 잘리고 가로로 밀어도 더 보이지 않아서다. 기능 결함이 아니라 화면 표시 문제다.
- ②는 검증 담당이 QR 요청 뒤에 폴링을 시작해 시간을 재지 못한 것이다. 다음 검증에서는 사람에게 요청하기 전에 측정을 시작하게 지시한다.

In the code: docs/FolderDownload_결과서.md §7, docs/FolderDownload_검증_결과서_5회차.md, app/lib/common/screens/error_screen.dart (보고서 SelectableText를 가로 SingleChildScrollView로 감쌈)
