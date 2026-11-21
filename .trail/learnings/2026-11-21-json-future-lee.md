---
title: "같은 JSON 저장소에 대한 쓰기는 호출 순서대로 하나씩 하고, 줄 세우는 Future를 미리 만들어 들고 있지 않는다"
author: Lee-IDLE
date: 2026-11-21
branch: feat/release-send-both-ways
cost: { minutes: 9, tokens: 26917 }
id: l-57da33b2
scope: repo
status: active
src: agent
touches:
  - app/lib/common/json_store.dart
  - app/test/tc_json_store_test.dart
  - app/test/tc_server_test.dart
---

## Decided
저장소 하나에 대한 쓰기는 직렬화한다. 임시 파일 이름이 하나뿐이라 겹치면 먼저 끝난 쪽이 rename한 뒤 나중 쪽 rename이 ENOENT로 실패한다. 진행 중인 쓰기가 있을 때만 그 뒤에 줄을 서고, 없으면 예전처럼 바로 쓴다. 내용은 호출 시점에 jsonEncode로 굳혀 둔다.

## Tried and ruled out
필드에 `Future<void> _last = Future.value()`를 두고 매번 `.then`으로 잇는 방식: 위젯 테스트 5개가 멈췄다. 컨트롤러를 가짜 시계 Zone에서 만들면 그 Future가 그 Zone에 묶여서, `tester.runAsync`(실시간)에서 부른 쓰기의 마이크로태스크가 가짜 Zone에 예약되어 pump 전까지 안 돈다.

## Watch out
페어링 직후 `trusted.upsert`와 `revokeDevice`가 겹치는 경로라 실제 앱에서도 날 수 있는 결함이었다. CI가 느려서 드러났을 뿐이다. 로컬에서는 겹친 쓰기 20개를 await 없이 호출하면 바로 재현된다.

In the code: app/lib/common/json_store.dart `write`/`_writeNow`, app/test/tc_json_store_test.dart의 겹친 쓰기 테스트, app/test/tc_server_test.dart TC-18.
