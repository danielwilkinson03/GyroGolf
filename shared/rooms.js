// Room pairing: one display (the TV) hosts a room; up to 4 phones join it as players.
// This is a relay — game logic runs on the display, which is authoritative.

const MAX_PLAYERS = 4;
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

function makeCode() {
  let c = '';
  for (let i = 0; i < 4; i++) c += ALPHABET[Math.floor(Math.random() * ALPHABET.length)];
  return c;
}

// A connection is any object with send(string), close() and an `open` boolean, so the same
// room logic runs in the Node server (ws sockets) and inside the TV app (native sockets).
function sendTo(conn, msg) {
  if (conn && conn.open) conn.send(JSON.stringify(msg));
}

export class Rooms {
  /** opts.canHost(conn): return false to stop a connection from claiming the display role. */
  constructor(opts = {}) {
    this.opts = opts;
    this.rooms = new Map(); // code -> { display, players: Map<id, {id, name, ws, connected}> }
  }

  /** Feed one raw text frame from a connection. */
  receive(conn, raw) {
    let msg;
    try { msg = JSON.parse(raw); } catch { return; }
    if (typeof msg !== 'object' || !msg) return;
    this.onMessage(conn, msg);
  }

  onMessage(ws, msg) {
    switch (msg.t) {
      case 'host': {
        if (this.opts.canHost && !this.opts.canHost(ws)) return;
        // Display reconnecting to an existing room keeps its code and players.
        let code = typeof msg.code === 'string' ? msg.code.toUpperCase() : null;
        let room = code && this.rooms.get(code);
        if (!room) {
          do code = makeCode(); while (this.rooms.has(code));
          room = { code, display: null, players: new Map() };
          this.rooms.set(code, room);
        }
        clearTimeout(room.expiry);
        if (room.display && room.display !== ws) room.display.close();
        room.display = ws;
        ws.role = 'display';
        ws.room = room;
        sendTo(ws, {
          t: 'room', code,
          players: [...room.players.values()].map((p) => ({ id: p.id, name: p.name, connected: p.connected })),
        });
        for (const p of room.players.values()) sendTo(p.ws, { t: 'display-connected' });
        return;
      }

      case 'join': {
        const code = String(msg.code ?? '').toUpperCase();
        const room = this.rooms.get(code);
        if (!room) return sendTo(ws, { t: 'error', error: 'Room not found. Check the code on the TV.' });
        let player = msg.playerId && room.players.get(msg.playerId);
        if (!player) {
          if (room.players.size >= MAX_PLAYERS) return sendTo(ws, { t: 'error', error: 'Room is full (4 players).' });
          const id = Math.random().toString(36).slice(2, 10);
          player = { id, name: String(msg.name ?? 'Player').slice(0, 16) || 'Player', ws, connected: true };
          room.players.set(id, player);
        } else {
          if (player.ws && player.ws !== ws) player.ws.close();
          player.ws = ws;
          player.connected = true;
          if (msg.name) player.name = String(msg.name).slice(0, 16);
        }
        ws.role = 'player';
        ws.room = room;
        ws.playerId = player.id;
        sendTo(ws, { t: 'joined', playerId: player.id, code, name: player.name, displayConnected: !!room.display });
        sendTo(room.display, { t: 'player-joined', player: { id: player.id, name: player.name, connected: true } });
        return;
      }

      default: {
        const room = ws.room;
        if (!room) return;
        if (ws.role === 'player') {
          // Phone -> display, tagged with who sent it.
          sendTo(room.display, { ...msg, from: ws.playerId });
        } else if (ws.role === 'display') {
          // Display -> one phone (msg.to) or everyone.
          if (msg.to) sendTo(room.players.get(msg.to)?.ws, msg);
          else for (const p of room.players.values()) sendTo(p.ws, msg);
        }
      }
    }
  }

  onClose(ws) {
    const room = ws.room;
    if (!room) return;
    if (ws.role === 'display' && room.display === ws) {
      room.display = null;
      for (const p of room.players.values()) sendTo(p.ws, { t: 'display-disconnected' });
      // Keep the room around for a while so the TV can reload without losing players.
      room.expiry = setTimeout(() => { if (!room.display) this.rooms.delete(room.code); }, 30 * 60 * 1000);
      room.expiry.unref?.();
    } else if (ws.role === 'player') {
      const p = room.players.get(ws.playerId);
      if (p && p.ws === ws) {
        p.connected = false;
        sendTo(room.display, { t: 'player-left', playerId: p.id });
      }
    }
  }
}
