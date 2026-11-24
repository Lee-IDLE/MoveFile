import { Room } from './room';
import {
  HEADER_ERROR,
  HEALTH_PATH,
  ROOM_ID_RE,
  ROOM_PATH_RE,
  isRole,
  type Env,
} from './protocol';

export { Room };

export default {
  fetch(request: Request, env: Env): Promise<Response> {
    return handleRequest(request, env);
  },
};

/** §18.3.2: path → rate limit → Durable Object. */
export async function handleRequest(
  request: Request,
  env: Env,
): Promise<Response> {
  const url = new URL(request.url);
  if (url.pathname === HEALTH_PATH && request.method === 'GET') {
    return new Response('ok', { status: 200 });
  }

  const match = ROOM_PATH_RE.exec(url.pathname);
  if (match === null || request.method !== 'GET') {
    return new Response('', { status: 404 });
  }
  const roomId = match[1];
  const role = url.searchParams.get('role');
  if (!ROOM_ID_RE.test(roomId) || !isRole(role)) {
    return new Response('', { status: 400 });
  }
  if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
    return new Response('', { status: 426 });
  }

  const limiter = env.CONNECT_LIMIT;
  if (limiter !== undefined) {
    const ip = request.headers.get('cf-connecting-ip') ?? '';
    const { success } = await limiter.limit({ key: ip });
    if (!success) {
      return new Response('', {
        status: 429,
        headers: { [HEADER_ERROR]: 'rate_limited' },
      });
    }
  }

  try {
    return await env.ROOM.get(env.ROOM.idFromName(roomId)).fetch(request);
  } catch (error) {
    return relayErrorResponse(error);
  }
}

/** §18.16-8: separated so tests can feed it an exception directly. */
export function relayErrorResponse(error: unknown): Response {
  const message = error instanceof Error ? error.message : String(error);
  const limited = /exceeded|limit/i.test(message);
  return new Response('', {
    status: 503,
    headers: { [HEADER_ERROR]: limited ? 'quota' : 'unavailable' },
  });
}
