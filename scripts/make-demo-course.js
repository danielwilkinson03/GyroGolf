#!/usr/bin/env node
// Generates a small FICTIONAL 9-hole course so the game is playable offline and in tests.
// Real courses come from scripts/import-course.js (OpenStreetMap). This one is flagged demo:true.

import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { mulberry32 } from '../shared/physics.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rng = mulberry32(42);

// tee, (optional) dogleg, pin — local metres
const HOLES = [
  { par: 4, pts: [[0, 0], [20, 230], [-30, 370]] },
  { par: 3, pts: [[-80, 400], [-230, 470]] },
  { par: 5, pts: [[-260, 430], [-330, 200], [-420, -60]] },
  { par: 4, pts: [[-440, -110], [-300, -230], [-160, -300]] },
  { par: 3, pts: [[-120, -270], [20, -360]] },
  { par: 4, pts: [[60, -330], [230, -200], [300, -40]] },
  { par: 4, pts: [[330, 0], [370, 220], [300, 360]] },
  { par: 3, pts: [[260, 400], [120, 460]] },
  { par: 5, pts: [[80, 430], [160, 250], [140, 30], [60, -60]] },
];

function lerp(a, b, t) { return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]; }
function dist(a, b) { return Math.hypot(a[0] - b[0], a[1] - b[1]); }

function ellipse(c, rx, ry, rot, n = 28, wobble = 0.08) {
  const out = [];
  for (let i = 0; i < n; i++) {
    const a = (i / n) * Math.PI * 2;
    const k = 1 + (rng() - 0.5) * wobble;
    const x = Math.cos(a) * rx * k, y = Math.sin(a) * ry * k;
    out.push([c[0] + x * Math.cos(rot) - y * Math.sin(rot), c[1] + x * Math.sin(rot) + y * Math.cos(rot)]);
  }
  out.push(out[0]);
  return out.map((p) => p.map((v) => Math.round(v * 100) / 100));
}

/** Buffer a polyline into a polygon of varying width (sausage shape). */
function corridor(pts, width) {
  const left = [], right = [];
  const samples = [];
  for (let i = 0; i < pts.length - 1; i++) {
    const L = dist(pts[i], pts[i + 1]);
    const n = Math.max(2, Math.ceil(L / 12));
    for (let k = 0; k < n; k++) samples.push(lerp(pts[i], pts[i + 1], k / n));
  }
  samples.push(pts[pts.length - 1]);
  for (let i = 0; i < samples.length; i++) {
    const a = samples[Math.max(0, i - 1)], b = samples[Math.min(samples.length - 1, i + 1)];
    const dx = b[0] - a[0], dy = b[1] - a[1];
    const l = Math.hypot(dx, dy) || 1;
    const nx = -dy / l, ny = dx / l;
    const t = i / (samples.length - 1);
    const w = (width / 2) * (0.75 + 0.35 * Math.sin(t * Math.PI)) * (1 + (rng() - 0.5) * 0.15);
    left.push([samples[i][0] + nx * w, samples[i][1] + ny * w]);
    right.push([samples[i][0] - nx * w, samples[i][1] - ny * w]);
  }
  const ring = [...left, ...right.reverse()];
  ring.push(ring[0]);
  return ring.map((p) => p.map((v) => Math.round(v * 100) / 100));
}

function polyLen(pts) { let l = 0; for (let i = 1; i < pts.length; i++) l += dist(pts[i - 1], pts[i]); return l; }

const features = [];
const holes = [];
const greensInfo = [];
const teesInfo = [];
HOLES.forEach((h, i) => {
  const tee = h.pts[0];
  const pin = h.pts[h.pts.length - 1];
  const prev = h.pts[h.pts.length - 2];
  const dir = Math.atan2(pin[1] - prev[1], pin[0] - prev[0]);
  const ux = Math.cos(dir), uy = Math.sin(dir);
  const greenC = [pin[0] + ux * 3, pin[1] + uy * 3];
  features.push({ type: 'green', rings: [ellipse(greenC, 17 + rng() * 5, 13 + rng() * 4, dir)] });
  greensInfo.push({ c: greenC, dir });
  // Tees: back + forward tee boxes
  const tdir = Math.atan2(h.pts[1][1] - tee[1], h.pts[1][0] - tee[0]);
  const fwdTee = [tee[0] + Math.cos(tdir) * 25, tee[1] + Math.sin(tdir) * 25];
  for (const t of [tee, fwdTee]) features.push({ type: 'tee', rings: [ellipse(t, 9, 5, tdir, 12, 0)] });
  teesInfo.push(tee, fwdTee);
  if (h.par > 3) {
    // Fairway from ~ 60% of the way to the first landing area up to the green front.
    const L = polyLen(h.pts);
    const startT = Math.min(0.35, 70 / L);
    const fpts = [lerp(h.pts[0], h.pts[1], startT), ...h.pts.slice(1, -1), [pin[0] - ux * 22, pin[1] - uy * 22]];
    features.push({ type: 'fairway', rings: [corridor(fpts, 34)] });
    // Fairway bunkers near the landing zone (~ 230 m from tee).
    const land = h.pts.length > 2 ? h.pts[1] : lerp(tee, pin, 0.6);
    const side = rng() < 0.5 ? 1 : -1;
    features.push({ type: 'bunker', rings: [ellipse([land[0] + side * 20 * -uy, land[1] + side * 20 * ux], 9, 5, dir + 0.4)] });
  }
  // Greenside bunkers.
  for (const s of [1, -1]) {
    if (rng() < 0.75) {
      const bx = greenC[0] - ux * 6 + s * -uy * 22, by = greenC[1] - uy * 6 + s * ux * 22;
      features.push({ type: 'bunker', rings: [ellipse([bx, by], 7 + rng() * 3, 4 + rng() * 2, dir + s * 0.6)] });
    }
  }
  holes.push({
    number: i + 1,
    par: h.par,
    handicap: [5, 9, 1, 3, 7, 4, 2, 8, 6][i],
    name: null,
    tees: [tee, fwdTee],
    pin,
    line: h.pts,
    lengthM: Math.round(polyLen(h.pts)),
  });
});

// Water: a pond guarding hole 2's green and a burn crossing hole 6.
features.push({ type: 'water', rings: [ellipse([-175, 430], 26, 14, 0.4, 24, 0.2)] });
features.push({ type: 'water', rings: [corridor([[110, -330], [180, -250], [250, -240]], 9)] });
// Woods between holes.
const woods = [[-150, 200], [200, 150], [-250, -200], [100, -150], [-450, 250]];
for (const w of woods) features.push({ type: 'woods', rings: [ellipse(w, 50 + rng() * 25, 35 + rng() * 25, rng() * 3, 18, 0.35)] });

// Boundary.
const minX = -560, maxX = 480, minY = -460, maxY = 560;
features.unshift({ type: 'boundary', rings: [[[minX + 40, minY + 40], [maxX - 40, minY + 40], [maxX - 40, maxY - 40], [minX + 40, maxY - 40], [minX + 40, minY + 40]]] });

// Scattered individual trees near fairways (outside play corridors).
const trees = [];
for (let i = 0; i < 260; i++) {
  const x = minX + 60 + rng() * (maxX - minX - 120), y = minY + 60 + rng() * (maxY - minY - 120);
  const nearHole = HOLES.some((h) => {
    for (let k = 0; k < h.pts.length - 1; k++) {
      const a = h.pts[k], b = h.pts[k + 1];
      const L2 = (b[0] - a[0]) ** 2 + (b[1] - a[1]) ** 2;
      const t = Math.max(0, Math.min(1, ((x - a[0]) * (b[0] - a[0]) + (y - a[1]) * (b[1] - a[1])) / L2));
      if (dist([x, y], lerp(a, b, t)) < 38) return true;
    }
    return false;
  });
  if (!nearHole) trees.push([Math.round(x * 10) / 10, Math.round(y * 10) / 10, Math.round(9 + rng() * 10)]);
}

// Heightmap: rolling terrain, flattened tees, gently tilted greens with soft undulations.
const cell = 3;
const cols = Math.ceil((maxX - minX) / cell) + 1;
const rows = Math.ceil((maxY - minY) / cell) + 1;
const heights = new Array(cols * rows);
function rawHeight(x, y) {
  return 8 * Math.sin(x / 140 + 0.5) * Math.cos(y / 170) + 4 * Math.sin((x + y) / 75) + 2.2 * Math.cos(x / 41 - y / 57) + 0.012 * y + 12;
}
for (let r = 0; r < rows; r++) for (let c = 0; c < cols; c++) {
  const x = minX + c * cell, y = minY + r * cell;
  let h = rawHeight(x, y);
  for (const t of teesInfo) {
    const d = dist([x, y], t);
    const k = Math.max(0, Math.min(1, (d - 10) / 12));
    h = rawHeight(t[0], t[1]) + 0.6 + (h - rawHeight(t[0], t[1]) - 0.6) * k;
  }
  for (const g of greensInfo) {
    const d = dist([x, y], g.c);
    if (d < 34) {
      const gh = rawHeight(g.c[0], g.c[1]);
      const tilt = ((x - g.c[0]) * Math.cos(g.dir) + (y - g.c[1]) * Math.sin(g.dir)) * 0.018; // back-to-front slope
      const und = 0.25 * Math.sin((x - g.c[0]) / 6) * Math.cos((y - g.c[1]) / 7);
      const target = gh + tilt + und;
      const k = Math.max(0, Math.min(1, (d - 20) / 14));
      h = target + (h - target) * k;
    }
  }
  heights[r * cols + c] = h;
}
const base = Math.min(...heights);
const course = {
  id: 'gyrogolf-links-demo',
  name: 'GyroGolf Links (demo)',
  demo: true,
  location: 'Fictional practice course',
  country: null,
  attribution: 'Procedurally generated demo course — not a real place.',
  origin: { lat: 51.5, lon: -1.0 },
  baseAltitude: 60,
  greenSpeed: 10,
  bounds: { minX, minY, maxX, maxY },
  terrain: { cellSize: cell, cols, rows, minX, minY, heights: heights.map((h) => Math.round((h - base) * 100) / 100) },
  features,
  trees,
  holes,
};
const out = path.join(__dirname, '..', 'courses', `${course.id}.json`);
await fs.writeFile(out, JSON.stringify(course));
console.log(`Wrote ${out}: ${holes.length} holes, par ${holes.reduce((s, h) => s + h.par, 0)}, ${trees.length} trees`);
