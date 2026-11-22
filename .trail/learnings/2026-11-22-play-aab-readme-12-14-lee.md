---
title: Play 출시는 AAB·업로드 키·공개 README가 먼저 필요하고 개인 계정은 비공개 테스트 12명 14일이 걸린다
author: Lee-IDLE
date: 2026-11-22
branch: feat/release-send-both-ways
cost: { minutes: 1, tokens: 1865 }
id: l-be42fd27
scope: repo
status: active
src: agent
touches:
  - README.md
  - docs/verify_kit/VERIFY_PROMPT.md
---

## Decided
- Google Play 등록을 시작하며 현재 상태를 점검했다. 업로드 키가 없고, 릴리스 워크플로는 APK만 만들며, 개인정보처리방침이 없다. 이 셋을 먼저 채우기로 했다.
- 개인 개발자 계정이면 프로덕션 전에 비공개 테스트(테스터 12명 이상, 14일 연속 옵트인)를 거쳐야 한다. 일정의 병목이라 가장 먼저 시작한다. 요건은 바뀔 수 있어 콘솔 안내를 우선한다.
- 병합 대상은 main이 아니라 기본 브랜치 feat/phase1-lan이다. 작업 브랜치는 그 위에 14커밋 앞서 있어 fast-forward로 합쳐진다.
- README.md를 새로 만들어 개발자 경험 양식에 낼 링크로 쓴다.

## Tried and ruled out
- 유료 테스터 대행: 형식만 채운 참여라 프로덕션 신청 반려나 계정 평가 불리 가능성이 있어 쓰지 않는다.

## Watch out
- 저장소가 private이라 README 링크를 Play Console 양식에 넣어도 구글이 열 수 없다. public 전환 전에 `.l-stack/` 로그 등 노출하고 싶지 않은 내용을 확인한다.
- `.l-stack/`의 로그 125개와 `bash.exe.stackdump`는 일부러 커밋하지 않았다.
In the code: app/android/app/build.gradle.kts는 key.properties가 없으면 debug 키로 서명한다. .github/workflows/release.yml은 `flutter build apk`만 실행하므로 AAB 단계(`flutter build appbundle --release`)를 추가해야 한다. 업로드마다 app/pubspec.yaml의 `+N`(versionCode)을 올린다.
