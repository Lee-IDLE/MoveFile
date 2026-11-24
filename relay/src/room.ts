import { DurableObject } from 'cloudflare:workers';

import {
  CLOSE_NO_PEER,
  CLOSE_PEER_GONE,
  CLOSE_PEER_REPLACED,
  CLOSE_REPLACED,
  MAX_MESSAGE_BYTES,
  otherRole,
  type Env,
  type Role,
} from './protocol';

interface Attachment {
  retired?: boolean;
}

const OPEN = 1;

/**
 * §18.3.3: one room = at most one live socket per role, two in total.
 * No storage, no timers, no logging. State lives in socket tags and the
 * attachment only, so the object can hibernate.
 */
export class Room extends DurableObject<Env> {
  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const role = url.searchParams.get('role');
    if (role !== 'host' && role !== 'guest') {
      return new Response('', { status: 400 });
    }

    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];
    this.ctx.acceptWebSocket(server, [role]);

    // Replace the previous socket of this role, then the opposite role's
    // socket: the old pair had a session that the new peer cannot continue.
    let replaced = false;
    for (const old of this.ctx.getWebSockets(role)) {
      if (old === server || !this.alive(old)) continue;
      this.retire(old);
      old.close(CLOSE_REPLACED, 'replaced');
      replaced = true;
    }
    if (replaced) {
      for (const old of this.ctx.getWebSockets(otherRole(role))) {
        if (!this.alive(old)) continue;
        this.retire(old);
        old.close(CLOSE_PEER_REPLACED, 'peer replaced');
      }
    }

    const peer = this.peer(role);
    server.send(JSON.stringify({ relay: 'ready', peer: peer !== null }));
    peer?.send(JSON.stringify({ relay: 'peer_joined' }));
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(ws: WebSocket, message: string | ArrayBuffer): void {
    if (this.isRetired(ws)) return;
    const size =
      typeof message === 'string'
        ? new TextEncoder().encode(message).byteLength
        : message.byteLength;
    if (size > MAX_MESSAGE_BYTES) {
      ws.close(1009, 'too large');
      return;
    }
    const peer = this.peerOf(ws);
    if (peer === null) {
      ws.close(CLOSE_NO_PEER, 'no peer');
      return;
    }
    peer.send(message);
  }

  webSocketClose(ws: WebSocket, code: number, reason: string): void {
    if (this.isRetired(ws)) return;
    const peer = this.peerOf(ws);
    if (peer === null) return;
    const passthrough = code === 1000 || (code >= 4000 && code <= 4005);
    if (passthrough) {
      peer.close(code, reason);
    } else {
      peer.close(CLOSE_PEER_GONE, 'peer gone');
    }
  }

  webSocketError(ws: WebSocket): void {
    if (this.isRetired(ws)) return;
    this.peerOf(ws)?.close(CLOSE_PEER_GONE, 'peer gone');
  }

  private isRetired(ws: WebSocket): boolean {
    return (ws.deserializeAttachment() as Attachment | null)?.retired === true;
  }

  private alive(ws: WebSocket): boolean {
    return ws.readyState === OPEN && !this.isRetired(ws);
  }

  private retire(ws: WebSocket): void {
    ws.serializeAttachment({ retired: true } satisfies Attachment);
  }

  private peer(role: Role): WebSocket | null {
    for (const ws of this.ctx.getWebSockets(otherRole(role))) {
      if (this.alive(ws)) return ws;
    }
    return null;
  }

  private peerOf(ws: WebSocket): WebSocket | null {
    const role = this.ctx.getTags(ws)[0];
    if (role === 'host' || role === 'guest') return this.peer(role);
    for (const other of this.ctx.getWebSockets()) {
      if (other !== ws && this.alive(other)) return other;
    }
    return null;
  }
}
