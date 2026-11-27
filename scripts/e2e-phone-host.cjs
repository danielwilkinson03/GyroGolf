// End-to-end check of the phone-host web layer (no Android): the game page in ?host=phone mode
// (Ultra tier, thermal throttling, latency clock, ground-texture cache) and the controller's
// "Play on TV — phone renders" flow with a stand-in for HostSession.kt.
// Usage: npm run build:web && node scripts/e2e-phone-host.cjs [screenshotDir]
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { WebSocketServer } = require('ws');
const { chromium, devices } = require('playwright');

const ROOT = path.join(__dirname, '..', 'build', 'web', 'phone');
const SHOTS = process.argv[2] ?? null;
const errors = [];
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json' };
const fail = (m) => { console.error('FAIL:', m); process.exitCode = 1; };

http.createServer((req, res) => {
  const u = new URL(req.url, 'http://x');
  if (u.pathname === '/api/courses') return res.end(fs.readFileSync(path.join(ROOT, 'courses/index.json')));
  if (u.pathname.startsWith('/api/courses/')) return res.end(fs.readFileSync(path.join(ROOT, 'courses', path.basename(u.pathname) + '.json')));
  if (u.pathname === '/proxy') { res.writeHead(502); return res.end('{}'); }
  const f = path.join(ROOT, u.pathname.replace(/^\/assets\//, ''));
  if (!f.startsWith(ROOT) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'content-type': types[path.extname(f)] ?? 'application/octet-stream' });
  res.end(fs.readFileSync(f));
}).listen(8094);

(async () => {
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  // The off-screen game page, sized like the virtual display (1080p at TV density).
  const gctx = await browser.newContext({ viewport: { width: 960, height: 540 }, deviceScaleFactor: 2 });
  const game = await gctx.newPage();
  const logs = [];
  game.on('console', (m) => logs.push(m.text()));
  game.on('pageerror', (e) => errors.push('GAME: ' + e.message));
  const clients = new Map(); let ids = 0;
  const wss = new WebSocketServer({ port: 8767 });
  wss.on('connection', (ws) => {
    const id = ++ids; clients.set(id, ws);
    game.evaluate((id) => __ggNative.onClientOpen(id), id);
    ws.on('message', (d) => game.evaluate(([id, t]) => __ggNative.onClientMessage(id, t), [id, String(d)]));
    ws.on('close', () => { clients.delete(id); game.evaluate((id) => __ggNative.onClientClose(id), id).catch(() => {}); });
  });
  await game.exposeBinding('nativeSend', (_, id, text) => clients.get(id)?.send(text));
  await game.exposeBinding('nativeReady', () => { for (const ws of clients.values()) ws.close(1012, 'reloaded'); });
  let roomCode = null;
  await game.exposeBinding('nativeRoom', (_, code) => { roomCode = code; });
  await game.addInitScript(() => {
    window.__perf = [];
    window.GyroNative = {
      hostInfo: () => JSON.stringify({ ip: '192.168.1.50', port: 8767 }),
      send: (id, text) => window.nativeSend(id, text), close: () => {}, setRoom: (c) => window.nativeRoom(c),
      saveCourse: () => 'ok', deleteCourse: () => 'ok', exit: () => {}, ready: () => window.nativeReady(),
      deviceInfo: () => JSON.stringify({ totalRamMb: 16000, role: 'phone-host', thermal: 0 }),
      logPerf: (j) => window.__perf.push(JSON.parse(j)),
    };
  });
  await game.goto('http://localhost:8094/assets/display/index.html?host=phone&fast');
  await game.waitForFunction(() => /^[A-Z0-9]{4}$/.test(document.getElementById('room-code').textContent));
  const tier = await game.evaluate(() => window.__ggState.tierCap);
  console.log('game tier cap:', tier, '| lobby buttons hidden:', await game.evaluate(() => getComputedStyle(document.querySelector('.lobby-buttons')).display === 'none'));
  if (tier !== 'ultra') fail('phone host should cap at ultra');

  // Host phone controller with a stand-in HostSession.
  const ctx = await browser.newContext({ ...devices['Pixel 7'] });
  const phone = await ctx.newPage();
  phone.on('pageerror', (e) => errors.push('PHONE: ' + e.message));
  await ctx.exposeBinding('roomNow', () => roomCode);
  await phone.addInitScript(() => {
    let ws = null;
    window.__latency = null;
    window.GyroNative = {
      connect(url) { ws = new WebSocket(url); ws.onopen = () => __ggNative.onOpen(); ws.onmessage = (e) => __ggNative.onMessage(e.data); ws.onclose = () => __ggNative.onClose(); },
      send: (t) => ws?.send(t), disconnect: () => ws?.close(),
      startGyro: () => true, stopGyro: () => {}, gyroInfo: () => 'test gyro, 200 Hz', vibrate: () => {},
      scanQr: () => {}, startDiscovery: () => {}, stopDiscovery: () => {}, initialLink: () => '', appVersion: () => 'test',
      findScreens: () => setTimeout(() => __ggNative.onScreenFound(JSON.stringify({ name: 'GyroGolf TV (SmartTV 4K)', host: '192.168.1.30', port: 8766 })), 50),
      stopFindScreens: () => {},
      startHost: (h, p) => {
        window.__hostedOn = `${h}:${p}`;
        setTimeout(() => __ggNative.onHostState(JSON.stringify({ state: 'streaming', text: 'On Hisense', tv: 'Hisense' })), 50);
        setTimeout(async () => __ggNative.onHostRoom(JSON.stringify({ host: '127.0.0.1', port: 8767, room: await window.roomNow(), tv: 'Hisense' })), 120);
      },
      stopHost: () => setTimeout(() => __ggNative.onHostState(JSON.stringify({ state: 'stopped', text: 'Stopped hosting' })), 20),
      isHosting: () => true, latencyTest: (on) => { window.__latency = on; },
    };
  });
  await phone.goto('http://localhost:8094/assets/controller/index.html');
  await phone.waitForSelector('#found-screens button');
  console.log('found screen:', (await phone.textContent('#found-screens button')).replace(/\s+/g, ' '), '| address:', await phone.inputValue('#in-screen'));
  await phone.fill('#in-name', 'Dan');
  await phone.click('#btn-host');
  await phone.waitForSelector('#screen-lobby:not(.hidden)', { timeout: 10000 });
  console.log('hosted on:', await phone.evaluate(() => window.__hostedOn), '| lobby:', (await phone.textContent('#lobby-players')).trim());
  if (!(await phone.isVisible('#host-controls'))) fail('host phone should be the round host');
  await phone.evaluate(() => __ggNative.onHostStats(JSON.stringify({ state: 'streaming', tv: 'Hisense', thermal: 2, battery: { pct: 18, charging: false }, tvScreen: { fps: 60, latencyMs: 48 } })));
  console.log('host bar:', await phone.textContent('#host-bar'), '| warn:', await phone.evaluate(() => document.getElementById('host-bar').classList.contains('warn')));
  await phone.click('#btn-latency');
  console.log('latency test sent:', await phone.evaluate(() => window.__latency), '| phone clock visible:', await phone.isVisible('#latency-clock'));
  await game.evaluate(() => __ggNative.onLatencyTest(true));
  console.log('TV picture clock visible:', await game.isVisible('#latency-clock'));

  // Start a round: first load paints the ground and caches it; a second load must use the cache.
  await phone.click('#btn-start');
  await game.waitForFunction(() => window.__ggState.phase !== 'loading' && window.__ggState.round, null, { timeout: 120000 });
  if (SHOTS) { fs.mkdirSync(SHOTS, { recursive: true }); await game.screenshot({ path: path.join(SHOTS, 'phone-host-game.png') }); }
  await game.waitForTimeout(2500); // let toBlob + cache.put finish
  const firstLoad = (await game.evaluate(() => window.__perf.find((p) => p.load)))?.load;
  await game.reload();
  await game.waitForFunction(() => /^[A-Z0-9]{4}$/.test(document.getElementById('room-code').textContent));
  await phone.waitForSelector('#screen-lobby:not(.hidden)', { timeout: 20000 });
  await phone.waitForTimeout(800);
  await phone.click('#btn-start');
  await game.waitForFunction(() => window.__ggState.phase !== 'loading' && window.__ggState.round, null, { timeout: 120000 });
  const secondLoad = (await game.evaluate(() => window.__perf.find((p) => p.load)))?.load;
  console.log('load 1:', JSON.stringify(firstLoad));
  console.log('load 2:', JSON.stringify(secondLoad));
  if (!secondLoad?.textureCached) fail('second load should reuse the cached ground texture');
  await game.evaluate(() => __ggNative.onThermal(3));
  console.log('after thermal 3: fpsCap', await game.evaluate(() => window.__ggPerf.fpsCap ?? 'n/a'));

  console.log(errors.length ? 'ERRORS:\n' + errors.join('\n') : 'no page errors');
  if (errors.length) process.exitCode = 1;
  await browser.close();
  process.exit();
})().catch((e) => { console.error(e); process.exit(1); });
