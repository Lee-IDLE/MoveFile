---
title: SAF 소스에는 로컬 경로가 없으므로 Sender가 absPath를 요구하면 모든 파일이 즉시 실패한다
author: Lee-IDLE
date: 2026-11-20
branch: feat/release-send-both-ways
cost: { minutes: 86, tokens: 843544 }
id: l-a31fdc18
scope: repo
status: active
src: agent
touches:
  - app/lib/android/client_controller.dart
  - app/lib/android/screens/ready_screen.dart
  - app/test/devin_tc155_test.dart
  - app/test/tc_release_test.dart
  - packages/fd_core/lib/src/transfer/sender.dart
  - packages/fd_core/test/support/release_rig.dart
  - packages/fd_core/test/tc_release_test.dart
  - tool/__pycache__/check_saf_parent.cpython-311.pyc
---

## Decided
- `Sender._handleFile`의 조기 크기 검사는 `entry.absPath`가 있을 때만 한다. SAF 소스(`SafTreeSource`/`SafFilesSource`)의 매니페스트 엔트리에는 경로가 없고 바이트는 `openRead(id)`로 채널에서 오므로, 경로를 요구하면 `file_req` 즉시 `FILE_READ_FAILED`가 나가고 소스는 한 번도 호출되지 않는다. 크기 불일치는 스트리밍 뒤 `sent != entry.s`가 `FILE_CHANGED`로 낸다.
- 소스 읽기 실패는 `file_error` 전에 WARN `file_read_fail{i, cls, msg}`로 남긴다. 이 실패는 예외가 아니라 분기 반환이라 logcat에도 앱 로그에도 흔적이 없었다.
- Kotlin `runReadIo`는 `FILE_READ_FAILED` 메시지에 자바 예외 클래스 이름을 붙인다(`SecurityException`인지 `IOException`인지 로그만으로 구분).

## Tried and ruled out
- "SAF 권한이 선택기 왕복에서 사라졌다" 가설: 선택기 복귀 직후 `share_scanned`가 4개/20 MB로 성공했으므로 그 시점 grant는 살아 있었다. 실패는 그보다 앞선 분기 반환이었다.

## Watch out
- `app/test/tc_release_test.dart`의 `_WithAbsPathSource`가 SAF 소스에 임시 로컬 경로를 붙여 이 실패를 우회하고 있었다. SAF 경로를 검증하는 테스트는 absPath를 붙이지 말 것(자체 점검: `packages/fd_core/test/devin_saf_send_test.dart`).

In the code:
- `packages/fd_core/lib/src/transfer/sender.dart` _handleFile / _logReadFail
- `app/android/app/src/main/kotlin/com/folderdownload/app/SafPlugin.kt` runReadIo
- `packages/fd_core/test/devin_saf_send_test.dart`
