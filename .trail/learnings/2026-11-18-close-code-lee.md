---
title: "재연결 실패는 연결 중 close code 유실과 상태 알림 순서에서 왔다"
author: Lee-IDLE
date: 2026-11-18
branch: feat/phase1-lan
cost: { minutes: 101, tokens: 1480208 }
id: l-b2419df8
scope: repo
status: active
src: agent
touches:
  - app/test/tc_saf_test.dart
  - app/test/tc_widgets_test.dart
  - packages/fd_core/test/tc_eta_test.dart
  - packages/fd_core/test/tc_watchdog_test.dart
---

## Decided
- Android 재연결은 전체 15초 예산 안에서 소켓·핸드셰이크 실패만 1초 뒤 한 번 재시도한다. 인증 거부(AUTH_*, SESSION_BUSY)는 재시도하지 않는다. 실패 단계는 로그 `connect_fail{stage}`로만 구분하고 사용자 문구는 NET_UNREACHABLE로 둔다.
- W1은 상태를 바꾼 즉시 notifyListeners()를 부른다. 신뢰 목록 파일 저장, auth_ok 전송, share_info 전송 뒤로 알림을 미루지 않는다.
- A4 여유 공간은 refreshFreeSpace()가 끝나면 항상 알린다. 0이나 실패는 "알 수 없음"으로 표시하고 `-`를 쓰지 않는다.

## Watch out
- SecureSession.messages는 broadcast 스트림이라 구독 전에 도착한 이벤트는 사라진다. 서버는 accept 직후 구독한다.
- connecting 상태에서 세션이 닫히면 _authCompleter를 close code로 완료해야 한다. 그러지 않으면 인증 대기 타임아웃이 실제 원인(4001/4003/4004)을 NET_UNREACHABLE로 덮는다.
- _handleAuth는 messages.listen 콜백에서 Future를 버리고 호출된다. 그 안의 await가 던지면 뒤따르는 알림이 조용히 사라진다.
- freeBytes는 tree에 임시 문서를 만드는 방식이라 provider에 따라 실패한다. 문서 ID의 볼륨(primary/UUID)으로 StatFs를 계산하는 대체 경로를 둔다.

In the code:
- app/lib/android/client_controller.dart (_connect, _attempt, _onClosed, refreshFreeSpace)
- app/lib/windows/server_controller.dart (_handleAuth)
- app/android/app/src/main/kotlin/com/folderdownload/app/SafPlugin.kt (freeBytes, statFsFreeBytes)
