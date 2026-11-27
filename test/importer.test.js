// Runs the OpenStreetMap importer end-to-end against a local mock of Overpass and the terrain tiles.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { PNG } from 'pngjs';
import { Course } from '../shared/course.js';

const LAT = 56.34, LON = -2.8;
const dLat = (m) => m / 111320;
const dLon = (m) => m / (111320 * Math.cos((LAT * Math.PI) / 180));
const pt = (x, y) => ({ lat: LAT + dLat(y), lon: LON + dLon(x) });
const ring = (pts) => [...pts.map(([x, y]) => pt(x, y)), pt(...pts[0])];
const box = (cx, cy, w, h) => ring([[cx - w / 2, cy - h / 2], [cx + w / 2, cy - h / 2], [cx + w / 2, cy + h / 2], [cx - w / 2, cy + h / 2]]);

const boundary = { type: 'way', id: 1, tags: { leisure: 'golf_course', name: 'Mock Links' }, geometry: box(0, 150, 300, 500) };
const features = [
  { type: 'way', id: 10, tags: { golf: 'hole', ref: '1', par: '4', handicap: '3' }, geometry: [pt(0, 0), pt(10, 150), pt(0, 320)] },
  { type: 'way', id: 11, tags: { golf: 'tee' }, geometry: box(0, 0, 14, 10) },
  { type: 'way', id: 12, tags: { golf: 'fairway' }, geometry: box(5, 180, 40, 200) },
  { type: 'way', id: 13, tags: { golf: 'green' }, geometry: box(0, 320, 30, 26) },
  { type: 'way', id: 14, tags: { golf: 'bunker' }, geometry: box(25, 315, 8, 8) },
  { type: 'node', id: 15, tags: { golf: 'pin' }, ...pt(3, 322) },
  { type: 'node', id: 16, tags: { natural: 'tree', height: '15' }, ...pt(-60, 100) },
  // Trees mapped the way many golf courses do it.
  { type: 'way', id: 18, tags: { landcover: 'trees' }, geometry: box(90, 100, 40, 60) },
  { type: 'way', id: 19, tags: { natural: 'tree_row' }, geometry: [pt(-100, 260), pt(-100, 330)] },
  // Pond as a multipolygon relation whose outer ring is split across two ways.
  { type: 'relation', id: 17, tags: { natural: 'water', type: 'multipolygon' }, members: [
    { type: 'way', role: 'outer', geometry: [pt(-80, 200), pt(-40, 200), pt(-40, 240)] },
    { type: 'way', role: 'outer', geometry: [pt(-40, 240), pt(-80, 240), pt(-80, 200)] },
  ] },
];

function terrariumTile(tx) {
  const png = new PNG({ width: 256, height: 256 });
  for (let y = 0; y < 256; y++) for (let x = 0; x < 256; x++) {
    const h = 50 + ((tx % 64) * 256 + x) * 0.05; // gentle east-rising slope, continuous across tiles
    const v = h + 32768;
    const i = (y * 256 + x) * 4;
    png.data[i] = Math.floor(v / 256); png.data[i + 1] = Math.floor(v % 256); png.data[i + 2] = Math.round((v % 1) * 256); png.data[i + 3] = 255;
  }
  return PNG.sync.write(png);
}

test('imports a mapped course: holes, tees, pin, surfaces, water relation and elevation', async () => {
  const server = http.createServer((req, res) => {
    if (req.url.startsWith('/tiles/')) { const tx = Number(req.url.split('/')[3]); res.writeHead(200, { 'content-type': 'image/png' }); return res.end(terrariumTile(tx)); }
    const q = new URL(req.url, 'http://x').searchParams.get('data') ?? '';
    const elements = q.includes('nwr["golf"]') ? features : [boundary];
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ elements }));
  });
  await new Promise((r) => server.listen(0, r));
  const port = server.address().port;
  const out = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'gg-')), 'mock.json');
  const env = { ...process.env, OVERPASS_URL: `http://localhost:${port}/api/interpreter`, TERRAIN_TILES: `http://localhost:${port}/tiles/{z}/{x}/{y}.png` };
  try {
    await new Promise((resolve, reject) => {
      // fileURLToPath (not URL.pathname, which is "/C:/…" on Windows and makes spawn fail).
      execFile(process.execPath, ['scripts/import-course.js', '--near', `${LAT},${LON}`, '--id', 'mock', '--out', out, '--cell', '4'],
        { env, cwd: fileURLToPath(new URL('..', import.meta.url)), timeout: 60000 }, (err, stdout, stderr) => (err ? reject(new Error(stderr || err.message)) : resolve(stdout)));
    });
  } finally {
    server.closeAllConnections?.();
    server.close(); // always, so a failure can't leave the test run hanging
  }

  const data = JSON.parse(fs.readFileSync(out, 'utf8'));
  assert.equal(data.name, 'Mock Links');
  assert.equal(data.holes.length, 1);
  const h = data.holes[0];
  assert.equal(h.par, 4);
  assert.equal(h.handicap, 3);
  const [tx, ty] = h.tees[0];
  assert.ok(Math.abs(h.pin[0] - tx - 3) < 0.5 && Math.abs(h.pin[1] - ty - 322) < 0.5, `pin ${h.pin} tee ${h.tees[0]}`);
  assert.ok(h.lengthM > 310 && h.lengthM < 340, `length ${h.lengthM}`);

  const c = new Course(data);
  // Local coords are centred on the course; convert from our mock frame (origin at the tee).
  const off = (x, y) => [tx + x, ty + y];
  assert.equal(c.surfaceAt(...off(0, 0)), 'tee');
  assert.equal(c.surfaceAt(...off(5, 180)), 'fairway');
  assert.equal(c.surfaceAt(...off(0, 320)), 'green');
  assert.equal(c.surfaceAt(...off(25, 315)), 'bunker');
  assert.equal(c.surfaceAt(...off(-60, 220)), 'water');
  assert.equal(c.surfaceAt(...off(-130, 100)), 'rough');
  assert.equal(c.surfaceAt(...off(-200, 100)), 'out');
  assert.ok(c.trees.some((t) => Math.hypot(t.x - off(-60, 100)[0], t.y - off(-60, 100)[1]) < 0.5 && t.h > 13), 'mapped tree (15 m ± 10%)');
  assert.equal(c.surfaceAt(...off(90, 100)), 'woods', 'landcover=trees becomes woods');
  assert.ok(c.inTrees(...off(90, 100)));
  assert.ok(c.treesNear(...off(-100, 295), 10) >= 2, 'tree_row becomes a line of trees');
  // Elevation rises to the east.
  assert.ok(c.heightAt(...off(100, 150)) > c.heightAt(...off(-100, 150)) + 0.5);
});

test('Overpass falls back to a mirror when the main server is down', async () => {
  const { overpass } = await import('../shared/importer.js');
  const asked = [];
  const deps = {
    retryDelayMs: 1,
    fetchText: async (url) => {
      asked.push(new URL(url).hostname);
      if (url.includes('overpass-api.de')) { const e = new Error('HTTP 502'); e.status = 502; throw e; }
      return '{"elements":[]}';
    },
  };
  const r = await overpass(deps, '[out:json];out;');
  assert.deepEqual(r, { elements: [] });
  assert.deepEqual(asked, ['overpass-api.de', 'overpass.kumi.systems']);
});
