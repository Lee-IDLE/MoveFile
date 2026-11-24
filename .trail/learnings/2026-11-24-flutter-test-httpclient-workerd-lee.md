---
title: "중계 테스트는 flutter_test의 HttpClient 가짜와 workerd 버전에 걸린다"
author: Lee-IDLE
date: 2026-11-24
branch: feat/phase2-relay
cost: { minutes: 9, tokens: 51601 }
id: l-13104e7b
scope: repo
status: active
src: agent
touches:
  - packages/fd_core/lib/src/session/secure_session.dart
  - app/windows/CMakeLists.txt
---

## Decided
- `@cloudflare/vitest-pool-workers` 0.23.0은 `@cloudflare/vitest-plugin`으로 이름이 바뀐 과도기 버전이라 `./config`(defineWorkersConfig)가 없다. `vitest.config.ts`는 `cloudflareTest()` 플러그인 + `vitest/config`로 쓰고 `singleWorker` 대신 `maxWorkers:1`, `isolate:false`를 준다.
- 0.23.0이 묶는 miniflare/workerd는 호환 날짜 2026-08-22까지만 지원한다. `package.json`의 `overrides.workerd`를 1.20261117.1로 고정해야 `compatibility_date = "2026-11-01"`이 실행된다. wrangler.toml은 사양 그대로 둘 수 있다.
- flutter_test 아래에서 relay 클라이언트를 실제 소켓으로 시험하려면 `TestWidgetsFlutterBinding.ensureInitialized()` 전에 진짜 `HttpClient`를 만들어 두고 `connectRelay(httpClientFactory: () => 그 클라이언트)`로 주입한다. 바인딩이 설치한 HttpOverrides 때문에 테스트 중 만든 HttpClient는 모든 요청에 400을 돌려준다. 실패 경로에서 `connectRelay`가 클라이언트를 닫으므로 테스트마다 다른 클라이언트를 쓴다.

## Tried and ruled out
- flutter_test 안에서 `HttpOverrides.runZoned`로 진짜 클라이언트를 만들기: `HttpClient()`가 다시 오버라이드를 타서 재귀한다. 바인딩 전에 만든 인스턴스를 재사용하는 것만 된다.
- `connectRelay`를 가짜 `RelayTransport`로 대체하기: 생성자가 private이라 하위 클래스/구현이 불가능하다. 가짜 중계 서버(HttpServer+WebSocketTransformer)를 방 ID별로 두는 편이 낫다.

## Watch out
- `SecureSession.messages`는 broadcast 스트림이라 핸드셰이크 직후 첫 리스너가 붙기 전에 도착한 `auth`가 사라진다. 첫 `messages` 접근 때 마이크로태스크로 대기분을 흘려보내야 한다. `RelayTransport.events`의 `peer_joined`도 같은 경쟁이 있어 같은 방식으로 버퍼링했다.
- 한국어 Windows 코드 페이지(949)에서 connectivity_plus의 UTF-8 C++ 소스가 C4819 경고를 내고 `/WX`가 빌드를 실패시킨다. `APPLY_STANDARD_SETTINGS`에 `/utf-8`을 넣어야 한다.

## In the code:
- `relay/vitest.config.ts`, `relay/package.json`(overrides), `relay/README.md`
- `app/test/devin_relay_flow_test.dart`, `app/test/devin_relay_hub_test.dart`, `app/test/devin_relay_windows_test.dart`
- `packages/fd_core/lib/src/session/secure_session.dart`, `packages/fd_core/lib/src/transport/relay_transport.dart`
- `app/windows/CMakeLists.txt`
