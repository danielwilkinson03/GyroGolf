// Course importer: OpenStreetMap (Overpass API) + Terrarium elevation tiles -> GyroGolf course JSON.
// Environment-agnostic: the caller supplies network access and PNG decoding, so the same code runs
// in the Node CLI (scripts/import-course.js) and inside the TV app's WebView.
//
// Data: course layout © OpenStreetMap contributors (ODbL 1.0); elevation from Mapzen/Tilezen
// Terrarium tiles on AWS Open Data.

import { makeProjection, centroid, dist2d, pointInPolygon, polygonArea } from './geo.js';

export const DEFAULT_OVERPASS = 'https://overpass-api.de/api/interpreter';
// Public Overpass mirrors, tried in turn when one is down or overloaded (build 8 hit HTTP 502).
export const OVERPASS_MIRRORS = [
  DEFAULT_OVERPASS,
  'https://overpass.kumi.systems/api/interpreter',
  'https://overpass.private.coffee/api/interpreter',
];
export const DEFAULT_TILES = 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png';
export const DEFAULT_NOMINATIM = 'https://nominatim.openstreetmap.org/search';

/**
 * deps:
 *   fetchText(url) -> Promise<string>          (throws with err.status on HTTP errors)
 *   fetchBytes(url) -> Promise<Uint8Array>
 *   decodePng(bytes) -> Promise<{ width, height, data: RGBA bytes }>
 *   overpassUrl?, tileUrl?, log?(line), yield?() -> Promise (let the UI breathe)
 */
export async function overpass(deps, query) {
  const bases = deps.overpassUrl ? [deps.overpassUrl] : OVERPASS_MIRRORS;
  const errors = [];
  for (let round = 0; round < 2; round++) {
    for (const base of bases) {
      try {
        const text = await deps.fetchText(`${base}?data=${encodeURIComponent(query)}`);
        return JSON.parse(text);
      } catch (e) {
        errors.push(`${new URL(base).hostname}: ${e.message}`);
        // A bad query (400) fails the same everywhere; anything else, try the next server.
        if (e.status === 400) throw new Error(`OpenStreetMap (Overpass) request failed: ${e.message}`);
        deps.log?.(`Map server ${new URL(base).hostname} busy (${e.status ?? e.message}) — trying another…`);
        await new Promise((r) => setTimeout(r, deps.retryDelayMs ?? 1500));
      }
    }
  }
  throw new Error(`OpenStreetMap (Overpass) request failed on every server: ${errors.slice(-bases.length).join('; ')}`);
}

/** Search OpenStreetMap (Nominatim) for golf courses by name. */
export async function searchCourses(q, deps) {
  q = String(q).trim().slice(0, 120);
  if (q.length < 3) return [];
  const p = new URLSearchParams({ q: /golf/i.test(q) ? q : `${q} golf`, format: 'jsonv2', limit: '10', addressdetails: '1' });
  const list = JSON.parse(await deps.fetchText(`${deps.nominatimUrl ?? DEFAULT_NOMINATIM}?${p}`));
  return list
    .filter((r) => r.type === 'golf_course' || (r.category === 'leisure' && /golf/i.test(r.display_name)))
    .filter((r) => r.osm_type === 'way' || r.osm_type === 'relation')
    .map((r) => ({
      osm: `${r.osm_type}/${r.osm_id}`,
      name: r.name || r.display_name.split(',')[0],
      place: [r.address?.town ?? r.address?.city ?? r.address?.village, r.address?.country].filter(Boolean).join(', '),
      lat: Number(r.lat), lon: Number(r.lon),
    }));
}

export function slugify(s) {
  return String(s).toLowerCase().normalize('NFKD').replace(/[^\w\s-]/g, '').trim().replace(/[\s_]+/g, '-').slice(0, 48) || 'course';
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
  // Golf courses often map tree areas as landcover=trees rather than natural=wood.
  if (tags.natural === 'wood' || tags.landuse === 'forest' || tags.landcover === 'trees') return 'woods';
  if (tags.natural === 'scrub' || tags.natural === 'heath') return 'deep_rough';
  if (tags.natural === 'sand' || tags.natural === 'beach') return 'bunker';
  return null;
}

// ---------- elevation ----------

const Z = 15;
function lonLatToPixel(lat, lon) {
  const n = 2 ** Z;
  const latR = (lat * Math.PI) / 180;
  return [((lon + 180) / 360) * n * 256, ((1 - Math.log(Math.tan(latR) + 1 / Math.cos(latR)) / Math.PI) / 2) * n * 256];
}

/** Download every terrain tile covering the corners' box, then return a synchronous sampler. */
async function loadTerrain(deps, corners, log) {
  const px = corners.map(([lat, lon]) => lonLatToPixel(lat, lon));
  const tx0 = Math.floor((Math.min(px[0][0], px[1][0]) - 2) / 256), tx1 = Math.floor((Math.max(px[0][0], px[1][0]) + 2) / 256);
  const ty0 = Math.floor((Math.min(px[0][1], px[1][1]) - 2) / 256), ty1 = Math.floor((Math.max(px[0][1], px[1][1]) + 2) / 256);
  const jobs = [];
  for (let ty = ty0; ty <= ty1; ty++) for (let tx = tx0; tx <= tx1; tx++) jobs.push([tx, ty]);
  if (jobs.length > 400) throw new Error('Course area is too large to import');
  const tiles = new Map();
  const tpl = deps.tileUrl ?? DEFAULT_TILES;
  let done = 0;
  const worker = async () => {
    while (jobs.length) {
      const [tx, ty] = jobs.shift();
      const bytes = await deps.fetchBytes(tpl.replace('{z}', Z).replace('{x}', tx).replace('{y}', ty));
      const png = await deps.decodePng(bytes);
      const h = new Float32Array(256 * 256);
      for (let i = 0; i < 256 * 256; i++) {
        h[i] = png.data[i * 4] * 256 + png.data[i * 4 + 1] + png.data[i * 4 + 2] / 256 - 32768;
      }
      tiles.set(`${tx}/${ty}`, h);
      done++;
    }
  };
  const total = jobs.length;
  log(`Downloading ${total} terrain tiles…`);
  await Promise.all(Array.from({ length: Math.min(6, total) }, worker));
  log(`Terrain tiles: ${done}/${total}`);
  const at = (X, Y) => {
    const tx = Math.floor(X / 256), ty = Math.floor(Y / 256);
    const t = tiles.get(`${tx}/${ty}`);
    return t ? t[(Y - ty * 256) * 256 + (X - tx * 256)] : 0;
  };
  return (lat, lon) => {
    const [xf, yf] = lonLatToPixel(lat, lon);
    const pxx = xf - 0.5, pyy = yf - 0.5;
    const x0 = Math.floor(pxx), y0 = Math.floor(pyy);
    const fx = pxx - x0, fy = pyy - y0;
    return (at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx) * (1 - fy) + (at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx) * fy;
  };
}

// ---------- main ----------

/**
 * Import a course. args: { id, osm?: 'way/123', near?: 'lat,lon', name?, cell?, stimp?, title?, location?, country? }
 * Returns the course object (see courses/*.json).
 */
export async function importCourse(args, deps) {
  const log = deps.log ?? (() => {});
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
  const bRes = await overpass(deps, boundaryQuery);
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
    way["natural"="tree_row"](${bbox});
    nwr["landcover"="trees"](${bbox});
  );out geom;`;
  const fRes = await overpass(deps, fq);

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
    if (tags.natural === 'tree_row' && el.type === 'way' && el.geometry) {
      // A line of trees: one every ~7 m along it.
      const pts = toXY(el.geometry);
      const h = parseFloat(tags.height) || 13;
      for (let i = 1; i < pts.length; i++) {
        const [ax, ay] = pts[i - 1], [bx, by] = pts[i];
        const L = Math.hypot(bx - ax, by - ay);
        for (let d = i === 1 ? 0 : 7; d < L; d += 7) trees.push([Math.round((ax + ((bx - ax) * d) / L) * 10) / 10, Math.round((ay + ((by - ay) * d) / L) * 10) / 10, h]);
      }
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
  const sampler = await loadTerrain(deps, [proj.toLatLon(minX, minY), proj.toLatLon(maxX, maxY)], log);
  const heights = new Float64Array(cols * rows);
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const [lat, lon] = proj.toLatLon(minX + c * cell, minY + r * cell);
      heights[r * cols + c] = sampler(lat, lon);
    }
    if (r % 40 === 0) { log(`Elevation ${Math.round((r / rows) * 100)}%`); await (deps.yield?.() ?? null); }
  }
  let base = Infinity;
  for (const h of heights) if (h < base) base = h;
  const rel = Array.from(heights, (h) => Math.round((h - base) * 100) / 100);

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
  log(`Imported ${cname}: ${uniqueHoles.length} holes`);
  return out;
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

