// Runtime course model built from an imported course JSON (see scripts/import-course.js).
// Provides the terrain interface the physics needs: heightAt, normalAt, surfaceAt, treeHeightAt.

export const SURF = {
  out: 0, rough: 1, woods: 2, fairway: 3, tee: 4, fringe: 5, green: 6, bunker: 7, water: 8, path: 9, deep_rough: 10,
};
export const SURF_NAMES = Object.fromEntries(Object.entries(SURF).map(([k, v]) => [v, k]));

// Painting order: later wins.
const PAINT_ORDER = ['rough', 'deep_rough', 'woods', 'fairway', 'path', 'tee', 'green', 'bunker', 'water'];

function mulberry(a) {
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export class Course {
  constructor(data, opts = {}) {
    this.data = data;
    this.name = data.name;
    this.holes = data.holes;
    this.baseAltitude = data.baseAltitude ?? 0;
    this.greenSpeed = opts.greenSpeed ?? data.greenSpeed ?? 10;
    const t = data.terrain;
    this.t = t;
    // Always a private copy: sculpting must not leak into the source data.
    this.heights = Float32Array.from(t.heights);
    this.res = opts.surfaceRes ?? 1; // metres per surface cell
    this.buildSurfaceGrid();
    if (opts.sculpt !== false) this.sculpt();
    this.buildTreeIndex();
  }

  // ---------- generated detail ----------
  /**
   * Open elevation data (10–30 m) is too coarse to show how a golf course is shaped, so add the
   * shaping every course has, guided by the mapped features: sunken bunkers with a raised lip,
   * greens lifted and smoothed with gentle undulation, flattened raised tee boxes and water sitting
   * below its banks. Deterministic per course, and physics uses the same heights as the renderer.
   */
  sculpt() {
    const t = this.t, cs = t.cellSize, cols = t.cols, rows = t.rows, n = cols * rows;
    const bunker = new Float32Array(n), green = new Float32Array(n), tee = new Float32Array(n), water = new Float32Array(n);
    const offs = [-cs / 3, 0, cs / 3];
    for (let r = 0; r < rows; r++) {
      for (let c = 0; c < cols; c++) {
        const x = t.minX + c * cs, y = t.minY + r * cs;
        let b = 0, g = 0, te = 0, w = 0;
        for (const dy of offs) for (const dx of offs) {
          const code = this.surfaceCodeAt(x + dx, y + dy);
          if (code === SURF.bunker) b++;
          else if (code === SURF.green || code === SURF.fringe) g++;
          else if (code === SURF.tee) te++;
          else if (code === SURF.water) w++;
        }
        const i = r * cols + c;
        bunker[i] = b / 9; green[i] = g / 9; tee[i] = te / 9; water[i] = w / 9;
      }
    }
    const blur = (m) => {
      const o = new Float32Array(n);
      for (let r = 0; r < rows; r++) for (let c = 0; c < cols; c++) {
        let s = 0, k = 0;
        for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
          const rr = r + dr, cc = c + dc;
          if (rr < 0 || cc < 0 || rr >= rows || cc >= cols) continue;
          s += m[rr * cols + cc]; k++;
        }
        o[r * cols + c] = s / k;
      }
      return o;
    };
    const h = this.heights;
    // Smooth the DEM under greens and tees (removes data noise) before shaping them.
    // Smooth only the masked cells (greens/tees are a tiny part of the course).
    const smoothWhere = (mask, passes, strength) => {
      const idx = [];
      for (let i = 0; i < n; i++) if (mask[i] > 0) idx.push(i);
      const tmp = new Float32Array(idx.length);
      for (let p = 0; p < passes; p++) {
        idx.forEach((i, k) => {
          const r = (i / cols) | 0, c = i - r * cols;
          let sum = 0, cnt = 0;
          for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
            const rr = r + dr, cc = c + dc;
            if (rr < 0 || cc < 0 || rr >= rows || cc >= cols) continue;
            sum += h[rr * cols + cc]; cnt++;
          }
          tmp[k] = h[i] + (sum / cnt - h[i]) * Math.min(1, mask[i] * strength);
        });
        idx.forEach((i, k) => { h[i] = tmp[k]; });
      }
    };
    const gB = blur(green), tB = blur(tee), bB = blur(bunker), wB = blur(water);
    smoothWhere(gB, 3, 1.5);
    smoothWhere(tB, 5, 2);
    let seed = 0;
    for (const ch of String(this.data.id ?? this.name ?? '')) seed = (seed * 31 + ch.charCodeAt(0)) >>> 0;
    const p1 = (seed % 628) / 100, p2 = ((seed >> 10) % 628) / 100;
    const ss = (v) => v * v * (3 - 2 * v);
    for (let r = 0; r < rows; r++) {
      for (let c = 0; c < cols; c++) {
        const i = r * cols + c;
        const x = t.minX + c * cs, y = t.minY + r * cs;
        const und = 0.06 * Math.sin(x / 6.3 + p1) * Math.cos(y / 7.1 + p2) + 0.02 * Math.sin((x + y) / 4.7 + p2); // ≤ ~1.5% slope
        let d = 0;
        d += gB[i] * (0.3 + und);                              // raised, gently rolling greens
        d += ss(Math.min(1, tB[i] * 1.4)) * 0.4;               // tee boxes stand proud
        d -= ss(Math.min(1, bB[i] * 1.6)) * 0.8;               // sunken bunkers…
        if (bunker[i] === 0 && bB[i] > 0.05) d += 0.18 * Math.min(1, bB[i] * 3); // …with a lip
        d -= ss(Math.min(1, wB[i] * 1.5)) * 0.7;               // water below its banks
        h[i] += d;
      }
    }
  }

  // ---------- terrain height ----------
  heightAt(x, y) {
    const t = this.t;
    let gx = (x - t.minX) / t.cellSize;
    let gy = (y - t.minY) / t.cellSize;
    gx = Math.max(0, Math.min(t.cols - 1.001, gx));
    gy = Math.max(0, Math.min(t.rows - 1.001, gy));
    const ix = Math.floor(gx), iy = Math.floor(gy);
    const fx = gx - ix, fy = gy - iy;
    const h = this.heights, c = t.cols;
    const a = h[iy * c + ix], b = h[iy * c + ix + 1];
    const d = h[(iy + 1) * c + ix], e = h[(iy + 1) * c + ix + 1];
    return (a * (1 - fx) + b * fx) * (1 - fy) + (d * (1 - fx) + e * fx) * fy;
  }

  normalAt(x, y) {
    const e = 0.5;
    const dzdx = (this.heightAt(x + e, y) - this.heightAt(x - e, y)) / (2 * e);
    const dzdy = (this.heightAt(x, y + e) - this.heightAt(x, y - e)) / (2 * e);
    const l = Math.hypot(dzdx, dzdy, 1);
    return [-dzdx / l, -dzdy / l, 1 / l];
  }

  // ---------- surfaces ----------
  buildSurfaceGrid() {
    const b = this.data.bounds;
    const res = this.res;
    this.sMinX = b.minX; this.sMinY = b.minY;
    this.sCols = Math.ceil((b.maxX - b.minX) / res) + 1;
    this.sRows = Math.ceil((b.maxY - b.minY) / res) + 1;
    const grid = new Uint8Array(this.sCols * this.sRows);
    const feats = this.data.features;
    const boundary = feats.filter((f) => f.type === 'boundary');
    if (boundary.length) {
      for (const f of boundary) this.fillRings(grid, f.rings, SURF.rough);
    } else grid.fill(SURF.rough);
    for (const type of PAINT_ORDER) {
      for (const f of feats) if (f.type === type) this.fillRings(grid, f.rings, SURF[type]);
    }
    // Fringe: a 1.5 m collar of shorter grass around every green.
    // Paint outward from green cells only (scanning the whole course for nearby green was the
    // slowest part of loading a big course on a TV).
    const collar = Math.max(1, Math.round(1.5 / res));
    const g = grid;
    const out = new Uint8Array(g);
    const C = this.sCols, R = this.sRows;
    for (let i = 0; i < g.length; i++) {
      if (g[i] !== SURF.green) continue;
      const y = (i / C) | 0, x = i - y * C;
      for (let dy = -collar; dy <= collar; dy++) {
        const yy = y + dy;
        if (yy < 0 || yy >= R) continue;
        for (let dx = -collar; dx <= collar; dx++) {
          const xx = x + dx;
          if (xx < 0 || xx >= C) continue;
          const j = yy * C + xx, v = g[j];
          if (v !== SURF.green && v !== SURF.bunker && v !== SURF.water && v !== SURF.out) out[j] = SURF.fringe;
        }
      }
    }
    this.surface = out;
  }

  /** Even-odd scanline fill of a polygon (with holes) into the grid. */
  fillRings(grid, rings, value) {
    const res = this.res;
    let minY = Infinity, maxY = -Infinity;
    for (const r of rings) for (const p of r) { if (p[1] < minY) minY = p[1]; if (p[1] > maxY) maxY = p[1]; }
    const r0 = Math.max(0, Math.floor((minY - this.sMinY) / res));
    const r1 = Math.min(this.sRows - 1, Math.ceil((maxY - this.sMinY) / res));
    const xs = [];
    for (let row = r0; row <= r1; row++) {
      const y = this.sMinY + row * res + 1e-7;
      xs.length = 0;
      for (const ring of rings) {
        for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
          const [xi, yi] = ring[i], [xj, yj] = ring[j];
          if ((yi > y) !== (yj > y)) xs.push(xi + ((y - yi) * (xj - xi)) / (yj - yi));
        }
      }
      xs.sort((a, b) => a - b);
      for (let k = 0; k + 1 < xs.length; k += 2) {
        const c0 = Math.max(0, Math.ceil((xs[k] - this.sMinX) / res));
        const c1 = Math.min(this.sCols - 1, Math.floor((xs[k + 1] - this.sMinX) / res));
        grid.fill(value, row * this.sCols + c0, row * this.sCols + c1 + 1);
      }
    }
  }

  surfaceCodeAt(x, y) {
    const c = Math.round((x - this.sMinX) / this.res);
    const r = Math.round((y - this.sMinY) / this.res);
    if (c < 0 || r < 0 || c >= this.sCols || r >= this.sRows) return SURF.out;
    return this.surface[r * this.sCols + c];
  }

  surfaceAt(x, y) {
    return SURF_NAMES[this.surfaceCodeAt(x, y)];
  }

  // ---------- trees ----------
  /**
   * The single list of trees used by BOTH physics and rendering (so you never hit a tree you can't
   * see): every mapped tree plus woodland filled at ~7 m spacing. Deterministic per course.
   * Each tree: { id, x, y, h (height m), w (canopy width m), kind (0 broadleaf, 1 conifer, 2 tall pine) }.
   */
  buildTreeIndex() {
    const rng = mulberry(3);
    const KIND_W = [0.85, 0.5, 0.55];
    const make = (x, y, h, kind) => {
      const hh = h * (0.9 + rng() * 0.2);
      return { x, y, h: hh, w: hh * KIND_W[kind] * (0.85 + rng() * 0.3), kind };
    };
    const list = (this.data.trees ?? []).map(([x, y, h]) => make(x, y, h ?? 12, Math.floor(rng() * 3)));
    const step = 7;
    for (let y = this.sMinY; y < this.sMinY + this.sRows * this.res; y += step) {
      for (let x = this.sMinX; x < this.sMinX + this.sCols * this.res; x += step) {
        const jx = x + (rng() - 0.5) * step, jy = y + (rng() - 0.5) * step;
        const keep = rng() < 0.75, h = 10 + rng() * 10, kind = Math.floor(rng() * 3);
        if (keep && this.surfaceCodeAt(jx, jy) === SURF.woods) list.push(make(jx, jy, h, kind));
      }
    }
    list.forEach((t, i) => { t.id = i; });
    this.trees = list;
    this.treeCell = 20;
    this.treeBuckets = new Map();
    for (const tr of this.trees) {
      const k = `${Math.floor(tr.x / this.treeCell)},${Math.floor(tr.y / this.treeCell)}`;
      if (!this.treeBuckets.has(k)) this.treeBuckets.set(k, []);
      this.treeBuckets.get(k).push(tr);
    }
  }

  /**
   * The tree a ball at (x, y), `z` metres above the ground, is inside — 'trunk' (lower part, close to
   * the stem) or 'canopy' (within the drawn crown) — or null. Only where a tree is actually drawn.
   */
  treeAt(x, y, z) {
    const cx = Math.floor(x / this.treeCell), cy = Math.floor(y / this.treeCell);
    for (let dx = -1; dx <= 1; dx++) for (let dy = -1; dy <= 1; dy++) {
      const b = this.treeBuckets.get(`${cx + dx},${cy + dy}`);
      if (!b) continue;
      for (const tr of b) {
        if (z > tr.h || z < 0) continue;
        const d = Math.hypot(tr.x - x, tr.y - y);
        const crownBottom = tr.h * (tr.kind === 2 ? 0.62 : tr.kind === 0 ? 0.3 : 0.12);
        if (d < 0.35 && z < crownBottom + 1) return { tree: tr, part: 'trunk' };
        // Crowns taper toward the top for conifers; broadleaf crowns are rounder.
        const rel = (z - crownBottom) / Math.max(1, tr.h - crownBottom);
        const radius = (tr.w / 2) * 0.85 * (tr.kind === 0 ? Math.sqrt(Math.max(0, 1 - (2 * rel - 1) ** 2)) : Math.max(0, 1 - rel));
        if (rel >= 0 && rel <= 1 && d < radius) return { tree: tr, part: 'canopy' };
      }
    }
    return null;
  }

  /** Legacy: canopy height if a tree crown is over (x, y), else 0. */
  treeHeightAt(x, y) {
    for (let z = 2; z < 25; z += 3) { const t = this.treeAt(x, y, z); if (t) return t.tree.h; }
    return 0;
  }

  /** Distance to the nearest tree trunk within maxR (Infinity if none). */
  nearestTrunk(x, y, maxR = 5) {
    const cx = Math.floor(x / this.treeCell), cy = Math.floor(y / this.treeCell);
    let best = Infinity;
    for (let dx = -1; dx <= 1; dx++) for (let dy = -1; dy <= 1; dy++) {
      for (const tr of this.treeBuckets.get(`${cx + dx},${cy + dy}`) ?? []) best = Math.min(best, Math.hypot(tr.x - x, tr.y - y));
    }
    return best <= maxR ? best : Infinity;
  }

  /**
   * Genuinely unplayable (worth a penalty drop): right up against a trunk, or so deep in a wood that
   * there's no open ground within 20 m. A bad lie under the trees is NOT unplayable — you play it.
   */
  isUnplayable(x, y) {
    if (this.nearestTrunk(x, y, 1.2) < 1.2) return true;
    if (this.surfaceCodeAt(x, y) !== SURF.woods) return false;
    return !this.findDrop(x, y, null, 20);
  }

  /** Number of trees whose trunk is within r metres. */
  treesNear(x, y, r) {
    const cx = Math.floor(x / this.treeCell), cy = Math.floor(y / this.treeCell);
    const span = Math.ceil(r / this.treeCell);
    let n = 0;
    for (let dx = -span; dx <= span; dx++) for (let dy = -span; dy <= span; dy++) {
      for (const tr of this.treeBuckets.get(`${cx + dx},${cy + dy}`) ?? []) if (Math.hypot(tr.x - x, tr.y - y) < r) n++;
    }
    return n;
  }

  /** In the trees: inside a mapped wood, or among a cluster of mapped trees (3+ within 8 m). */
  inTrees(x, y) {
    return this.surfaceCodeAt(x, y) === SURF.woods || this.treesNear(x, y, 8) >= 3;
  }

  /** In-bounds, playable ground (not water, the trees or out of bounds) — where a drop may be taken. */
  isDropSpot(x, y) {
    const c = this.surfaceCodeAt(x, y);
    return c !== SURF.out && c !== SURF.water && c !== SURF.woods && c !== SURF.bunker && c !== SURF.green && this.nearestTrunk(x, y, 3) > 2.5;
  }

  /**
   * Nearest drop spot to (x, y) within maxR metres, preferring spots no nearer the hole than `ref`.
   * Returns [x, y, z] or null.
   */
  findDrop(x, y, pin, maxR = 45, ref = [x, y]) {
    const refD = pin ? Math.hypot(ref[0] - pin[0], ref[1] - pin[1]) : 0;
    let fallback = null;
    for (let r = 0; r <= maxR; r += 1) {
      const steps = Math.max(1, Math.round(r * 1.5));
      for (let k = 0; k < steps; k++) {
        const a = (k / steps) * Math.PI * 2;
        const px = x + Math.cos(a) * r, py = y + Math.sin(a) * r;
        if (!this.isDropSpot(px, py)) continue;
        const spot = [px, py, this.heightAt(px, py)];
        if (!pin || Math.hypot(px - pin[0], py - pin[1]) >= refD - 0.5) return spot;
        fallback ??= spot;
      }
    }
    return fallback;
  }

  // ---------- holes ----------
  hole(n) { return this.holes.find((h) => h.number === n) ?? this.holes[n - 1]; }
}

/** Small summary of a course for menus (keep in sync with what the lobby shows). */
export function courseMeta(d) {
  return {
    id: d.id, name: d.name, location: d.location ?? null, country: d.country ?? null, demo: !!d.demo,
    holes: d.holes.length, par: d.holes.reduce((s, h) => s + h.par, 0),
    lengthM: d.holes.reduce((s, h) => s + (h.lengthM ?? 0), 0), origin: d.origin,
  };
}

/** Hosts the game may fetch from (used by the server proxy and the TV app's native fetch). */
export const PROXY_ALLOW = [
  { host: 'overpass-api.de', path: '/api/' },
  { host: 'overpass.kumi.systems', path: '/api/' },
  { host: 'overpass.private.coffee', path: '/api/' },
  { host: 'nominatim.openstreetmap.org', path: '/search' },
  { host: 's3.amazonaws.com', path: '/elevation-tiles-prod/' },
  { host: 'api.open-meteo.com', path: '/v1/' },
];

export function proxyAllowed(urlString) {
  try {
    const u = new URL(urlString);
    return u.protocol === 'https:' && PROXY_ALLOW.some((a) => u.hostname === a.host && u.pathname.startsWith(a.path));
  } catch {
    return false;
  }
}
