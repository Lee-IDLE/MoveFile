/** §18.3: shared constants. Nothing here is persisted or logged. */

export const ROOM_PATH_RE = /^\/v1\/room\/([^/]+)$/;
export const ROOM_ID_RE = /^[A-Za-z0-9_-]{43}$/;
export const HEALTH_PATH = '/v1/health';

export const MAX_MESSAGE_BYTES = 1024 * 1024;

export const CLOSE_REPLACED = 4101;
export const CLOSE_PEER_REPLACED = 4102;
export const CLOSE_NO_PEER = 4103;
export const CLOSE_PEER_GONE = 4104;

export const HEADER_ERROR = 'x-fd-error';

export type Role = 'host' | 'guest';

export interface ConnectLimiter {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

export interface Env {
  ROOM: DurableObjectNamespace;
  CONNECT_LIMIT?: ConnectLimiter;
}

export function otherRole(role: Role): Role {
  return role === 'host' ? 'guest' : 'host';
}

export function isRole(value: string | null): value is Role {
  return value === 'host' || value === 'guest';
}
