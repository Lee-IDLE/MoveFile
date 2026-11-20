---
title: "작업 브랜치에 푸시해도 CI가 돌지 않으니 PR을 열어 CI를 확인한다"
author: Lee-IDLE
date: 2026-11-20
branch: feat/release-send-both-ways
cost: { minutes: 1, tokens: 2123 }
id: l-4ef3ef05
scope: repo
status: active
src: agent
touches:
  - docs/FolderDownload_설계서.md
  - ".l-stack/sec17.md"
  - ".l-stack/design7.md"
  - ".l-stack/patch_review1.py"
  - ".l-stack/sec17_11.md"
  - ".l-stack/patch_review2.py"
---

## Decided
CI 워크플로는 main 브랜치 푸시와 pull_request에서만 실행된다. 이 저장소의 기본 브랜치는 main이 아니라 feat/phase1-lan이라, 작업 브랜치나 기본 브랜치에 푸시만 해서는 CI가 돌지 않는다. L-Stack 5단계의 "푸시 후 CI 확인"은 작업 브랜치를 기본 브랜치로 향하는 초안 PR로 올려서 한다.

## Watch out
지금까지 CI 실행 기록은 dependabot PR뿐이다. 푸시 뒤 `gh run list`가 비어 있어도 실패가 아니라 트리거가 없는 것이다.

In the code: .github/workflows/ci.yml (on: push branches [main], pull_request), 기본 브랜치 feat/phase1-lan
