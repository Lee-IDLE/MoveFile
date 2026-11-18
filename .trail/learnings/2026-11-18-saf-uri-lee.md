---
title: SAF 문서 URI 판별과 라우트 교체 범위는 화면·경로가 어긋나는 원인이 된다
author: Lee-IDLE
date: 2026-11-18
branch: feat/phase1-lan
cost: { minutes: 50, tokens: 432064 }
id: l-0ffaf08b
scope: repo
status: active
src: agent
touches:
  - app/android/app/src/main/kotlin/com/folderdownload/app/MainActivity.kt
  - tool/check_android_activity.py
  - tool/test_all.sh
  - ".l-stack/devin_fix2_prompt.md"
---

## Decided
- `DocumentsContract.isTreeUri`는 트리에서 만든 문서 URI(`…/tree/<treeId>/document/<docId>`)에도 true다. 그래서 트리 URI를 문서 URI로 바꾸는 헬퍼는 세그먼트가 정확히 2개(`tree/<treeId>`)일 때만 변환해야 한다. 문서 URI를 변환하면 트리 루트로 되돌아가 모든 하위 경로 쓰기가 루트에 평탄화된다(2회차 검증 ⑤의 원인).
- `Navigator.pushReplacement`는 호출한 화면의 라우트가 아니라 그 내비게이터의 **최상단** 라우트를 교체한다. 위에 다른 화면이 덮일 수 있는 자동 내비게이션에는 `ModalRoute.of(context)?.isCurrent` 가드를 둔다(A6 결과 화면이 저절로 사라지던 경로).

## Tried and ruled out
- `_closeWith`에서 transport close를 아예 기다리지 않기: 죽은 피어에서 CONN_LOST는 빨라지지만, 서버가 보낸 error 프레임이 클라이언트에 닿기 전에 closed가 완료되어 TC-04(만료 토큰 → AUTH_TOKEN_INVALID)가 실패한다. 대신 close에 300ms 상한을 두고 기다린다.

## Watch out
- `DocumentsContract.PATH_TREE`는 이 SDK의 공개 스텁에 없어 Kotlin 컴파일이 실패한다. 문자열 "tree"를 쓴다.

In the code:
- `app/android/app/src/main/kotlin/com/folderdownload/app/SafPlugin.kt` asDocumentUri
- `app/lib/android/screens/ready_screen.dart` _onChanged
- `packages/fd_core/lib/src/session/secure_session.dart` _closeWith
