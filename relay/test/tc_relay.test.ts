import { env, SELF, evictDurableObject } from 'cloudflare:test';
import { describe, expect, it } from 'vitest';
import worker, { relayErrorResponse } from '../src/index';
import type { Env as WorkerEnv } from '../src/protocol';
import indexSource from '../src/index.ts?raw';
import roomSource from '../src/room.ts?raw';
import protocolSource from '../src/protocol.ts?raw';
import wranglerToml from '../wrangler.toml?raw';
const ROOM = 'A'.repeat(43);

// §18.3.2 CONNECT_LIMIT is 30 connects / 60 s per IP. This file and
// devin_room.test.ts share one isolate (`--no-isolate`), so each upgrade
// gets its own cf-connecting-ip. 172.16/12 does not overlap devin's 10/8
// keys. TC-268 still asserts 429 from a fake limiter, not from this key.
let nextConnectIp = 1;

function upgradeHeaders(key = 'dGhlIHNhbXBsZSBub25jZQ=='): HeadersInit {
  const ip = nextConnectIp++;
  return {
    Upgrade: 'websocket',
    Connection: 'Upgrade',
    'Sec-WebSocket-Version': '13',
    'Sec-WebSocket-Key': key,
    'cf-connecting-ip': `172.16.${(ip >> 8) & 0xff}.${ip & 0xff}`,
  };
}

type SocketBuf = {
  messages: Array<string | ArrayBuffer | Blob>;
  closes: CloseEvent[];
  msgWaiters: Array<(data: string | ArrayBuffer | Blob) => void>;
  msgRejecters: Array<(error: Error) => void>;
  closeWaiters: Array<(event: CloseEvent) => void>;
};

const buffers = new WeakMap<WebSocket, SocketBuf>();

function arm(ws: WebSocket): void {
  const buf: SocketBuf = {
    messages: [],
    closes: [],
    msgWaiters: [],
    msgRejecters: [],
    closeWaiters: [],
  };
  buffers.set(ws, buf);
  ws.addEventListener('message', (event: MessageEvent) => {
    const waiter = buf.msgWaiters.shift();
    if (waiter) {
      buf.msgRejecters.shift();
      waiter(event.data as string | ArrayBuffer | Blob);
      return;
    }
    buf.messages.push(event.data as string | ArrayBuffer | Blob);
  });
  ws.addEventListener('close', (event: CloseEvent) => {
    const closeWaiter = buf.closeWaiters.shift();
    if (closeWaiter) closeWaiter(event);
    else buf.closes.push(event);
    const rejecter = buf.msgRejecters.shift();
    buf.msgWaiters.shift();
    if (rejecter) rejecter(new Error(`closed ${event.code} before message`));
  });
}

async function openSocket(role: 'host' | 'guest', room = ROOM): Promise<WebSocket> {
  const response = await SELF.fetch(
    `https://relay.example/v1/room/${room}?role=${role}`,
    { headers: upgradeHeaders() },
  );
  expect(response.status, `${role} upgrade`).toBe(101);
  const ws = response.webSocket;
  if (!ws) throw new Error('missing webSocket');
  ws.accept();
  arm(ws);
  return ws;
}

function nextMessage(ws: WebSocket): Promise<string | ArrayBuffer | Blob> {
  const buf = buffers.get(ws);
  if (!buf) throw new Error('socket was not armed');
  const queued = buf.messages.shift();
  if (queued !== undefined) return Promise.resolve(queued);
  if (buf.closes.length > 0) {
    return Promise.reject(new Error(`closed ${buf.closes[0].code} before message`));
  }
  return new Promise((resolve, reject) => {
    buf.msgWaiters.push(resolve);
    buf.msgRejecters.push(reject);
  });
}

function nextClose(ws: WebSocket): Promise<CloseEvent> {
  const buf = buffers.get(ws);
  if (!buf) throw new Error('socket was not armed');
  const queued = buf.closes.shift();
  if (queued) return Promise.resolve(queued);
  return new Promise((resolve) => buf.closeWaiters.push(resolve));
}

async function bytesOf(data: string | ArrayBuffer | Blob): Promise<Uint8Array> {
  if (typeof data === 'string') throw new Error('expected binary');
  if (data instanceof ArrayBuffer) return new Uint8Array(data);
  if (ArrayBuffer.isView(data)) {
    const view = data as ArrayBufferView;
    return new Uint8Array(view.buffer, view.byteOffset, view.byteLength);
  }
  return new Uint8Array(await (data as Blob).arrayBuffer());
}

describe('relay worker', () => {
  it('TC-257 relayErrorResponse maps exceeded to quota and anything else to unavailable', async () => {
    const quota = relayErrorResponse(new Error('daily request limit exceeded'));
    expect(quota.status).toBe(503);
    expect(quota.headers.get('x-fd-error')).toBe('quota');
    expect(await quota.text()).toBe('');

    const limited = relayErrorResponse(new Error('limit'));
    expect(limited.status).toBe(503);
    expect(limited.headers.get('x-fd-error')).toBe('quota');
    expect(await limited.text()).toBe('');

    const down = relayErrorResponse(new Error('internal'));
    expect(down.status).toBe(503);
    expect(down.headers.get('x-fd-error')).toBe('unavailable');
    expect(await down.text()).toBe('');
    expect(down.headers.get('access-control-allow-origin')).toBeNull();
  });

  it('TC-260 health is ok and other routes are 404', async () => {
    const health = await SELF.fetch('https://relay.example/v1/health');
    expect(health.status).toBe(200);
    expect(await health.text()).toBe('ok');
    const missing = await SELF.fetch('https://relay.example/v1/nope');
    expect(missing.status).toBe(404);
    expect(await missing.text()).toBe('');
    const posted = await SELF.fetch('https://relay.example/v1/health', { method: 'POST' });
    expect(posted.status).toBe(404);
    expect(await posted.text()).toBe('');
  });

  it('TC-261 bad room id or role is 400 and a missing upgrade is 426', async () => {
    const shortId = await SELF.fetch(
      `https://relay.example/v1/room/${'A'.repeat(42)}?role=host`,
      { headers: upgradeHeaders() },
    );
    expect(shortId.status).toBe(400);
    expect(await shortId.text()).toBe('');

    const badChar = await SELF.fetch(
      `https://relay.example/v1/room/${'A'.repeat(42)}+?role=host`,
      { headers: upgradeHeaders() },
    );
    expect(badChar.status).toBe(400);

    const noRole = await SELF.fetch(`https://relay.example/v1/room/${ROOM}`, {
      headers: upgradeHeaders(),
    });
    expect(noRole.status).toBe(400);

    const admin = await SELF.fetch(`https://relay.example/v1/room/${ROOM}?role=admin`, {
      headers: upgradeHeaders(),
    });
    expect(admin.status).toBe(400);

    const noUpgrade = await SELF.fetch(`https://relay.example/v1/room/${ROOM}?role=host`);
    expect(noUpgrade.status).toBe(426);
    expect(await noUpgrade.text()).toBe('');
  });

  it('TC-262 ready and peer_joined follow join order', async () => {
    const room = 'B'.repeat(43);
    const host = await openSocket('host', room);
    const hostReady = JSON.parse(String(await nextMessage(host))) as { relay: string; peer: boolean };
    expect(hostReady).toEqual({ relay: 'ready', peer: false });
    const joined = nextMessage(host);
    const guest = await openSocket('guest', room);
    const guestReady = JSON.parse(String(await nextMessage(guest))) as { relay: string; peer: boolean };
    expect(guestReady).toEqual({ relay: 'ready', peer: true });
    expect(JSON.parse(String(await joined))).toEqual({ relay: 'peer_joined' });
    host.close(1000);
    guest.close(1000);
  });

  it('TC-263 text and binary frames are forwarded unchanged both ways', async () => {
    const room = 'C'.repeat(43);
    const host = await openSocket('host', room);
    await nextMessage(host);
    const guest = await openSocket('guest', room);
    await nextMessage(guest);
    await nextMessage(host);
    const text = '{"type":"hello","v":2}';
    const hostText = nextMessage(host);
    guest.send(text);
    expect(await hostText).toBe(text);
    const bytes = new Uint8Array([0, 1, 2, 255, 9]);
    const guestBin = nextMessage(guest);
    host.send(bytes);
    const got = await bytesOf(await guestBin);
    expect(Array.from(got)).toEqual(Array.from(bytes));
    host.close(1000);
    guest.close(1000);
  });

  it('TC-264 1 MiB is forwarded and 1 MiB+1 closes the sender with 1009', async () => {
    const room = 'D'.repeat(43);
    const host = await openSocket('host', room);
    await nextMessage(host);
    const guest = await openSocket('guest', room);
    await nextMessage(guest);
    await nextMessage(host);
    const ok = new Uint8Array(1_048_576);
    ok[0] = 7;
    ok[ok.length - 1] = 9;
    const forwarded = nextMessage(guest);
    host.send(ok);
    const got = await bytesOf(await forwarded);
    expect(got.byteLength).toBe(1_048_576);
    expect(got[0]).toBe(7);
    expect(got[got.length - 1]).toBe(9);
    const closed = nextClose(host);
    host.send(new Uint8Array(1_048_577));
    expect((await closed).code).toBe(1009);
    guest.close(1000);
  });

  it('TC-265 a message with no peer closes 4103', async () => {
    const room = 'E'.repeat(43);
    const host = await openSocket('host', room);
    await nextMessage(host);
    const closed = nextClose(host);
    host.send('ping');
    expect((await closed).code).toBe(4103);
  });

  it('TC-266 same-role replace closes 4101 and 4102 and does not chain', async () => {
    const room = 'F'.repeat(43);
    const host = await openSocket('host', room);
    await nextMessage(host);
    const guest = await openSocket('guest', room);
    await nextMessage(guest);
    await nextMessage(host);
    const oldGuestClosed = nextClose(guest);
    const hostClosed = nextClose(host);
    const replacement = await openSocket('guest', room);
    expect((await oldGuestClosed).code).toBe(4101);
    expect((await hostClosed).code).toBe(4102);
    const ready = JSON.parse(String(await nextMessage(replacement))) as {
      relay: string;
      peer: boolean;
    };
    expect(ready).toEqual({ relay: 'ready', peer: false });
    const joined = nextMessage(replacement);
    const newbie = await openSocket('host', room);
    const newbieReady = JSON.parse(String(await nextMessage(newbie))) as { peer: boolean };
    expect(newbieReady.peer).toBe(true);
    expect(JSON.parse(String(await joined))).toEqual({ relay: 'peer_joined' });
    const forwarded = nextMessage(newbie);
    replacement.send('still-alive');
    expect(await forwarded).toBe('still-alive');
    const back = nextMessage(replacement);
    newbie.send(new Uint8Array([4, 5]));
    expect(Array.from(await bytesOf(await back))).toEqual([4, 5]);
    expect(replacement.readyState).toBe(WebSocket.OPEN);
    expect(newbie.readyState).toBe(WebSocket.OPEN);
    replacement.close(1000);
    newbie.close(1000);
  }, 20000);

  it('TC-267 close codes pass through 1000 and 4000-4005, otherwise 4104', async () => {
    const codes = [1000, 4000, 4001, 4002, 4003, 4004, 4005];
    for (const code of codes) {
      const room = `G${code}`.padEnd(43, 'x').slice(0, 43);
      const host = await openSocket('host', room);
      await nextMessage(host);
      const guest = await openSocket('guest', room);
      await nextMessage(guest);
      await nextMessage(host);
      const closed = nextClose(host);
      guest.close(code, `reason-${code}`);
      const event = await closed;
      expect(event.code, String(code)).toBe(code);
    }
    const room = 'H'.repeat(43);
    const host = await openSocket('host', room);
    await nextMessage(host);
    const guest = await openSocket('guest', room);
    await nextMessage(guest);
    await nextMessage(host);
    const closed = nextClose(host);
    guest.close(1001, 'going');
    expect((await closed).code).toBe(4104);

    const room2 = 'I'.repeat(43);
    const host2 = await openSocket('host', room2);
    await nextMessage(host2);
    const guest2 = await openSocket('guest', room2);
    await nextMessage(guest2);
    await nextMessage(host2);
    const closed2 = nextClose(host2);
    guest2.close();
    expect((await closed2).code).toBe(4104);
  }, 20000);

  it('TC-268 a fake limiter failure is 429 and a missing binding is not', async () => {
    const request = new Request(`https://relay.example/v1/room/${ROOM}?role=host`, {
      headers: upgradeHeaders(),
    });
    const typed = env as unknown as WorkerEnv;
    const limited = await worker.fetch(request, {
      ROOM: typed.ROOM,
      CONNECT_LIMIT: { limit: async () => ({ success: false }) },
    });
    expect(limited.status).toBe(429);
    expect(limited.headers.get('x-fd-error')).toBe('rate_limited');
    expect(await limited.text()).toBe('');

    const open = await worker.fetch(
      new Request(`https://relay.example/v1/room/${'J'.repeat(43)}?role=guest`, {
        headers: upgradeHeaders(),
      }),
      { ROOM: typed.ROOM },
    );
    expect(open.status).not.toBe(429);
    expect(open.status).toBe(101);
  });

  it('TC-269 rules survive hibernation', async () => {
    const room = 'K'.repeat(43);
    const host = await openSocket('host', room);
    await nextMessage(host);
    const guest = await openSocket('guest', room);
    await nextMessage(guest);
    await nextMessage(host);
    const typed = env as unknown as WorkerEnv;
    const id = typed.ROOM.idFromName(room);
    await evictDurableObject(typed.ROOM.get(id));
    const forwarded = nextMessage(guest);
    host.send('after-evict');
    expect(await forwarded).toBe('after-evict');
    const oldHost = nextClose(host);
    const oldGuest = nextClose(guest);
    const replacement = await openSocket('host', room);
    expect((await oldHost).code).toBe(4101);
    expect((await oldGuest).code).toBe(4102);
    await nextMessage(replacement);
    const newbie = await openSocket('guest', room);
    await nextMessage(newbie);
    const again = nextMessage(newbie);
    replacement.send('paired');
    expect(await again).toBe('paired');
    const propagated = nextClose(newbie);
    replacement.close(4001, 'auth');
    expect((await propagated).code).toBe(4001);
  }, 20000);

  it('TC-270 relay source has none of the forbidden storage or timer calls', () => {
    const forbidden = [
      'ctx.storage',
      'state.storage',
      'this.storage',
      '.sql',
      'KVNamespace',
      'D1Database',
      'R2Bucket',
      'AnalyticsEngine',
      'console.',
      'setTimeout',
      'setInterval',
      'setAlarm',
    ];
    const files = {
      'index.ts': indexSource,
      'room.ts': roomSource,
      'protocol.ts': protocolSource,
    };
    for (const [name, text] of Object.entries(files)) {
      for (const pattern of forbidden) {
        expect(text.includes(pattern), `${name} contains ${pattern}`).toBe(false);
      }
    }
  });

  it('TC-271 wrangler.toml turns observability off and binds the room', () => {
    const text = wranglerToml;
    expect(text).toContain('[observability]');
    expect(text).toMatch(/\[observability\][\s\S]*?enabled\s*=\s*false/);
    expect(text).toContain('[observability.logs]');
    expect(text).toMatch(/\[observability\.logs\][\s\S]*?enabled\s*=\s*false/);
    expect(text).toMatch(/invocation_logs\s*=\s*false/);
    expect(text).toMatch(/name\s*=\s*"ROOM"/);
    expect(text).toMatch(/class_name\s*=\s*"Room"/);
    expect(text).toContain('new_sqlite_classes = ["Room"]');
    expect(text).toContain('[[ratelimits]]');
    expect(text).toMatch(/name\s*=\s*"CONNECT_LIMIT"/);
    expect(text).toMatch(/limit\s*=\s*30/);
    expect(text).toMatch(/period\s*=\s*60/);
  });

  it.skip(
    'TC-272 tsc --noEmit passes — 테스트 불가: 주입 지점 없음 (workerd에 child_process 없음. tool/test_all.sh relay 단계의 tsc --noEmit이 판정)',
    () => {},
  );
});
