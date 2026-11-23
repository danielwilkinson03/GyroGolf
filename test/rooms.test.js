import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { WebSocketServer, WebSocket } from 'ws';
import { Rooms } from '../server/rooms.js';

function client(port) {
  const ws = new WebSocket(`ws://localhost:${port}/ws`);
  const inbox = [];
  const waiters = [];
  ws.on('message', (d) => {
    const m = JSON.parse(d);
    const w = waiters.findIndex((x) => x.t === m.t);
    if (w >= 0) waiters.splice(w, 1)[0].resolve(m); else inbox.push(m);
  });
  return {
    ws,
    open: new Promise((r) => ws.on('open', r)),
    send: (m) => ws.send(JSON.stringify(m)),
    next: (t) => {
      const i = inbox.findIndex((m) => m.t === t);
      if (i >= 0) return Promise.resolve(inbox.splice(i, 1)[0]);
      return new Promise((resolve) => waiters.push({ t, resolve }));
    },
  };
}

test('display hosts a room, phones join, messages relay both ways', async () => {
  const server = http.createServer();
  const wss = new WebSocketServer({ server, path: '/ws' });
  const rooms = new Rooms();
  wss.on('connection', (ws) => rooms.attach(ws));
  await new Promise((r) => server.listen(0, r));
  const port = server.address().port;

  const tv = client(port); await tv.open;
  tv.send({ t: 'host' });
  const { code } = await tv.next('room');
  assert.match(code, /^[A-Z0-9]{4}$/);

  const phone = client(port); await phone.open;
  phone.send({ t: 'join', code, name: 'Ana' });
  const joined = await phone.next('joined');
  assert.equal(joined.name, 'Ana');
  assert.equal((await tv.next('player-joined')).player.name, 'Ana');

  phone.send({ t: 'swing', swing: { power: 1 } });
  const relayed = await tv.next('swing');
  assert.equal(relayed.from, joined.playerId);

  tv.send({ t: 'turn', active: joined.playerId });
  assert.equal((await phone.next('turn')).active, joined.playerId);

  const bad = client(port); await bad.open;
  bad.send({ t: 'join', code: 'ZZZZ', name: 'x' });
  assert.ok((await bad.next('error')).error);

  // Rejoin with the same id keeps the player.
  phone.ws.close();
  const again = client(port); await again.open;
  again.send({ t: 'join', code, playerId: joined.playerId });
  assert.equal((await again.next('joined')).playerId, joined.playerId);

  for (const c of [tv, again, bad]) c.ws.terminate();
  for (const c of wss.clients) c.terminate();
  wss.close();
  server.closeAllConnections();
  await new Promise((r) => server.close(r));
});
