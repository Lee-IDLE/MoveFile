---
title: "새 엔진 기능은 기존 테스트 가짜가 implements하는 인터페이스가 아니라 별도 인터페이스로 둔다"
author: Lee-IDLE
date: 2026-11-20
branch: feat/release-send-both-ways
cost: { minutes: 1, tokens: 1912 }
id: l-d996f368
scope: repo
status: active
src: agent
touches:
  - packages/fd_core/lib/src/transfer/file_source.dart
  - app/test/tc_saf_test.dart
---

## Decided
New engine capabilities that existing tests fake with `implements` go into separate interfaces instead of the existing ones, so those fakes keep compiling unchanged.

In the code: packages/fd_core/lib/src/transfer/file_source.dart has `KindedSource` + `kindOf()` (a plain FileSource is a folder share); dest_store.dart has `BaseRootStore` for `useBaseAsRoot()`. LocalFileSource/LocalFilesSource/LocalDirDestStore/SafDestStore implement them. The app/test/tc_* fakes implement FileSource/DestStore directly and must not be edited.

## Watch out
SAF leftover-temp cleanup is now limited to files matching `^\.fdtmp-\d+-[0-9a-f]{6}$` (§17.11-11). app/test/tc_saf_test.dart TC-31 still expects the old broad `.fdtmp-stale` deletion, so it fails until the test owner updates the mock name to a real temp pattern.
