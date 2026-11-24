import { SELF } from 'cloudflare:test';
import { expect, test } from 'vitest';

import { handleRequest, relayErrorResponse } from '../src/index';
import type { ConnectLimiter, Env } from '../src/protocol';
import indexSource from '../src/index.ts?raw';
import protocolSource from '../src/protocol.ts?raw';
import roomSource from '../src/room.ts?raw';
import wranglerToml from '../wrangler.toml?raw';

const ROOM = 'A'.repeat(43);
const ROOM_B = 'B'.repeat(43);

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

class Client {
  readonly messages: (string | ArrayBuffer)[] = [];
  readonly closes: { code: number; reason: string }[] = [];

  constructor(readonly ws: WebSocket) {
    ws.accept();
    ws.addEventListener('message', (event) => {
      this.messages.push(event.data as string | ArrayBuffer);
    });
    ws.addEventListener('close', (event) => {
      this.closes.push({ code: event.code, reason: event.reason });
    });
  }

  async next(): Promise<string> {
    for (let i = 0; i < 120; i++) {
      const value = this.messages.shift();
      if (value !== undefined) return value as string;
      await sleep(25);
    }
    throw new Error('no message');
  }

  async closeCode(): Promise<number> {
    for (let i = 0; i < 120; i++) {
      if (this.closes.length > 0) return this.closes[0].code;
      await sleep(25);
    }
    throw new Error('no close');
  }

  send(data: string | ArrayBuffer): void {
    this.ws.send(data);
  }
}

// The deploy limits connects to 30/60 s per IP, so each socket here needs its
// own address; the tc_ suite shares the default key and would otherwise 429.
let nextIp = 0;

async function connect(room: string, role: 'host' | 'guest'): Promise<Client> {
  nextIp++;
  const response = await SELF.fetch(`http://relay/v1/room/${room}?role=${role}`, {
    headers: {
      Upgrade: 'websocket',
      'cf-connecting-ip': `10.${nextIp >> 16}.${(nextIp >> 8) & 255}.${nextIp & 255}`,
    },
  });
  expect(response.status).toBe(101);
  return new Client(response.webSocket!);
}

test('health, path, method, room id and upgrade checks', async () => {
  expect(await (await SELF.fetch('http://relay/v1/health')).text()).toBe('ok');
  expect((await SELF.fetch('http://relay/v1/nope')).status).toBe(404);
  expect(
    (await SELF.fetch(`http://relay/v1/room/${ROOM}?role=host`, { method: 'POST' }))
      .status,
  ).toBe(404);
  expect((await SELF.fetch('http://relay/v1/room/short?role=host')).status).toBe(400);
  expect((await SELF.fetch(`http://relay/v1/room/${ROOM}?role=other`)).status).toBe(400);
  expect((await SELF.fetch(`http://relay/v1/room/${ROOM}?role=host`)).status).toBe(426);
});

test('rate limit rejects with 429 rate_limited', async () => {
  const limiter: ConnectLimiter = { limit: async () => ({ success: false }) };
  const env = { ROOM: {}, CONNECT_LIMIT: limiter } as unknown as Env;
  const response = await handleRequest(
    new Request(`http://relay/v1/room/${ROOM}?role=host`, {
      headers: { Upgrade: 'websocket', 'cf-connecting-ip': '1.2.3.4' },
    }),
    env,
  );
  expect(response.status).toBe(429);
  expect(response.headers.get('x-fd-error')).toBe('rate_limited');
});

test('two roles forward text and binary unchanged', async () => {
  const host = await connect(ROOM, 'host');
  expect(await host.next()).toContain('"ready"');
  const guest = await connect(ROOM, 'guest');
  expect(await host.next()).toContain('peer_joined');
  expect(await guest.next()).toContain('"peer":true');

  host.send('hello');
  expect(await guest.next()).toBe('hello');
  guest.send('world');
  expect(await host.next()).toBe('world');
  host.ws.close(4000, 'done');
  expect(await guest.closeCode()).toBe(4000);
});

test('same role replacement closes 4101 and the opposite 4102, then works', async () => {
  const host1 = await connect(ROOM_B, 'host');
  await host1.next();
  const guest1 = await connect(ROOM_B, 'guest');
  await host1.next();
  await guest1.next();

  const host2 = await connect(ROOM_B, 'host');
  expect(await host1.closeCode()).toBe(4101);
  expect(await guest1.closeCode()).toBe(4102);
  expect(await host2.next()).toContain('"peer":false');

  const guest2 = await connect(ROOM_B, 'guest');
  expect(await host2.next()).toContain('peer_joined');
  await guest2.next();
  host2.send('after');
  expect(await guest2.next()).toBe('after');
});

test('oversize closes 1009 and a lone sender closes 4103', async () => {
  const lone = await connect(ROOM_B, 'host');
  await lone.next();
  lone.send('x');
  expect(await lone.closeCode()).toBe(4103);

  const a = await connect(ROOM_B, 'host');
  await a.next();
  const b = await connect(ROOM_B, 'guest');
  await a.next();
  await b.next();
  a.send('y'.repeat(1024 * 1024 + 1));
  expect(await a.closeCode()).toBe(1009);
});

test('close codes pass through only for 1000 and 4000~4005', async () => {
  const host = await connect(ROOM_B, 'host');
  await host.next();
  const guest = await connect(ROOM_B, 'guest');
  await host.next();
  await guest.next();
  guest.ws.close(4002, 'version');
  expect(await host.closeCode()).toBe(4002);

  const host2 = await connect(ROOM_B, 'host');
  await host2.next();
  const guest2 = await connect(ROOM_B, 'guest');
  await host2.next();
  await guest2.next();
  guest2.ws.close(1001, 'gone');
  expect(await host2.closeCode()).toBe(4104);
});

test('quota and unavailable error responses', () => {
  const quota = relayErrorResponse(new Error('daily request limit exceeded'));
  expect(quota.status).toBe(503);
  expect(quota.headers.get('x-fd-error')).toBe('quota');
  const other = relayErrorResponse(new Error('boom'));
  expect(other.status).toBe(503);
  expect(other.headers.get('x-fd-error')).toBe('unavailable');
});

test('no storage or logging APIs and observability is off', () => {
  const sources = `${indexSource}\n${protocolSource}\n${roomSource}`;
  for (const pattern of [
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
  ]) {
    expect(sources.includes(pattern), pattern).toBe(false);
  }
  expect(wranglerToml.replace(/\r\n/g, '\n')).toContain(
    '[observability]\nenabled = false',
  );
  expect(wranglerToml).toContain('invocation_logs = false');
});
