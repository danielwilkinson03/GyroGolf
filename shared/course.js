// Runtime course model built from an imported course JSON (see scripts/import-course.js).
// Provides the terrain interface the physics needs: heightAt, normalAt, surfaceAt, treeHeightAt.

export const SURF = {
  out: 0, rough: 1, woods: 2, fairway: 3, tee: 4, fringe: 5, green: 6, bunker: 7, water: 8, path: 9, deep_rough: 10,
};
export const SURF_NAMES = Object.fromEntries(Object.entries(SURF).map(([k, v]) => [v, k]));

// Painting order: later wins.
const PAINT_ORDER = ['rough', 'deep_rough', 'woods', 'fairway', 'path', 'tee', 'green', 'bunker', 'water'];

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
    const smoothWhere = (mask, passes, strength) => {
      for (let p = 0; p < passes; p++) {
        const avg = blur(h);
        for (let i = 0; i < n; i++) if (mask[i] > 0) h[i] += (avg[i] - h[i]) * Math.min(1, mask[i] * strength);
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
    const collar = Math.max(1, Math.round(1.5 / res));
    const g = grid;
    const out = new Uint8Array(g);
    for (let y = 0; y < this.sRows; y++) {
      for (let x = 0; x < this.sCols; x++) {
        const v = g[y * this.sCols + x];
        if (v === SURF.green || v === SURF.bunker || v === SURF.water || v === SURF.out) continue;
        search: for (let dy = -collar; dy <= collar; dy++) {
          for (let dx = -collar; dx <= collar; dx++) {
            const xx = x + dx, yy = y + dy;
            if (xx < 0 || yy < 0 || xx >= this.sCols || yy >= this.sRows) continue;
            if (g[yy * this.sCols + xx] === SURF.green) { out[y * this.sCols + x] = SURF.fringe; break search; }
          }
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
  buildTreeIndex() {
    // Individual mapped trees plus woodland areas (canopy height).
    this.trees = (this.data.trees ?? []).map(([x, y, h]) => ({ x, y, h: h ?? 12, r: (h ?? 12) * 0.3 }));
    this.treeCell = 20;
    this.treeBuckets = new Map();
    for (const tr of this.trees) {
      const k = `${Math.floor(tr.x / this.treeCell)},${Math.floor(tr.y / this.treeCell)}`;
      if (!this.treeBuckets.has(k)) this.treeBuckets.set(k, []);
      this.treeBuckets.get(k).push(tr);
    }
  }

  treeHeightAt(x, y) {
    // Woodland canopy varies between ~9 and ~19 m.
    if (this.surfaceCodeAt(x, y) === SURF.woods) return 14 + 5 * Math.sin(x * 0.071 + y * 0.053) * Math.cos(x * 0.031 - y * 0.047);
    const cx = Math.floor(x / this.treeCell), cy = Math.floor(y / this.treeCell);
    for (let dx = -1; dx <= 1; dx++) for (let dy = -1; dy <= 1; dy++) {
      const b = this.treeBuckets.get(`${cx + dx},${cy + dy}`);
      if (!b) continue;
      for (const tr of b) if (Math.hypot(tr.x - x, tr.y - y) < tr.r) return tr.h;
    }
    return 0;
  }

  /** Number of mapped trees whose trunk is within r metres. */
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
    return c !== SURF.out && c !== SURF.water && c !== SURF.woods && c !== SURF.bunker && c !== SURF.green && this.treesNear(x, y, 8) < 3;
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
