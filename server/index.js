// GyroGolf server: serves the TV display + phone controller, pairs them in rooms over
// WebSockets, lists courses and fetches live course conditions.

import http from 'node:http';
import https from 'node:https';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';
import QRCode from 'qrcode';
import { Rooms } from './rooms.js';
import { getConditions } from './conditions.js';
import { courseMeta, proxyAllowed } from '../shared/course.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(__dirname, '..');
const PORT = Number(process.env.PORT ?? 8080);
const COURSES_DIR = path.join(ROOT, 'courses');

const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.svg': 'image/svg+xml', '.png': 'image/png',
  '.webmanifest': 'application/manifest+json', '.ico': 'image/x-icon',
};

// URL prefix -> directory on disk
const STATIC = [
  ['/shared/', path.join(ROOT, 'shared')],
  ['/vendor/three/', path.join(ROOT, 'node_modules', 'three')],
  ['/', path.join(ROOT, 'public')],
];

function lanAddress() {
  for (const list of Object.values(os.networkInterfaces())) {
    for (const a of list ?? []) if (a.family === 'IPv4' && !a.internal) return a.address;
  }
  return 'localhost';
}

async function listCourses() {
  const files = (await fsp.readdir(COURSES_DIR)).filter((f) => f.endsWith('.json'));
  const out = [];
  for (const f of files) {
    try {
      out.push(courseMeta(JSON.parse(await fsp.readFile(path.join(COURSES_DIR, f), 'utf8'))));
    } catch (e) {
      console.warn(`Skipping course ${f}: ${e.message}`);
    }
  }
  return out.sort((a, b) => (a.demo - b.demo) || a.name.localeCompare(b.name));
}

function readJson(req, limit = 1e4) {
  return new Promise((resolve, reject) => {
    let b = '';
    req.on('data', (c) => { b += c; if (b.length > limit) req.destroy(); });
    req.on('end', () => { try { resolve(JSON.parse(b || '{}')); } catch (e) { reject(e); } });
    req.on('error', reject);
  });
}

function send(res, status, body, type = 'application/json') {
  res.writeHead(status, { 'content-type': type, 'cache-control': 'no-cache' });
  res.end(typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body));
}

async function handle(req, res) {
  const url = new URL(req.url, 'http://x');
  const p = decodeURIComponent(url.pathname);

  try {
    if (p === '/api/courses') return send(res, 200, await listCourses());
    if (p.startsWith('/api/courses/')) {
      const id = p.slice('/api/courses/'.length).replace(/[^a-z0-9_-]/gi, '');
      const file = path.join(COURSES_DIR, `${id}.json`);
      if (!fs.existsSync(file)) return send(res, 404, { error: 'not found' });
      res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'max-age=300' });
      return fs.createReadStream(file).pipe(res);
    }
    if (p === '/api/conditions') {
      const lat = Number(url.searchParams.get('lat'));
      const lon = Number(url.searchParams.get('lon'));
      return send(res, 200, await getConditions(lat, lon));
    }
    if (p === '/proxy') {
      // Allow-listed fetch for the in-browser course importer and weather (sets a proper User-Agent).
      const target = url.searchParams.get('url') ?? '';
      if (!proxyAllowed(target)) return send(res, 403, { error: 'host not allowed' });
      const r = await fetch(target, { headers: { 'user-agent': 'GyroGolf/0.2 (golf game)' }, signal: AbortSignal.timeout(180000) });
      res.writeHead(r.status, { 'content-type': r.headers.get('content-type') ?? 'application/octet-stream' });
      return res.end(Buffer.from(await r.arrayBuffer()));
    }
    if (p === '/api/save-course' && req.method === 'POST') {
      const course = await readJson(req, 60e6);
      if (!/^[a-z0-9_-]{1,64}$/i.test(String(course?.id)) || !Array.isArray(course.holes)) return send(res, 400, { error: 'bad course' });
      await fsp.writeFile(path.join(COURSES_DIR, `${course.id}.json`), JSON.stringify(course));
      return send(res, 200, courseMeta(course));
    }
    if (p === '/api/join-info') {
      const code = (url.searchParams.get('room') ?? '').replace(/[^A-Z0-9]/gi, '').toUpperCase();
      const base = process.env.PUBLIC_URL ?? `${server.isHttps ? 'https' : 'http'}://${req.headers.host?.startsWith('localhost') ? `${lanAddress()}:${PORT}` : req.headers.host}`;
      const joinUrl = `${base}/controller/?room=${code}`;
      const svg = await QRCode.toString(joinUrl, { type: 'svg', margin: 1, color: { dark: '#0b2a14', light: '#ffffff' } });
      return send(res, 200, { joinUrl, svg, secure: joinUrl.startsWith('https') });
    }
    if (p === '/') { res.writeHead(302, { location: '/display/' }); return res.end(); }

    for (const [prefix, dir] of STATIC) {
      if (!p.startsWith(prefix)) continue;
      let file = path.normalize(path.join(dir, p.slice(prefix.length)));
      if (!file.startsWith(dir)) return send(res, 403, 'forbidden', 'text/plain');
      if (fs.existsSync(file) && fs.statSync(file).isDirectory()) file = path.join(file, 'index.html');
      if (!fs.existsSync(file)) continue;
      res.writeHead(200, { 'content-type': MIME[path.extname(file)] ?? 'application/octet-stream', 'cache-control': 'no-cache' });
      return fs.createReadStream(file).pipe(res);
    }
    send(res, 404, 'not found', 'text/plain');
  } catch (e) {
    console.error(e);
    send(res, 500, { error: e.message });
  }
}

// HTTPS is needed for phone motion sensors unless you use a tunnel that terminates TLS.
const certDir = path.join(ROOT, 'certs');
const keyFile = process.env.TLS_KEY ?? path.join(certDir, 'key.pem');
const certFile = process.env.TLS_CERT ?? path.join(certDir, 'cert.pem');
let server;
if (fs.existsSync(keyFile) && fs.existsSync(certFile)) {
  server = https.createServer({ key: fs.readFileSync(keyFile), cert: fs.readFileSync(certFile) }, handle);
  server.isHttps = true;
} else {
  server = http.createServer(handle);
  server.isHttps = false;
}

const wss = new WebSocketServer({ server, path: '/ws' });
const rooms = new Rooms();
wss.on('connection', (ws) => rooms.attach(ws));

server.listen(PORT, () => {
  const scheme = server.isHttps ? 'https' : 'http';
  console.log(`\n⛳  GyroGolf running`);
  console.log(`   TV / display:   ${scheme}://localhost:${PORT}/display/`);
  console.log(`   Phone (LAN):    ${scheme}://${lanAddress()}:${PORT}/controller/`);
  if (!server.isHttps) {
    console.log('\n   Note: phones only allow motion sensors on HTTPS pages.');
    console.log('   Run `npm run cert` for a local certificate, or put the server behind an HTTPS tunnel');
    console.log('   (e.g. `cloudflared tunnel --url http://localhost:' + PORT + '`) and set PUBLIC_URL.\n');
  }
});

export { server };
