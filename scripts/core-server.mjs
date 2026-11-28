#!/usr/bin/env node
// Runs the game core (public/core/core.js) under Node and serves it to a desktop Godot run over a
// WebSocket (ws://127.0.0.1:8790), so the renderer can be developed, screenshotted and tested
// without a phone. The phone app runs the very same core in a hidden WebView instead.
// Usage: node scripts/core-server.mjs [--port 8790] [--prefs prefs.json]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';
import { createCore } from '../public/core/core.js';
import { courseMeta } from '../shared/course.js';
import { fetchConditions } from '../shared/conditions.js';

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const arg = (k, d) => { const i = process.argv.indexOf(`--${k}`); return i > 0 ? process.argv[i + 1] : d; };
const port = Number(arg('port', 8790));
const prefsFile = arg('prefs', null);
const dirs = [path.join(ROOT, 'courses'), path.join(ROOT, 'courses', 'extra')];
const files = () => dirs.filter((d) => fs.existsSync(d)).flatMap((d) => fs.readdirSync(d).filter((f) => f.endsWith('.json')).map((f) => path.join(d, f)));

const wss = new WebSocketServer({ port, host: '127.0.0.1' });
console.log(`core server on ws://127.0.0.1:${port}`);
wss.on('connection', (ws) => {
  const core = createCore({
    emit: (e) => ws.readyState === 1 && ws.send(JSON.stringify(e)),
    listCourses: async () => files().map((f) => courseMeta(JSON.parse(fs.readFileSync(f, 'utf8')))),
    loadCourse: async (id) => JSON.parse(fs.readFileSync(files().find((f) => JSON.parse(fs.readFileSync(f, 'utf8')).id === id), 'utf8')),
    getConditions: (lat, lon) => fetchConditions(lat, lon, async (u) => (await fetch(u)).json()),
    loadPrefs: () => (prefsFile && fs.existsSync(prefsFile) ? JSON.parse(fs.readFileSync(prefsFile, 'utf8')) : { calVersion: 2, refOmega: 22 }),
    savePrefs: (p) => prefsFile && fs.writeFileSync(prefsFile, JSON.stringify(p)),
  });
  ws.send(JSON.stringify({ t: 'coreReady' }));
  ws.on('message', (d) => {
    const m = JSON.parse(String(d));
    if (m.t === 'gyro') core.gyro(m.flat); else core.cmd(m);
  });
});
