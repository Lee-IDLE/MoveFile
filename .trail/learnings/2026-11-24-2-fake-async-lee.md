---
title: "2차 중계 테스트 실패 대부분은 테스트 쪽 결함이다(fake-async 멈춤, 풀의 리스너 유실)"
author: Lee-IDLE
date: 2026-11-24
branch: feat/phase2-relay
id: l-407d99a7
scope: repo
status: active
src: agent
touches:
  - app/lib/android/client_controller.dart
  - app/lib/windows/main_screen.dart
  - app/lib/windows/server_controller.dart
  - app/windows/runner/flutter_window.cpp
  - app/windows/runner/flutter_window.h
  - packages/fd_core/lib/src/transport/relay_transport.dart
---

## Decided
남은 FAIL은 제품 결함이 아니라 테스트 결함으로 판정하고 제품 코드는 사양 문구대로만 고쳤다(TC-240 HttpException→NET_NO_INTERNET, TC-222 PAIR_TIMEOUT 보존, TC-223/224 승인 상태는 주입과 무관하게 세운다, TC-243 전체 타이머 결과를 늦은 LAN 시도가 덮어쓰지 않게, RelayTransport.close(1006) 예외, §18.5.4-2 fd/window alert).

## Tried and ruled out
- app/test/tc_relay_test.dart의 testWidgets를 고치는 안: 규칙상 테스트를 건드릴 수 없어 원인만 보고서에 적었다.
- relay/src/room.ts를 고치는 안: 프로브로 전달·1MiB/1009·4101/4102·close 전파·hibernation 뒤 동작이 모두 정상임을 확인해 고칠 것이 없었다.

## Watch out
- flutter_test의 testWidgets 본문은 fake-async 존이다. tester.runAsync 밖에서 시작한 실제 I/O(Directory.systemTemp.createTemp, ServerSocket.bind, FakeRelay.start)의 future는 영원히 완료되지 않는다. 이 파일의 testWidgets 14개가 전부 _temp()를 불러 20초~10분씩 멈춘다. 최소 재현: testWidgets에서 await ServerSocket.bind만 하면 bind가 안 된다.
- @cloudflare/vitest-pool-workers는 워커→테스트 메시지를 도착 즉시 dispatch한다. 그 순간 message 리스너가 없으면 메시지는 사라진다. TC-263/264/266/267/269는 게스트를 연 뒤에야 호스트의 peer_joined 리스너를 달아서 실패한다(TC-262는 먼저 달아서 통과). 바이너리는 Blob으로 오므로 ArrayBuffer 캐스팅 단언은 성립하지 않는다.
- 리셋된 TCP는 SocketException이 아니라 HttpException("Connection closed before full header was received")로 온다.
- 같은 방에 두 번째 게스트가 들어오면 DO가 옛 게스트 4101·호스트 4102로 닫고, 그 세션 종료로 토큰이 교체되어 inSession pair 링크가 재접속 없이 사라진다. 그래서 "두 번째 pair가 AUTH_TOKEN_INVALID"는 중계에서 도달 불가능하다(TC-224, 사양 내부 모순).

In the code:
- packages/fd_core/lib/src/transport/relay_transport.dart:227 (HttpException), :137 (예약 close code)
- app/lib/android/client_controller.dart:360 (전체 타이머 가드), :512 (_relayPreAuthError)
- app/lib/windows/server_controller.dart:588 (_approval)
- app/lib/windows/main_screen.dart:27, app/windows/runner/flutter_window.cpp:34 (fd/window alert)
