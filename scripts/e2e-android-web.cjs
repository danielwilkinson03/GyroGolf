// End-to-end check of the Android builds' web layer, without Android:
// - serves build/web/tv and build/web/phone like WebViewAssetLoader would (+ /api, /proxy for the TV),
// - stands in for the TV's native WebSocket server (GameServer.kt) and the phone's native bridge
//   (PhoneBridge.kt), feeding synthetic ~200 Hz gyro swings through the same onGyro hook.
// Usage: npm run build:web && node scripts/e2e-android-web.cjs [screenshotDir]
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { WebSocketServer } = require('ws');
const { chromium, devices } = require('playwright');

const ROOT = path.join(__dirname, '..', 'build', 'web');
const SHOTS = process.argv[2] ?? null;
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json' };

function assetServer(dir, port, withApi) {
  return new Promise((r) => http.createServer((req, res) => {
    const u = new URL(req.url, 'http://x');
    if (withApi && u.pathname === '/api/courses') return res.end(fs.readFileSync(path.join(dir, 'courses/index.json')));
    if (withApi && u.pathname.startsWith('/api/courses/')) return res.end(fs.readFileSync(path.join(dir, 'courses', path.basename(u.pathname) + '.json')));
    if (withApi && u.pathname === '/proxy') { res.writeHead(502); return res.end('{}'); } // offline: fall back to default weather
    const f = path.join(dir, u.pathname.replace(/^\/assets\//, ''));
    if (!f.startsWith(dir) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end(); }
    res.writeHead(200, { 'content-type': types[path.extname(f)] ?? 'application/octet-stream' });
    res.end(fs.readFileSync(f));
  }).listen(port, r));
}

function synthSwing(t0, { peak = 24, backMs = 900, downMs = 300 } = {}) {
  const out = []; let t = t0; const dt = 5; // 200 Hz
  const push = (rx, ry, rz) => { out.push(t, rx, ry, rz); t += dt; };
  for (let i = 0; i < 120; i++) push(0, 0, 0);
  for (let k = 0; k < backMs / dt; k++) push(4 * Math.sin((Math.PI * k * dt) / backMs), 0, 0);
  for (let k = 0; k <= downMs / dt; k++) push(-peak * Math.sin((Math.PI / 2) * (k / (downMs / dt))), 0.02, 0);
  for (let k = 1; k < 40; k++) push(-peak * Math.max(0, 1 - k / 10), 0, 0);
  return { flat: out, end: t };
}

(async () => {
  await assetServer(path.join(ROOT, 'tv'), 8092, true);
  await assetServer(path.join(ROOT, 'phone'), 8093, false);
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  const errors = [];
  const tv = await browser.newPage({ viewport: { width: 1280, height: 720 } });
  tv.on('pageerror', (e) => errors.push('TV: ' + e.message));

  // --- Stand-in for GameServer.kt: a real ws server whose frames go to the TV page's hooks.
  const clients = new Map(); let ids = 0;
  const wss = new WebSocketServer({ port: 8765 });
  wss.on('connection', (ws) => {
    const id = ++ids; clients.set(id, ws);
    tv.evaluate((id) => __ggNative.onClientOpen(id), id);
    ws.on('message', (d) => tv.evaluate(([id, t]) => __ggNative.onClientMessage(id, t), [id, String(d)]));
    ws.on('close', () => { clients.delete(id); tv.evaluate((id) => __ggNative.onClientClose(id), id).catch(() => {}); });
  });
  await tv.exposeBinding('nativeSend', (_, id, text) => clients.get(id)?.send(text));
  await tv.addInitScript(() => {
    window.GyroNative = {
      hostInfo: () => JSON.stringify({ ip: '127.0.0.1', port: 8765 }),
      send: (id, text) => window.nativeSend(id, text), close: () => {}, setRoom: () => {},
      saveCourse: () => 'ok', deleteCourse: () => 'ok', exit: () => {},
    };
  });
  await tv.goto('http://localhost:8092/assets/display/index.html?fast');
  await tv.waitForFunction(() => /^[A-Z0-9]{4}$/.test(document.getElementById('room-code').textContent));
  const room = await tv.textContent('#room-code');

  // --- Phone with a stand-in PhoneBridge.kt (socket + gyro + vibrate + QR).
  const ctx = await browser.newContext({ ...devices['Pixel 7'] });
  const phone = await ctx.newPage();
  phone.on('pageerror', (e) => errors.push('PHONE: ' + e.message));
  await phone.addInitScript((room) => {
    let ws = null;
    window.__vibes = 0;
    window.GyroNative = {
      connect(url) { ws = new WebSocket(url); ws.onopen = () => __ggNative.onOpen(); ws.onmessage = (e) => __ggNative.onMessage(e.data); ws.onclose = () => __ggNative.onClose(); },
      send: (t) => ws?.send(t), disconnect: () => ws?.close(),
      startGyro: () => true, stopGyro: () => {}, gyroInfo: () => 'test gyro, 200 Hz',
      vibrate: () => { window.__vibes++; },
      scanQr: () => setTimeout(() => __ggNative.onQr(`gyrogolf://join?h=127.0.0.1&p=8765&r=${room}`), 50),
      startDiscovery: () => setTimeout(() => __ggNative.onDiscovered({ name: 'GyroGolf TV', host: '127.0.0.1', port: 8765, room }), 50),
      stopDiscovery: () => {}, initialLink: () => '', appVersion: () => 'test',
    };
  }, room);
  await phone.goto('http://localhost:8093/assets/controller/index.html');
  await phone.fill('#in-name', 'Ana');
  await phone.waitForSelector('#found-tvs button');
  console.log('discovered TV:', (await phone.textContent('#found-tvs button')).replace(/\s+/g, ' '));
  await phone.click('#btn-scan'); // QR -> fills address + room and joins
  await phone.waitForSelector('#screen-lobby:not(.hidden)', { timeout: 10000 });
  if (SHOTS) await phone.screenshot({ path: path.join(SHOTS, 'e2e-phone-lobby.png') });
  await phone.waitForSelector('#host-controls:not(.hidden)');
  await phone.click('#btn-start');
  await phone.waitForSelector('#screen-turn:not(.hidden)', { timeout: 60000 });
  console.log('turn:', await phone.textContent('#t-club'), await phone.textContent('#t-dist'));
  await phone.click('#btn-ready');
  const sw = synthSwing(1000);
  await phone.evaluate((flat) => {
    for (let i = 0; i < flat.length; i += 4 * 4) __ggNative.onGyro(flat.slice(i, i + 16)); // 4-sample batches
  }, sw.flat);
  await phone.waitForSelector('#swing-readout:not(.hidden)', { timeout: 5000 });
  console.log('phone readout:', (await phone.textContent('#swing-readout')).replace(/\s+/g, ' '));
  await phone.waitForSelector('#screen-wait:not(.hidden)', { timeout: 30000 });
  console.log('result:', await phone.textContent('#wait-title'), '| vibrations:', await phone.evaluate(() => __vibes));
  if (SHOTS) { await tv.screenshot({ path: path.join(SHOTS, 'e2e-tv.png') }); await phone.screenshot({ path: path.join(SHOTS, 'e2e-phone.png') }); }
  console.log(errors.length ? errors.join('\n') : 'no page errors');
  await browser.close(); wss.close(); process.exit(errors.length ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
