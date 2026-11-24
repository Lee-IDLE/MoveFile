# FolderDownload relay (Cloudflare Worker + Durable Object)

End-to-end encrypted WebSocket relay for FolderDownload. The relay only forwards
frames between the two sockets in a room; it never sees plaintext, never stores
anything, and never logs (§18.3, J10).

## Requirements

- Node.js 22 or newer
- A Cloudflare account (only for deploy)

## Local run

```sh
cd relay
npm ci
npx wrangler dev --port 8787
```

Point the app at it:

```sh
flutter run --dart-define=FD_RELAY_URL=ws://127.0.0.1:8787
```

Health check: `curl http://127.0.0.1:8787/v1/health` → `ok`.

## Tests

```sh
cd relay
npx tsc --noEmit
npx vitest run --max-workers=1 --no-isolate
```

`--no-isolate` is required: Durable Object WebSockets are not isolated per file.

## Deploy (manual, by the app owner)

The repository and CI hold no Cloudflare credentials.

```sh
cd relay
npx wrangler login      # first time only
npx wrangler deploy
```

Wrangler prints the Worker URL (`https://folderdownload-relay.<account>.workers.dev`).
Put it into `app/lib/common/relay_config.dart` as `kDefaultRelayUrl` (scheme `wss`)
and commit. Until then the relay feature stays off in the app.

Free plan notes:

- Durable Objects use the SQLite backend (`new_sqlite_classes`); no storage API is
  called.
- If `[[ratelimits]]` is rejected on your plan, remove that block: `src/index.ts`
  skips the rate-limit step when the `CONNECT_LIMIT` binding is absent.
- Observability is disabled in `wrangler.toml`; diagnose with `npx wrangler tail`.
