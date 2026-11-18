---
title: "진행률 마지막 값은 다음 500ms 슬롯에 맞춰 보내고, 위젯 테스트의 파일 저장은 runAsync로 진행시켜야 한다"
author: Lee-IDLE
date: 2026-11-18
branch: feat/phase1-lan
cost: { minutes: 7, tokens: 13718 }
id: l-c010387a
scope: repo
status: active
src: agent
touches:
  - app/android/gradle/wrapper/gradle-wrapper.properties
  - ".github/dependabot.yml"
  - ".github/workflows/ci.yml"
  - ".github/workflows/release.yml"
  - ".l-stack/devin_out.log"
  - ".l-stack/devin_prompt.md"
  - ".l-stack/devin_session.md"
  - app/android/app/build.gradle.kts
  - ".grok/config.toml"
  - ".grok/skills/trail/SKILL.md"
---

## Decided
- 수신 측 progress 메시지는 250ms UI 타이머와 분리한 500ms 전용 타이머가 보낸다. 전송이 끝나면 그 타이머를 끄고 "마지막 전송 + progressInterval"까지 기다린 뒤 총계를 담은 progress를 보낸 다음 transfer_end를 보낸다. 완료 즉시 총계를 보내면 직전 주기 메시지와의 간격이 300ms보다 짧아져 TC-51의 500±200ms 간격 단언이 깨진다. 대가는 transfer_end가 최대 500ms 늦어지는 것.

## Watch out
- flutter_test는 가짜 시계에서 돌아 실제 파일 I/O 완료 콜백이 진행되지 않는다. 위젯 테스트에서 settings.save() 같은 저장을 검증할 때는 runAsync(지연)와 pump를 번갈아 돌려 각 await 단계를 진행시킨 뒤 load()로 읽어야 한다. 그냥 runAsync(load)만 하면 아직 안 써진 파일을 읽어 이전 값이 나온다.

## Tried and ruled out
- 완료 즉시 progress를 한 번 더 보내는 방식: 마지막 간격이 169ms로 나와 TC-51 간격 단언 실패.
- progress 게이트(마지막 전송 후 500ms 이상일 때만 전송) 방식: 틱이 임계값 직전에 오면 간격이 746ms까지 벌어짐.

In the code: packages/fd_core/lib/src/transfer/receiver.dart (_sendProgress, _flushProgress), app/test/tc_widgets_test.dart (TC-72)
