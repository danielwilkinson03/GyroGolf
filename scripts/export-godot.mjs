#!/usr/bin/env node
// Exports courses for the Godot renderer, using the SAME course model as the physics
// (shared/course.js: sculpted heights, 1 m surface grid, the single tree list), so what you see is
// what the ball plays on.
//   godot/courses/<id>/meta.json    name, holes, grid geometry
//   godot/courses/<id>/heights.bin  Float32 LE, terrain grid (row 0 = south edge)
//   godot/courses/<id>/surface.png  8-bit grey, one surface code per 1 m cell (row 0 = south edge)
//   godot/courses/<id>/trees.bin    Float32 LE: x, y, h, w, kind per tree
// Usage: node scripts/export-godot.mjs [course.json ...]   (default: every file in courses/)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { PNG } from 'pngjs';
import { Course, SURF } from '../shared/course.js';

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const files = process.argv.slice(2).length ? process.argv.slice(2) : fs.readdirSync(path.join(ROOT, 'courses')).filter((f) => f.endsWith('.json')).map((f) => path.join(ROOT, 'courses', f));
const index = [];
for (const file of files) {
  const data = JSON.parse(fs.readFileSync(file, 'utf8'));
  const c = new Course(data);
  const dir = path.join(ROOT, 'godot', 'courses', data.id);
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, 'heights.bin'), Buffer.from(c.heights.buffer, c.heights.byteOffset, c.heights.byteLength));
  const png = new PNG({ width: c.sCols, height: c.sRows, colorType: 0, inputColorType: 0, bitDepth: 8 });
  png.data = Buffer.from(c.surface);
  fs.writeFileSync(path.join(dir, 'surface.png'), PNG.sync.write(png, { colorType: 0, inputColorType: 0 }));
  const tf = new Float32Array(c.trees.length * 5);
  c.trees.forEach((t, i) => tf.set([t.x, t.y, t.h, t.w, t.kind], i * 5));
  fs.writeFileSync(path.join(dir, 'trees.bin'), Buffer.from(tf.buffer));
  const meta = {
    id: data.id, name: data.name, surfaceCodes: SURF, greenSpeed: c.greenSpeed,
    terrain: { cols: c.t.cols, rows: c.t.rows, cellSize: c.t.cellSize, minX: c.t.minX, minY: c.t.minY },
    surface: { cols: c.sCols, rows: c.sRows, res: c.res, minX: c.sMinX, minY: c.sMinY },
    holes: data.holes.map((h) => ({ number: h.number, par: h.par, tees: h.tees, pin: h.pin, line: h.line, lengthM: h.lengthM })),
    trees: c.trees.length,
  };
  fs.writeFileSync(path.join(dir, 'meta.json'), JSON.stringify(meta));
  index.push({ id: data.id, name: data.name });
  console.log(`${data.id}: terrain ${c.t.cols}x${c.t.rows}, surface ${c.sCols}x${c.sRows}, ${c.trees.length} trees`);
}
fs.writeFileSync(path.join(ROOT, 'godot', 'courses', 'index.json'), JSON.stringify(index));
