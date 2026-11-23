#!/usr/bin/env node
// Import a real golf course from OpenStreetMap + open elevation data into a GyroGolf course file.
//
//   node scripts/import-course.js --name "Old Course" --near 56.3433,-2.8030 --id st-andrews-old
//   node scripts/import-course.js --osm way/123456789 --id my-course
//
// Data sources:
//   * Course layout: OpenStreetMap via the Overpass API (golf=hole/tee/fairway/green/bunker/...).
//     © OpenStreetMap contributors, ODbL 1.0.
//   * Elevation: Mapzen/Tilezen "Terrarium" terrain tiles hosted on AWS Open Data.
//
// Output: courses/<id>.json

import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { PNG } from 'pngjs';
import { makeProjection, centroid, dist2d, pointInPolygon, polygonArea } from '../shared/geo.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const OVERPASS = process.env.OVERPASS_URL ?? 'https://overpass-api.de/api/interpreter';
const TILE_URL = process.env.TERRAIN_TILES ?? 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png';

function parseArgs(argv) {
  const out = {};
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const k = a.slice(2);
      const v = argv[i + 1] && !argv[i + 1].startsWith('--') ? argv[++i] : true;
      out[k] = v;
    }
  }
  return out;
}

async function overpass(query) {
  for (let attempt = 0; attempt < 4; attempt++) {
    const res = await fetch(OVERPASS, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded', 'user-agent': 'GyroGolf-course-importer/0.1' },
      body: 'data=' + encodeURIComponent(query),
    }).catch((e) => ({ ok: false, status: 0, statusText: e.message }));
    if (res.ok) return res.json();
    if (res.status === 429 || res.status === 504 || res.status === 0) {
      await new Promise((r) => setTimeout(r, 4000 * (attempt + 1)));
      continue;
    }
    throw new Error(`Overpass error ${res.status} ${res.statusText}`);
  }
  throw new Error('Overpass unavailable after retries');
}

// ---------- geometry assembly ----------

/** Join open way segments into closed rings (for multipolygon relations). */
function joinWays(segments) {
  const rings = [];
  const pool = segments.map((s) => s.slice());
  while (pool.length) {
    let ring = pool.shift();
    let guard = 0;
    while (!samePt(ring[0], ring[ring.length - 1]) && guard++ < 10000) {
      const end = ring[ring.length - 1];
      const i = pool.findIndex((s) => samePt(s[0], end) || samePt(s[s.length - 1], end));
      if (i < 0) break;
      let seg = pool.splice(i, 1)[0];
      if (!samePt(seg[0], end)) seg = seg.reverse();
      ring = ring.concat(seg.slice(1));
    }
    if (ring.length >= 4) rings.push(ring);
  }
  return rings;
}
const samePt = (a, b) => a && b && Math.abs(a.lat - b.lat) < 1e-9 && Math.abs(a.lon - b.lon) < 1e-9;

function elementRings(el) {
  if (el.type === 'way' && el.geometry) return { outer: [el.geometry], inner: [] };
  if (el.type === 'relation' && el.members) {
    const outer = el.members.filter((m) => m.type === 'way' && m.role !== 'inner' && m.geometry).map((m) => m.geometry);
    const inner = el.members.filter((m) => m.type === 'way' && m.role === 'inner' && m.geometry).map((m) => m.geometry);
    return { outer: joinWays(outer), inner: joinWays(inner) };
  }
  return { outer: [], inner: [] };
}

function classify(tags) {
  const g = tags.golf;
  if (g === 'fairway') return 'fairway';
  if (g === 'green') return 'green';
  if (g === 'tee') return 'tee';
  if (g === 'bunker') return 'bunker';
  if (g === 'water_hazard' || g === 'lateral_water_hazard') return 'water';
  if (g === 'rough') return 'rough';
  if (g === 'driving_range') return null;
  if (g === 'cartpath' || g === 'path') return 'path';
  if (tags.natural === 'water' || tags.water || tags.waterway === 'riverbank') return 'water';
  if (tags.natural === 'wood' || tags.landuse === 'forest') return 'woods';
  if (tags.natural === 'scrub' || tags.natural === 'heath') return 'deep_rough';
  if (tags.natural === 'sand' || tags.natural === 'beach') return 'bunker';
  return null;
}

// ---------- elevation ----------

const tileCache = new Map();
async function getTile(z, x, y) {
  const key = `${z}/${x}/${y}`;
  if (tileCache.has(key)) return tileCache.get(key);
  const p = (async () => {
    const url = TILE_URL.replace('{z}', z).replace('{x}', x).replace('{y}', y);
    const res = await fetch(url);
    if (!res.ok) throw new Error(`terrain tile ${key}: ${res.status}`);
    const buf = Buffer.from(await res.arrayBuffer());
    const png = PNG.sync.read(buf);
    const h = new Float32Array(256 * 256);
    for (let i = 0; i < 256 * 256; i++) {
      const r = png.data[i * 4], g = png.data[i * 4 + 1], b = png.data[i * 4 + 2];
      h[i] = r * 256 + g + b / 256 - 32768;
    }
    return h;
  })();
  tileCache.set(key, p);
  return p;
}

async function elevationAt(lat, lon, z = 15) {
  const n = 2 ** z;
  const xf = ((lon + 180) / 360) * n * 256;
  const latR = (lat * Math.PI) / 180;
  const yf = ((1 - Math.log(Math.tan(latR) + 1 / Math.cos(latR)) / Math.PI) / 2) * n * 256;
  const px = xf - 0.5, py = yf - 0.5;
  const x0 = Math.floor(px), y0 = Math.floor(py);
  const fx = px - x0, fy = py - y0;
  const sample = async (X, Y) => {
    const tx = Math.floor(X / 256), ty = Math.floor(Y / 256);
    const t = await getTile(z, tx, ty);
    return t[(Y - ty * 256) * 256 + (X - tx * 256)];
  };
  const [a, b, c, d] = await Promise.all([sample(x0, y0), sample(x0 + 1, y0), sample(x0, y0 + 1), sample(x0 + 1, y0 + 1)]);
  return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy;
}

// ---------- main ----------

/**
 * Import a course. args: { id, osm?: 'way/123', near?: 'lat,lon', name?, cell?, stimp?, out?, title?, location?, country? }
 * log: progress callback. Returns { file, course }.
 */
export async function importCourse(args, log = console.log) {
  if (!args.id || (!args.osm && !args.near)) throw new Error('importCourse needs an id and either osm or near');
  if (!/^[a-z0-9_-]+$/i.test(String(args.id))) throw new Error('id may only contain letters, numbers, - and _');

  // 1) Find the course boundary.
  let boundaryQuery;
  if (args.osm) {
    const [type, id] = String(args.osm).split('/');
    boundaryQuery = `[out:json][timeout:90];${type}(${id});out geom;`;
  } else {
    const [lat, lon] = String(args.near).split(',').map(Number);
    const nameFilter = args.name ? `["name"~"${String(args.name).replace(/"/g, '')}",i]` : '';
    boundaryQuery = `[out:json][timeout:90];(way["leisure"="golf_course"]${nameFilter}(around:4000,${lat},${lon});relation["leisure"="golf_course"]${nameFilter}(around:4000,${lat},${lon}););out geom;`;
  }
  log('Finding course boundary…');
  const bRes = await overpass(boundaryQuery);
  if (!bRes.elements.length) throw new Error('No leisure=golf_course found. Try --osm with an explicit id.');
  // Pick the largest matching course.
  let best = null;
  for (const el of bRes.elements) {
    const { outer } = elementRings(el);
    const area = outer.reduce((s, r) => s + polygonArea(r.map((p) => [p.lon, p.lat])), 0);
    if (!best || area > best.area) best = { el, area, outer };
  }
  const courseEl = best.el;
  const cname = args.title ?? courseEl.tags?.name ?? args.name ?? args.id;
  log(`Course: ${cname} (${courseEl.type}/${courseEl.id})`);

  let s = 90, w = 180, n = -90, e = -180;
  for (const r of best.outer) for (const p of r) { s = Math.min(s, p.lat); n = Math.max(n, p.lat); w = Math.min(w, p.lon); e = Math.max(e, p.lon); }
  const padLat = 0.0012, padLon = 0.002;
  const bbox = `${s - padLat},${w - padLon},${n + padLat},${e + padLon}`;

  // 2) Everything golf-ish inside the bbox.
  log('Downloading course features…');
  const fq = `[out:json][timeout:180];(
    nwr["golf"](${bbox});
    way["natural"~"^(water|wood|scrub|heath|sand|beach)$"](${bbox});
    relation["natural"~"^(water|wood|scrub|heath)$"](${bbox});
    way["landuse"="forest"](${bbox});
    relation["landuse"="forest"](${bbox});
    node["natural"="tree"](${bbox});
  );out geom;`;
  const fRes = await overpass(fq);

  const origin = { lat: (s + n) / 2, lon: (w + e) / 2 };
  const proj = makeProjection(origin.lat, origin.lon);
  const toXY = (g) => g.map((p) => proj.toLocal(p.lat, p.lon).map((v) => Math.round(v * 100) / 100));

  const features = [];
  for (const r of best.outer) features.push({ type: 'boundary', rings: [toXY(r)] });

  const holeLines = [];
  const pins = [];
  const trees = [];
  for (const el of fRes.elements) {
    const tags = el.tags ?? {};
    if (tags.golf === 'hole' && el.type === 'way' && el.geometry) {
      holeLines.push({ tags, line: toXY(el.geometry) });
      continue;
    }
    if (tags.golf === 'pin' && el.type === 'node') { pins.push(proj.toLocal(el.lat, el.lon)); continue; }
    if (tags.natural === 'tree' && el.type === 'node') {
      const h = parseFloat(tags.height) || 12;
      trees.push([...proj.toLocal(el.lat, el.lon).map((v) => Math.round(v * 10) / 10), h]);
      continue;
    }
    const type = classify(tags);
    if (!type) continue;
    const { outer, inner } = elementRings(el);
    const closed = outer.filter((r) => r.length >= 4 && samePt(r[0], r[r.length - 1]));
    if (!closed.length) continue;
    for (const r of closed) {
      const ring = toXY(r);
      const holes = inner.map(toXY).filter((h) => pointInPolygon(h[0][0], h[0][1], ring));
      features.push({ type, rings: [ring, ...holes], ...(tags.ref ? { ref: tags.ref } : {}) });
    }
  }

  // 3) Build holes from golf=hole lines (tee -> green centre line).
  const greens = features.filter((f) => f.type === 'green');
  const tees = features.filter((f) => f.type === 'tee');
  const holes = [];
  for (const hl of holeLines) {
    const number = parseInt(hl.tags.ref, 10);
    if (!number) continue;
    const line = hl.line;
    const start = line[0];
    const end = line[line.length - 1];
    const green = nearestFeature(greens, end, 60);
    let pin = end;
    if (green) {
      const inGreen = pins.find((p) => pointInPolygon(p[0], p[1], green.rings[0]));
      pin = inGreen ?? (pointInPolygon(end[0], end[1], green.rings[0]) ? end : centroid(green.rings[0]));
    }
    // All tee boxes near the start of the hole line; the back-most is the championship tee.
    const teeBoxes = tees
      .map((t) => ({ t, c: centroid(t.rings[0]) }))
      .filter((o) => dist2d(o.c, start) < 80)
      .sort((a, b) => dist2d(b.c, pin) - dist2d(a.c, pin))
      .map((o) => o.c.map((v) => Math.round(v * 100) / 100));
    const teesOut = teeBoxes.length ? teeBoxes : [start];
    holes.push({
      number,
      par: parseInt(hl.tags.par, 10) || guessPar(dist2d(teesOut[0], pin)),
      handicap: parseInt(hl.tags.handicap, 10) || null,
      name: hl.tags.name ?? null,
      tees: teesOut,
      pin: pin.map((v) => Math.round(v * 100) / 100),
      line,
      lengthM: Math.round(polylineLength([teesOut[0], ...line.slice(1, -1), pin])),
    });
  }
  holes.sort((a, b) => a.number - b.number);
  // Deduplicate holes sharing a number (some courses map multiple loops); keep the first.
  const seen = new Set();
  const uniqueHoles = holes.filter((h) => (seen.has(h.number) ? false : seen.add(h.number)));
  if (!uniqueHoles.length) throw new Error('No golf=hole ways with ref numbers found — the course is not mapped in enough detail.');
  log(`Holes: ${uniqueHoles.map((h) => `${h.number}(par ${h.par}, ${h.lengthM} m)`).join(' ')}`);

  // 4) Bounds & elevation grid.
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  for (const f of features) for (const r of f.rings) for (const [x, y] of r) {
    if (f.type !== 'boundary' && f.type !== 'woods' && f.type !== 'water' && f.type !== 'deep_rough') continue;
    minX = Math.min(minX, x); maxX = Math.max(maxX, x); minY = Math.min(minY, y); maxY = Math.max(maxY, y);
  }
  for (const f of features.filter((f) => f.type === 'boundary')) for (const r of f.rings) for (const [x, y] of r) {
    minX = Math.min(minX, x); maxX = Math.max(maxX, x); minY = Math.min(minY, y); maxY = Math.max(maxY, y);
  }
  // Clip far-flung woods/water to the boundary plus a margin.
  const bnd = features.filter((f) => f.type === 'boundary').flatMap((f) => f.rings.flat());
  if (bnd.length) {
    minX = Math.min(...bnd.map((p) => p[0])) - 80; maxX = Math.max(...bnd.map((p) => p[0])) + 80;
    minY = Math.min(...bnd.map((p) => p[1])) - 80; maxY = Math.max(...bnd.map((p) => p[1])) + 80;
  }
  const cell = Number(args.cell ?? 3);
  const cols = Math.ceil((maxX - minX) / cell) + 1;
  const rows = Math.ceil((maxY - minY) / cell) + 1;
  log(`Sampling elevation: ${cols}×${rows} grid at ${cell} m…`);
  const heights = new Array(cols * rows);
  for (let r = 0; r < rows; r++) {
    const batch = [];
    for (let c = 0; c < cols; c++) {
      const [lat, lon] = proj.toLatLon(minX + c * cell, minY + r * cell);
      batch.push(elevationAt(lat, lon));
    }
    const vals = await Promise.all(batch);
    for (let c = 0; c < cols; c++) heights[r * cols + c] = vals[c];
    if (r % 50 === 0) log(`Elevation ${Math.round((r / rows) * 100)}%`);
  }
  const base = Math.min(...heights);
  const rel = heights.map((h) => Math.round((h - base) * 100) / 100);

  const out = {
    id: args.id,
    name: cname,
    location: args.location ?? courseEl.tags?.['addr:city'] ?? null,
    country: args.country ?? courseEl.tags?.['addr:country'] ?? null,
    osm: `${courseEl.type}/${courseEl.id}`,
    attribution: 'Course data © OpenStreetMap contributors (ODbL). Elevation: Terrarium terrain tiles (Mapzen/AWS Open Data).',
    importedAt: new Date().toISOString(),
    origin,
    baseAltitude: Math.round(base * 10) / 10,
    greenSpeed: Number(args.stimp ?? 10),
    bounds: { minX, minY, maxX, maxY },
    terrain: { cellSize: cell, cols, rows, minX, minY, heights: rel },
    features: features.map((f) => ({ ...f, rings: f.rings.map((r) => clipRing(r, minX, minY, maxX, maxY)) })),
    trees: trees.filter(([x, y]) => x > minX && x < maxX && y > minY && y < maxY),
    holes: uniqueHoles,
  };
  const file = args.out ? path.resolve(String(args.out)) : path.join(__dirname, '..', 'courses', `${args.id}.json`);
  await fs.writeFile(file, JSON.stringify(out));
  log(`Wrote ${file} (${(JSON.stringify(out).length / 1e6).toFixed(1)} MB)`);
  return { file, course: out };
}

function clipRing(r, minX, minY, maxX, maxY) {
  return r.map(([x, y]) => [Math.max(minX, Math.min(maxX, x)), Math.max(minY, Math.min(maxY, y))]);
}

function nearestFeature(list, pt, maxD) {
  let best = null, bd = maxD;
  for (const f of list) {
    if (pointInPolygon(pt[0], pt[1], f.rings[0])) return f;
    const d = dist2d(centroid(f.rings[0]), pt);
    if (d < bd) { bd = d; best = f; }
  }
  return best;
}

function polylineLength(pts) {
  let l = 0;
  for (let i = 1; i < pts.length; i++) l += dist2d(pts[i - 1], pts[i]);
  return l;
}

function guessPar(m) {
  return m < 230 ? 3 : m < 430 ? 4 : 5;
}

// CLI entry point.
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = parseArgs(process.argv);
  if (!args.id || (!args.osm && !args.near)) {
    console.log('Usage: import-course.js --id <slug> (--osm way/123 | --near lat,lon [--name "Course name"]) [--cell 3] [--stimp 10]');
    process.exit(1);
  }
  importCourse(args).catch((e) => { console.error(e.message); process.exit(1); });
}
