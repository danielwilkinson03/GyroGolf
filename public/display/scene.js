// Three.js rendering of a course. World frame (x east, y north, z up) maps to
// three.js as (x, z, -y) so that +y in three is up.
//
// Visual detail is mostly baked once per course (painted surface texture, generated tree and grass
// textures, water meshes) so the per-frame cost stays low on TV-class hardware.

import * as THREE from 'three';
import { SURF } from '/shared/course.js';
import { mulberry32 } from '/shared/physics.js';

const toThree = (x, y, z) => new THREE.Vector3(x, z, -y);

/**
 * Quality presets — each one changes how much the GPU and CPU have to do:
 *  lod:      terrain mesh step (in 3 m data cells) for near / mid / far chunks
 *  lodDist:  distances (m) where chunks switch to the next level
 *  trees / nearTrees: billboard impostors overall / full 3D tree models around the ball
 *  ppm, maxTex: ground texture resolution (px per metre, max size)
 *  tufts:    3D grass clumps around the ball;  shadows: real-time sun shadows
 * `auto` is Low on TVs (smooth 60 fps on a Hisense-class TV) and High elsewhere. Every preset also
 * adapts its render resolution to keep frame times down.
 */
export const QUALITY = {
  low: { pixelRatio: 1, lod: [2, 4, 8], lodDist: [240, 650], trees: 2500, nearTrees: 0, ppm: 1.5, maxTex: 2048, detail: false, normals: false, tufts: 0, shadows: false, scale: 1 },
  medium: { pixelRatio: 1, lod: [1, 2, 4], lodDist: [280, 750], trees: 6000, nearTrees: 220, ppm: 2.5, maxTex: 3072, detail: true, normals: true, tufts: 350, shadows: false, scale: 1 },
  high: { pixelRatio: 1.5, lod: [1, 1, 2], lodDist: [380, 950], trees: 12000, nearTrees: 600, ppm: 4, maxTex: 4096, detail: true, normals: true, tufts: 900, shadows: true, scale: 0.9 },
};
const CHUNK = 64; // terrain cells per chunk side (192 m)

const C = {
  out: '#5d7a39', rough: '#4b8a2e', firstCut: '#579a35', deepRough: '#6e7c3b', woods: '#2e5a22',
  fairway: '#68bb3d', tee: '#72c445', fringe: '#5fb03a', green: '#7ccf4b', bunker: '#e6d6a3',
  bunkerShade: 'rgba(120, 96, 52, 0.35)', water: '#245f91', waterEdge: '#3c84b5', path: '#b6a889',
};

// Sun direction (three.js space). Shadows painted into the ground texture use the same direction.
const SUN = new THREE.Vector3(-300, 520, 200).normalize();
const HORIZON = 0xbcd6ec; // haze colour shared by the sky's horizon, the fog and the ground's far edge

export class CourseScene {
  /**
   * opts.quality: 'auto' | 'low' | 'medium' | 'high'
   * opts.tv: running on a TV-class device (auto -> medium, starts at a lower render scale)
   */
  constructor(canvas, opts = {}) {
    this.tv = !!opts.tv;
    this.qualityName = opts.quality ?? 'auto';
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: !this.tv, powerPreference: 'high-performance' });
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.0;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.scene = new THREE.Scene();
    this.camera = new THREE.PerspectiveCamera(50, 1, 0.1, 6000);
    this.clock = new THREE.Clock();
    this.balls = new Map();
    this.camTarget = { pos: new THREE.Vector3(0, 50, 50), look: new THREE.Vector3(), lerp: 0.06 };
    this.lookCur = new THREE.Vector3();
    this.lastCam = new THREE.Vector3();
    this.anim = null;
    this.windDir = 0;
    this.windSpeed = 0;
    this.paused = false;
    this.renderScale = 1;
    this.goodWindows = 0;
    this.frameNo = 0;
    this.idleFrames = 0;
    this.frameTimes = [];
    this.perf = { fps: 0, p50: 0, p95: 0, cpuMs: 0, scale: this.renderScale, quality: '', drawCalls: 0, triangles: 0 };
    this.tmp = { m: new THREE.Matrix4(), v: new THREE.Vector3() };
    this.applyQuality(this.qualityName);
    this.setupSky();
    window.addEventListener('resize', () => this.resize());
    this.resize();
    this.renderer.setAnimationLoop(() => this.frame());
  }

  get q() { return QUALITY[this.effectiveQuality]; }

  /** Switch preset. Course detail (trees, textures, terrain) follows on the next loadCourse(). */
  applyQuality(name) {
    this.qualityName = QUALITY[name] || name === 'auto' ? name : 'auto';
    this.effectiveQuality = this.qualityName === 'auto' ? (this.tv ? 'low' : 'high') : this.qualityName;
    this.perf.quality = this.qualityName === 'auto' ? `auto (${this.effectiveQuality})` : this.effectiveQuality;
    this.renderScale = this.q.scale; // fresh start for adaptive resolution
    this.goodWindows = 0;
    this.perf.scale = this.renderScale;
    this.renderer.shadowMap.enabled = this.q.shadows;
    this.resize();
  }

  resize() {
    const w = window.innerWidth, h = window.innerHeight;
    const pr = Math.min(window.devicePixelRatio || 1, QUALITY[this.effectiveQuality].pixelRatio) * this.renderScale;
    this.renderer.setPixelRatio(pr);
    this.renderer.setSize(w, h, false);
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
  }

  setupSky() {
    const s = this.scene;
    s.background = new THREE.Color(HORIZON);
    s.fog = new THREE.Fog(HORIZON, 600, 4200);
    this.hemi = new THREE.HemisphereLight(0xe4f2ff, 0x3a5a2a, 1.15);
    s.add(this.hemi);
    this.sun = new THREE.DirectionalLight(0xfff1d6, 2.4);
    this.sun.position.copy(SUN).multiplyScalar(600);
    s.add(this.sun);
    // Sky dome: vertical gradient with a warm glow around the sun.
    const m = new THREE.ShaderMaterial({
      side: THREE.BackSide, depthWrite: false, fog: false,
      uniforms: {
        top: { value: new THREE.Color(0x2a7fd4) }, mid: { value: new THREE.Color(0x7db8e8) }, bottom: { value: new THREE.Color(HORIZON) },
        sunDir: { value: SUN.clone() }, sunColor: { value: new THREE.Color(0xfff2d0) },
      },
      vertexShader: 'varying vec3 vDir; void main(){ vDir = normalize(position); gl_Position = projectionMatrix*modelViewMatrix*vec4(position,1.0);}',
      // Atmosphere-like gradient: hazy horizon (same colour as the fog, so there is no band where
      // the ground fades out), deeper blue overhead, and a sun with a soft halo.
      fragmentShader: `uniform vec3 top; uniform vec3 mid; uniform vec3 bottom; uniform vec3 sunDir; uniform vec3 sunColor; varying vec3 vDir;
        void main(){
          vec3 d = normalize(vDir);
          float h = max(d.y, 0.0);
          vec3 col = mix(bottom, mid, smoothstep(0.0, 0.09, h));
          col = mix(col, top, smoothstep(0.15, 0.85, h));
          float s = max(dot(d, sunDir), 0.0);
          col += sunColor * (pow(s, 600.0) * 2.0 + pow(s, 24.0) * 0.22 + pow(s, 4.0) * 0.06);
          gl_FragColor = vec4(col, 1.0);
        }`,
    });
    this.sky = new THREE.Mesh(new THREE.SphereGeometry(5000, 32, 16), m);
    s.add(this.sky);
    // Painted cloud layer on a second dome.
    const clouds = new THREE.Mesh(
      new THREE.SphereGeometry(4800, 32, 12, 0, Math.PI * 2, 0, Math.PI / 2.2),
      new THREE.MeshBasicMaterial({ map: cloudTexture(), transparent: true, depthWrite: false, fog: false, side: THREE.BackSide, opacity: 0.75 }),
    );
    this.clouds = clouds; // cheap (one textured dome), so on every preset
    s.add(clouds);
  }

  setWeather(cond) {
    const rainy = [51, 53, 55, 61, 63, 65, 80, 81, 82].includes(cond.weatherCode);
    const foggy = [45, 48].includes(cond.weatherCode);
    const overcast = cond.weatherCode >= 3;
    this.scene.fog.near = foggy ? 60 : overcast ? 380 : 600;
    this.scene.fog.far = foggy ? 500 : overcast ? 2600 : 4200;
    const u = this.sky.material.uniforms;
    const horizon = overcast ? 0xc3ccd4 : HORIZON;
    u.top.value.set(overcast ? 0x8a9fb2 : 0x2a7fd4);
    u.mid.value.set(overcast ? 0xa9b6c2 : 0x7db8e8);
    u.bottom.value.set(horizon);
    u.sunColor.value.set(overcast ? 0x000000 : 0xfff2d0);
    this.scene.fog.color.set(horizon);
    this.scene.background.set(horizon);
    this.clouds.material.opacity = overcast ? 1 : 0.75;
    this.clouds.material.color.set(overcast ? 0xb8c0c8 : 0xffffff);
    this.sun.intensity = overcast ? 1.2 : 2.4;
    this.setRain(rainy);
  }

  setRain(on) {
    if (this.rain) { this.scene.remove(this.rain); this.rain = null; }
    if (!on) return;
    const n = this.tv ? 1500 : 4000;
    const pos = new Float32Array(n * 3);
    for (let i = 0; i < n; i++) { pos[i * 3] = (Math.random() - 0.5) * 200; pos[i * 3 + 1] = Math.random() * 80; pos[i * 3 + 2] = (Math.random() - 0.5) * 200; }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    this.rain = new THREE.Points(g, new THREE.PointsMaterial({ color: 0xaabbcc, size: 0.15, transparent: true, opacity: 0.6 }));
    this.scene.add(this.rain);
  }

  // ---------- course ----------
  loadCourse(course) {
    if (this.courseGroup) {
      this.scene.remove(this.courseGroup);
      this.courseGroup.traverse((o) => { o.geometry?.dispose?.(); if (o.material) [].concat(o.material).forEach((m) => { m.map?.dispose?.(); m.normalMap?.dispose?.(); m.dispose?.(); }); });
    }
    this.course = course;
    const grp = new THREE.Group();
    this.courseGroup = grp;
    this.scene.add(grp);
    const trees = this.treeSpots(course);
    grp.add(this.buildTerrain(course, trees));
    grp.add(this.buildTrees(course, trees));
    grp.add(this.buildWater(course));
    if (this.q.tufts) grp.add(this.buildTufts());
    this.flag = this.buildFlag();
    grp.add(this.flag);
    // Sun shadows (High): a shadow camera that follows the action.
    this.sun.castShadow = this.q.shadows;
    if (this.q.shadows) {
      const sc = this.sun.shadow;
      sc.mapSize.set(2048, 2048);
      Object.assign(sc.camera, { left: -170, right: 170, top: 170, bottom: -170, near: 10, far: 1400 });
      sc.camera.updateProjectionMatrix();
      sc.bias = -0.0008;
      sc.normalBias = 0.6;
      if (!this.sun.target.parent) this.scene.add(this.sun.target);
    }
    // Aim line: preallocated, updated in place.
    const aimGeo = new THREE.BufferGeometry();
    aimGeo.setAttribute('position', new THREE.BufferAttribute(new Float32Array(41 * 3), 3));
    this.aimLine = new THREE.Line(aimGeo, new THREE.LineDashedMaterial({ color: 0xffffff, dashSize: 2, gapSize: 1.5, transparent: true, opacity: 0.85 }));
    this.aimLine.frustumCulled = false;
    grp.add(this.aimLine);
    this.targetRing = new THREE.Mesh(new THREE.RingGeometry(2.2, 3, 32), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.7, side: THREE.DoubleSide, depthTest: false }));
    this.targetRing.rotation.x = -Math.PI / 2;
    grp.add(this.targetRing);
  }

  /**
   * Put the detail where the camera is: full 3D trees, grass clumps and the shadow camera follow
   * this point (the ball being played). Cheap enough to call once per shot.
   */
  focus(x, y) {
    if (!this.course) return;
    this.focusPt = [x, y];
    this.updateNearTrees(x, y);
    this.updateTufts(x, y);
    if (this.q.shadows) {
      const gz = this.course.heightAt(x, y);
      this.sun.target.position.set(x, gz, -y);
      this.sun.position.copy(this.sun.target.position).addScaledVector(SUN, 600);
      this.sun.target.updateMatrixWorld();
    }
    this.wake();
  }

  treeSpots(course) {
    const rng = mulberry32(3);
    const spots = course.trees.map((t) => [t.x, t.y, t.h, Math.floor(rng() * 3)]);
    // Populate woodland polygons.
    const step = 7;
    for (let y = course.sMinY; y < course.sMinY + course.sRows * course.res; y += step) {
      for (let x = course.sMinX; x < course.sMinX + course.sCols * course.res; x += step) {
        const jx = x + (rng() - 0.5) * step, jy = y + (rng() - 0.5) * step;
        if (course.surfaceCodeAt(jx, jy) === SURF.woods && rng() < 0.75) spots.push([jx, jy, 10 + rng() * 10, Math.floor(rng() * 3)]);
      }
    }
    // Keep the mapped trees and an even sample of woodland within the budget.
    const max = this.q.trees;
    if (spots.length <= max) return spots;
    const mapped = course.trees.length;
    const keep = spots.slice(0, Math.min(mapped, max));
    const rest = spots.slice(mapped);
    const stride = rest.length / Math.max(1, max - keep.length);
    for (let k = 0; keep.length < max && Math.floor(k) < rest.length; k += stride) keep.push(rest[Math.floor(k)]);
    return keep;
  }

  /**
   * Terrain as a grid of chunks, each a THREE.LOD with coarser meshes further away (the preset sets
   * how coarse). Normals come from the full-resolution heights so lighting matches across levels,
   * and each chunk has a short skirt hanging down to hide cracks between levels.
   */
  buildTerrain(course, trees) {
    const t = course.t;
    const cs = t.cellSize, cols = t.cols, rows = t.rows, H = course.heights;
    // Full-resolution normals (three.js space).
    const nrm = new Float32Array(cols * rows * 3);
    for (let r = 0; r < rows; r++) {
      for (let c = 0; c < cols; c++) {
        const hx = (H[r * cols + Math.min(cols - 1, c + 1)] - H[r * cols + Math.max(0, c - 1)]) / (2 * cs);
        const hy = (H[Math.min(rows - 1, r + 1) * cols + c] - H[Math.max(0, r - 1) * cols + c]) / (2 * cs);
        const l = Math.hypot(hx, hy, 1);
        const i = (r * cols + c) * 3;
        nrm[i] = -hx / l; nrm[i + 1] = 1 / l; nrm[i + 2] = hy / l; // world (x, y, z) -> three (x, z, -y)
      }
    }
    const mat = new THREE.MeshLambertMaterial({ map: this.buildSurfaceTexture(course, trees) });
    if (this.q.detail) addGrassDetail(mat, this.renderer, this.q.normals);
    const uvX = 1 / (course.sCols * course.res), uvY = 1 / (course.sRows * course.res);
    const g = new THREE.Group();
    const levels = [...new Set(this.q.lod)];
    for (let r0 = 0; r0 < rows - 1; r0 += CHUNK) {
      for (let c0 = 0; c0 < cols - 1; c0 += CHUNK) {
        const r1 = Math.min(rows - 1, r0 + CHUNK), c1 = Math.min(cols - 1, c0 + CHUNK);
        const cx = t.minX + ((c0 + c1) / 2) * cs, cy = t.minY + ((r0 + r1) / 2) * cs;
        const lod = new THREE.LOD();
        lod.position.set(cx, 0, -cy);
        levels.forEach((step, k) => {
          const mesh = new THREE.Mesh(this.chunkGeometry(course, nrm, r0, r1, c0, c1, step, cx, cy, uvX, uvY), mat);
          mesh.receiveShadow = this.q.shadows;
          const dist = k === 0 ? 0 : this.q.lodDist[Math.min(k - 1, this.q.lodDist.length - 1)];
          lod.addLevel(mesh, dist);
        });
        g.add(lod);
      }
    }
    // A big flat skirt so the world doesn't end at the edge of the data; it fades into the haze.
    const b = course.data.bounds;
    const skirt = new THREE.Mesh(new THREE.PlaneGeometry(12000, 12000), new THREE.MeshLambertMaterial({ color: 0x55793a }));
    skirt.rotation.x = -Math.PI / 2;
    let minH = Infinity;
    for (const v of H) if (v < minH) minH = v;
    skirt.position.set((b.minX + b.maxX) / 2, minH - 0.6, -(b.minY + b.maxY) / 2);
    g.add(skirt);
    return g;
  }

  chunkGeometry(course, nrm, r0, r1, c0, c1, step, cx, cy, uvX, uvY) {
    const t = course.t, cs = t.cellSize, cols = t.cols, H = course.heights;
    const idxs = (a, b) => { const o = []; for (let i = a; i < b; i += step) o.push(i); o.push(b); return o; };
    const rs = idxs(r0, r1), csx = idxs(c0, c1);
    const nr = rs.length, nc = csx.length;
    const vCount = nr * nc + 4 * (nr + nc); // grid + skirt (two new vertices per edge segment)
    const pos = new Float32Array(vCount * 3), nor = new Float32Array(vCount * 3), uv = new Float32Array(vCount * 2);
    let v = 0;
    const put = (r, c, drop) => {
      const wx = t.minX + c * cs, wy = t.minY + r * cs, gi = r * cols + c;
      pos[v * 3] = wx - cx; pos[v * 3 + 1] = H[gi] - drop; pos[v * 3 + 2] = -(wy - cy);
      nor[v * 3] = nrm[gi * 3]; nor[v * 3 + 1] = nrm[gi * 3 + 1]; nor[v * 3 + 2] = nrm[gi * 3 + 2];
      uv[v * 2] = (wx - course.sMinX) * uvX; uv[v * 2 + 1] = (wy - course.sMinY) * uvY;
      return v++;
    };
    const grid = [];
    for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) grid.push(put(rs[i], csx[j], 0));
    const idx = [];
    for (let i = 0; i < nr - 1; i++) {
      for (let j = 0; j < nc - 1; j++) {
        const a = grid[i * nc + j], b2 = grid[i * nc + j + 1], c2 = grid[(i + 1) * nc + j], d = grid[(i + 1) * nc + j + 1];
        idx.push(a, b2, c2, b2, d, c2); // counter-clockwise seen from above
      }
    }
    // Skirts: each edge gets a strip hanging 2 m down.
    const edge = (list) => {
      for (let k = 0; k < list.length - 1; k++) {
        const [ra, ca] = list[k], [rb, cb] = list[k + 1];
        const a = grid[ra * nc + ca], b2 = grid[rb * nc + cb];
        const a2 = put(rs[ra], csx[ca], 2), b3 = put(rs[rb], csx[cb], 2);
        idx.push(a, a2, b2, b2, a2, b3, a, b2, a2, b2, b3, a2); // both windings: always visible
      }
    };
    const top = [], bottom = [], left = [], right = [];
    for (let j = 0; j < nc; j++) { bottom.push([0, j]); top.push([nr - 1, j]); }
    for (let i = 0; i < nr; i++) { left.push([i, 0]); right.push([i, nc - 1]); }
    for (const e of [top, bottom, left, right]) edge(e);
    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.BufferAttribute(pos.subarray(0, v * 3), 3));
    geo.setAttribute('normal', new THREE.BufferAttribute(nor.subarray(0, v * 3), 3));
    geo.setAttribute('uv', new THREE.BufferAttribute(uv.subarray(0, v * 2), 2));
    geo.setIndex(idx);
    geo.computeBoundingSphere();
    return geo;
  }

  buildSurfaceTexture(course, trees) {
    // Vector-draw the mapped polygons (anti-aliased edges), then add the detail a broadcast course
    // has: first cut of rough, mowing patterns, bunker shading, water banks and tree shadows.
    // TVs have little RAM: a 4096² canvas + its GPU copy is ~130 MB, enough to make Android kill apps.
    const maxTex = Math.min(this.renderer.capabilities.maxTextureSize, this.tv ? this.q.maxTex : this.q.maxTex * 2);
    const wM = course.sCols * course.res, hM = course.sRows * course.res;
    const ppm = Math.min(this.q.ppm, maxTex / Math.max(wM, hM));
    const W = Math.round(wM * ppm), H = Math.round(hM * ppm);
    const cv = document.createElement('canvas');
    cv.width = W; cv.height = H;
    const ctx = cv.getContext('2d');
    const tx = (x) => (x - course.sMinX) * ppm;
    const ty = (y) => H - (y - course.sMinY) * ppm;
    const trace = (rings) => {
      ctx.beginPath();
      for (const r of rings) {
        r.forEach(([x, y], i) => (i ? ctx.lineTo(tx(x), ty(y)) : ctx.moveTo(tx(x), ty(y))));
        ctx.closePath();
      }
    };
    const feats = course.data.features;
    const of = (type) => feats.filter((f) => f.type === type);
    const rng = mulberry32(11);
    ctx.lineJoin = 'round';

    ctx.fillStyle = of('boundary').length ? C.out : C.rough;
    ctx.fillRect(0, 0, W, H);
    for (const f of of('boundary')) { trace(f.rings); ctx.fillStyle = C.rough; ctx.fill('evenodd'); }
    // Natural variation in the rough: soft lighter/darker patches.
    for (let i = 0; i < (W * H) / 9000; i++) {
      const x = rng() * W, y = rng() * H, r = (6 + rng() * 22) * ppm;
      ctx.fillStyle = rng() < 0.5 ? 'rgba(20,50,10,0.08)' : 'rgba(170,200,90,0.06)';
      ctx.beginPath(); ctx.ellipse(x, y, r, r * (0.5 + rng() * 0.5), rng() * 3, 0, 6.3); ctx.fill();
    }
    for (const f of of('rough')) { trace(f.rings); ctx.fillStyle = C.rough; ctx.fill('evenodd'); }
    for (const f of of('deep_rough')) { trace(f.rings); ctx.fillStyle = C.deepRough; ctx.fill('evenodd'); }
    for (const f of of('woods')) { trace(f.rings); ctx.fillStyle = C.woods; ctx.fill('evenodd'); }
    // First cut: a slightly shorter band of rough around fairways.
    for (const f of of('fairway')) { trace(f.rings); ctx.lineWidth = 4 * ppm; ctx.strokeStyle = C.firstCut; ctx.stroke(); }
    for (const f of of('fairway')) {
      trace(f.rings); ctx.fillStyle = C.fairway; ctx.fill('evenodd');
      stripes(ctx, W, H, 10 * ppm, 0.6, 'rgba(255,255,255,0.075)', 'rgba(0,40,0,0.035)');
    }
    for (const f of of('path')) { trace(f.rings); ctx.fillStyle = C.path; ctx.fill('evenodd'); }
    for (const f of of('tee')) {
      trace(f.rings); ctx.lineWidth = 1.5 * ppm; ctx.strokeStyle = C.firstCut; ctx.stroke();
      ctx.fillStyle = C.tee; ctx.fill('evenodd');
      stripes(ctx, W, H, 2.5 * ppm, 0, 'rgba(255,255,255,0.08)');
    }
    for (const f of of('green')) {
      trace(f.rings); ctx.lineWidth = 3.2 * ppm; ctx.strokeStyle = C.fringe; ctx.stroke(); // collar
      ctx.fillStyle = C.green; ctx.fill('evenodd');
      stripes(ctx, W, H, 1.6 * ppm, -0.7, 'rgba(255,255,255,0.05)');
      stripes(ctx, W, H, 1.6 * ppm, 0.85, 'rgba(0,40,0,0.03)');
    }
    for (const f of of('bunker')) {
      trace(f.rings);
      ctx.lineWidth = 1.4 * ppm; ctx.strokeStyle = '#3f6e27'; ctx.stroke();   // grass lip
      ctx.fillStyle = C.bunker; ctx.fill('evenodd');
      ctx.save(); ctx.clip('evenodd');
      ctx.lineWidth = 3 * ppm; ctx.strokeStyle = C.bunkerShade; ctx.stroke(); // face shadow inside the lip
      ctx.lineWidth = 1 * ppm; ctx.strokeStyle = 'rgba(90,70,35,0.35)'; ctx.stroke();
      // Sand grain.
      const [bx0, by0, bx1, by1] = ringBox(f.rings[0], tx, ty);
      for (let i = 0; i < ((bx1 - bx0) * (by1 - by0)) / 6; i++) {
        ctx.fillStyle = rng() < 0.5 ? 'rgba(255,250,235,0.35)' : 'rgba(150,125,80,0.25)';
        ctx.fillRect(bx0 + rng() * (bx1 - bx0), by0 + rng() * (by1 - by0), 1, 1);
      }
      ctx.restore();
    }
    for (const f of of('water')) {
      trace(f.rings);
      ctx.lineWidth = 2.5 * ppm; ctx.strokeStyle = '#3d5f2b'; ctx.stroke();    // muddy bank
      ctx.fillStyle = C.water; ctx.fill('evenodd');
      ctx.save(); ctx.clip('evenodd');
      ctx.lineWidth = 4 * ppm; ctx.strokeStyle = C.waterEdge; ctx.stroke();   // shallows
      ctx.restore();
    }
    // Ambient occlusion baked from the terrain: hollows, bunker faces and creek beds sit darker.
    this.bakeAO(ctx, course, W, H);
    // Tree shadows, cast away from the sun (High has real-time shadows instead).
    const sx = -SUN.x, sy = SUN.z; // world (east, north) direction shadows fall
    const sl = Math.hypot(sx, sy) || 1;
    ctx.fillStyle = 'rgba(10, 35, 10, 0.28)';
    for (const [x, y, h] of this.q.shadows ? [] : trees) {
      const r = h * 0.32 * ppm;
      const ox = (sx / sl) * h * 0.55, oy = (sy / sl) * h * 0.55;
      ctx.beginPath(); ctx.ellipse(tx(x + ox), ty(y + oy), r * 1.25, r, Math.atan2(-oy, ox), 0, 6.3); ctx.fill();
    }
    // Fine grain over everything.
    const n = document.createElement('canvas');
    n.width = n.height = 128;
    const nctx = n.getContext('2d');
    const img = nctx.createImageData(128, 128);
    for (let i = 0; i < 128 * 128; i++) {
      const v = 128 + (rng() - 0.5) * 60;
      img.data[i * 4] = img.data[i * 4 + 1] = img.data[i * 4 + 2] = v;
      img.data[i * 4 + 3] = 36;
    }
    nctx.putImageData(img, 0, 0);
    ctx.globalCompositeOperation = 'overlay';
    ctx.fillStyle = ctx.createPattern(n, 'repeat');
    ctx.fillRect(0, 0, W, H);
    ctx.globalCompositeOperation = 'source-over';
    const tex = new THREE.CanvasTexture(cv);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.anisotropy = Math.min(8, this.renderer.capabilities.getMaxAnisotropy());
    tex.generateMipmaps = true;
    tex.minFilter = THREE.LinearMipmapLinearFilter;
    // Once it's on the GPU, drop the canvas pixels (tens of MB on a TV).
    tex.onUpdate = () => { cv.width = 1; cv.height = 1; };
    return tex;
  }

  /** Multiply in darkening where the terrain is concave (hollows) — a cheap baked ambient occlusion. */
  bakeAO(ctx, course, W, H) {
    const t = course.t, cols = t.cols, rows = t.rows, h = course.heights, cs = t.cellSize;
    const ao = document.createElement('canvas');
    ao.width = cols; ao.height = rows;
    const actx = ao.getContext('2d');
    const img = actx.createImageData(cols, rows);
    for (let r = 1; r < rows - 1; r++) {
      for (let c = 1; c < cols - 1; c++) {
        const i = r * cols + c;
        const lap = (h[i - 1] + h[i + 1] + h[i - cols] + h[i + cols] - 4 * h[i]) / (cs * cs);
        const v = Math.round(255 * Math.max(0.72, Math.min(1, 1 - Math.max(0, lap) * 2.2 + Math.max(0, -lap) * 0.4)));
        const o = ((rows - 1 - r) * cols + c) * 4; // north at the top
        img.data[o] = img.data[o + 1] = img.data[o + 2] = v;
        img.data[o + 3] = 255;
      }
    }
    actx.putImageData(img, 0, 0);
    // Place the AO grid (terrain bounds) onto the surface canvas (surface bounds).
    const ppmX = W / (course.sCols * course.res), ppmY = H / (course.sRows * course.res);
    const x0 = (t.minX - course.sMinX) * ppmX, y0 = H - (t.minY + (rows - 1) * cs - course.sMinY) * ppmY;
    ctx.save();
    ctx.globalCompositeOperation = 'multiply';
    ctx.imageSmoothingEnabled = true;
    ctx.drawImage(ao, x0, y0, (cols - 1) * cs * ppmX, (rows - 1) * cs * ppmY);
    ctx.restore();
  }

  /**
   * Trees: every tree is a cheap crossed-card impostor; the ones near the ball (see focus()) swap
   * to a fuller model — a real trunk and several layers of foliage — for close-up shots.
   */
  buildTrees(course, spots) {
    const rng = mulberry32(5);
    const g = new THREE.Group();
    const kinds = ['round', 'conifer', 'tall'];
    const quad = (rot, y0 = 0, hgt = 1, w = 1) => {
      const p = new THREE.PlaneGeometry(w, hgt);
      p.translate(0, y0 + hgt / 2, 0);
      p.rotateY(rot);
      return p;
    };
    const farGeo = mergeGeometries([quad(0), quad(Math.PI / 2)]);
    // Near model foliage: three vertical cards at 60° plus a horizontal one through the canopy.
    const top = new THREE.PlaneGeometry(0.9, 0.9); top.rotateX(-Math.PI / 2); top.translate(0, 0.62, 0);
    const nearGeo = mergeGeometries([quad(0, 0.22, 0.8), quad(Math.PI / 3, 0.22, 0.8), quad((2 * Math.PI) / 3, 0.22, 0.8), top]);
    const trunkGeo = new THREE.CylinderGeometry(0.018, 0.03, 0.5, 6); trunkGeo.translate(0, 0.25, 0);
    const trunkMat = new THREE.MeshLambertMaterial({ color: 0x5a4231 });
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), p = new THREE.Vector3(), up = new THREE.Vector3(0, 1, 0);
    this.treeData = [];
    for (let ti = 0; ti < 3; ti++) {
      const list = spots.filter((sp) => sp[3] === ti);
      if (!list.length) continue;
      const tex = treeTexture(kinds[ti]);
      const farMat = new THREE.MeshBasicMaterial({ map: tex, alphaTest: 0.45, side: THREE.DoubleSide });
      const far = new THREE.InstancedMesh(farGeo, farMat, list.length);
      const mats = [], colors = [];
      list.forEach(([x, y, h], i) => {
        const gz = this.course.heightAt(x, y);
        const width = h * (ti === 1 ? 0.55 : ti === 2 ? 0.5 : 0.8) * (0.85 + rng() * 0.3);
        p.set(x, gz - 0.2, -y); sc.set(width, h, width);
        q.setFromAxisAngle(up, rng() * Math.PI);
        const mm = new THREE.Matrix4().compose(p, q, sc);
        mats.push(mm);
        far.setMatrixAt(i, mm);
        const col = new THREE.Color().setHSL(0.25 + rng() * 0.06, 0.2 + rng() * 0.2, 0.62 + rng() * 0.2);
        colors.push(col);
        far.setColorAt(i, col);
      });
      g.add(far);
      const td = { list, far, mats, colors, hidden: [], nearCount: 0 };
      if (this.q.nearTrees) {
        const cap = Math.min(list.length, this.q.nearTrees);
        const canopy = canopyTexture(kinds[ti]);
        td.nearFol = new THREE.InstancedMesh(nearGeo, new THREE.MeshBasicMaterial({ map: canopy, alphaTest: 0.4, side: THREE.DoubleSide }), cap);
        td.nearTrunk = new THREE.InstancedMesh(trunkGeo, trunkMat, cap);
        for (const n of [td.nearFol, td.nearTrunk]) { n.count = 0; n.visible = false; g.add(n); }
        if (this.q.shadows) {
          td.nearFol.castShadow = td.nearTrunk.castShadow = true;
          td.nearFol.customDepthMaterial = new THREE.MeshDepthMaterial({ depthPacking: THREE.RGBADepthPacking, map: canopy, alphaTest: 0.4 });
        }
      }
      if (this.q.shadows) {
        far.castShadow = true;
        far.customDepthMaterial = new THREE.MeshDepthMaterial({ depthPacking: THREE.RGBADepthPacking, map: tex, alphaTest: 0.45 });
      }
      this.treeData.push(td);
    }
    return g;
  }

  updateNearTrees(x, y) {
    if (!this.treeData || !this.q.nearTrees) return;
    const R2 = 170 * 170;
    const cand = [];
    for (const td of this.treeData) {
      td.list.forEach((sp, i) => { const d = (sp[0] - x) ** 2 + (sp[1] - y) ** 2; if (d < R2) cand.push([d, td, i]); });
    }
    cand.sort((a, b) => a[0] - b[0]);
    for (const td of this.treeData) {
      for (const i of td.hidden) td.far.setMatrixAt(i, td.mats[i]);
      td.hidden = [];
      td.nearCount = 0;
    }
    for (const [, td, i] of cand) {
      if (!td.nearFol || td.nearCount >= td.nearFol.instanceMatrix.count) continue;
      td.far.setMatrixAt(i, ZERO_MATRIX);
      td.hidden.push(i);
      const k = td.nearCount++;
      td.nearFol.setMatrixAt(k, td.mats[i]);
      td.nearTrunk.setMatrixAt(k, td.mats[i]);
      td.nearFol.setColorAt(k, td.colors[i]);
    }
    for (const td of this.treeData) {
      td.far.instanceMatrix.needsUpdate = true;
      if (!td.nearFol) continue;
      td.nearFol.count = td.nearTrunk.count = td.nearCount;
      td.nearFol.visible = td.nearTrunk.visible = td.nearCount > 0; // never draw zero instances
      td.nearFol.instanceMatrix.needsUpdate = td.nearTrunk.instanceMatrix.needsUpdate = true;
      if (td.nearFol.instanceColor) td.nearFol.instanceColor.needsUpdate = true;
      td.nearFol.computeBoundingSphere?.(); td.nearTrunk.computeBoundingSphere?.();
    }
    for (const td of this.treeData) td.far.computeBoundingSphere?.();
  }

  /** Grass clumps around the ball in the rough (Medium/High). */
  buildTufts() {
    const quad = (rot) => { const p = new THREE.PlaneGeometry(1, 1); p.translate(0, 0.5, 0); p.rotateY(rot); return p; };
    const geo = mergeGeometries([quad(0), quad(Math.PI / 3), quad((2 * Math.PI) / 3)]);
    this.tufts = new THREE.InstancedMesh(geo, new THREE.MeshBasicMaterial({ map: tuftTexture(), alphaTest: 0.5, side: THREE.DoubleSide }), this.q.tufts);
    this.tufts.count = 0;
    this.tufts.visible = false;
    this.tufts.frustumCulled = false;
    return this.tufts;
  }

  updateTufts(x, y) {
    if (!this.tufts) return;
    const rng = mulberry32(Math.floor(x * 7 + y * 13) >>> 0);
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), p = new THREE.Vector3(), up = new THREE.Vector3(0, 1, 0);
    const col = new THREE.Color();
    let n = 0;
    const max = this.tufts.instanceMatrix.count;
    for (let tries = 0; tries < max * 4 && n < max; tries++) {
      const a = rng() * Math.PI * 2, r = 1.2 + Math.sqrt(rng()) * 11;
      const px = x + Math.cos(a) * r, py = y + Math.sin(a) * r;
      const code = this.course.surfaceCodeAt(px, py);
      if (code !== SURF.rough && code !== SURF.deep_rough && code !== SURF.woods && code !== SURF.out) continue;
      const hgt = (code === SURF.deep_rough ? 0.2 : 0.1) * (0.6 + rng() * 0.8);
      p.set(px, this.course.heightAt(px, py) - 0.02, -py); sc.set(hgt * 1.6, hgt, hgt * 1.6);
      q.setFromAxisAngle(up, rng() * Math.PI);
      this.tufts.setMatrixAt(n, m.compose(p, q, sc));
      // Unlit sprites: match the lit rough so clumps read as texture, not confetti.
      col.setHSL(0.26 + rng() * 0.03, 0.32 + rng() * 0.12, 0.42 + rng() * 0.08);
      this.tufts.setColorAt(n, col);
      n++;
    }
    this.tufts.count = n;
    this.tufts.visible = n > 0;
    this.tufts.instanceMatrix.needsUpdate = true;
    if (this.tufts.instanceColor) this.tufts.instanceColor.needsUpdate = true;
  }

  buildWater(course) {
    // Water with a moving ripple normal map: sun glints and a sky-tinted surface.
    const g = new THREE.Group();
    this.waterNormal = waterNormalTexture();
    const mat = new THREE.MeshPhongMaterial({
      color: 0x1c5a86, specular: 0xd8e8f5, shininess: 120, transparent: true, opacity: 0.9, side: THREE.DoubleSide,
      normalMap: this.waterNormal, normalScale: new THREE.Vector2(0.35, 0.35),
      polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2,
    });
    for (const f of course.data.features) {
      if (f.type !== 'water') continue;
      const [outer, ...holes] = f.rings;
      if (outer.length < 4) continue;
      let sum = 0;
      for (const [x, y] of outer) sum += course.heightAt(x, y);
      const level = sum / outer.length - 0.15;
      const shape = new THREE.Shape(outer.map(([x, y]) => new THREE.Vector2(x, y)));
      for (const h of holes) shape.holes.push(new THREE.Path(h.map(([x, y]) => new THREE.Vector2(x, y))));
      const geo = new THREE.ShapeGeometry(shape);
      geo.rotateX(-Math.PI / 2); // (x, y) -> (x, 0, -y)
      // World-scale UVs so ripples are the same size on every pond.
      const pos = geo.attributes.position, uv = geo.attributes.uv;
      for (let i = 0; i < pos.count; i++) uv.setXY(i, pos.getX(i) / 9, pos.getZ(i) / 9);
      const mesh = new THREE.Mesh(geo, mat);
      mesh.position.y = level;
      mesh.receiveShadow = this.q.shadows;
      g.add(mesh);
    }
    return g;
  }

  buildFlag() {
    const g = new THREE.Group();
    const pole = new THREE.Mesh(new THREE.CylinderGeometry(0.02, 0.02, 2.3, 6), new THREE.MeshLambertMaterial({ color: 0xffffff }));
    pole.position.y = 1.15;
    const clothGeo = new THREE.PlaneGeometry(0.75, 0.5, 6, 1);
    clothGeo.translate(0.375, 0, 0);
    this.cloth = new THREE.Mesh(clothGeo, new THREE.MeshLambertMaterial({ color: 0xe8262c, side: THREE.DoubleSide }));
    this.cloth.position.y = 2.05;
    const cup = new THREE.Mesh(new THREE.CircleGeometry(0.054 * 3, 20), new THREE.MeshBasicMaterial({ color: 0x111111 }));
    cup.rotation.x = -Math.PI / 2;
    cup.position.y = 0.02;
    g.add(pole, this.cloth, cup);
    return g;
  }

  setPin(x, y) {
    this.pin = [x, y];
    this.flag.position.copy(toThree(x, y, this.course.heightAt(x, y)));
  }

  setWind(vec) {
    this.windSpeed = Math.hypot(vec.x, vec.y);
    this.windDir = Math.atan2(vec.x, vec.y); // heading the wind blows towards
  }

  // ---------- balls ----------
  ball(id, color = 0xffffff) {
    if (!this.balls.has(id)) {
      const mesh = new THREE.Mesh(new THREE.SphereGeometry(0.0214, 16, 12), new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.4 }));
      const marker = new THREE.Mesh(new THREE.SphereGeometry(1, 12, 8), new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.9, depthTest: false }));
      marker.renderOrder = 10;
      const shadow = new THREE.Mesh(new THREE.CircleGeometry(1, 16), new THREE.MeshBasicMaterial({ color: 0x000000, transparent: true, opacity: 0.35, depthWrite: false }));
      shadow.rotation.x = -Math.PI / 2;
      // Trail: one preallocated buffer, grown with setDrawRange (no per-frame allocation).
      const tg = new THREE.BufferGeometry();
      tg.setAttribute('position', new THREE.BufferAttribute(new Float32Array(TRAIL_MAX * 3), 3));
      tg.setDrawRange(0, 0);
      const trail = new THREE.Line(tg, new THREE.LineBasicMaterial({ color, transparent: true, opacity: 0.85 }));
      trail.frustumCulled = false;
      this.scene.add(mesh, marker, shadow, trail);
      this.balls.set(id, { mesh, marker, shadow, trail, pos: [0, 0, 0], trailN: 0 });
    }
    return this.balls.get(id);
  }

  removeBalls() {
    for (const b of this.balls.values()) {
      this.scene.remove(b.mesh, b.marker, b.shadow, b.trail);
      b.trail.geometry.dispose();
    }
    this.balls.clear();
  }

  setBall(id, pos, visible = true) {
    const b = this.ball(id);
    b.pos[0] = pos[0]; b.pos[1] = pos[1]; b.pos[2] = pos[2];
    b.mesh.position.set(pos[0], pos[2] + 0.0214, -pos[1]);
    b.mesh.visible = b.marker.visible = b.shadow.visible = visible;
  }

  clearTrail(id) {
    const b = this.ball(id);
    b.trailN = 0;
    b.trail.geometry.setDrawRange(0, 0);
  }

  pushTrail(b, x, y, z) {
    if (b.trailN >= TRAIL_MAX) return;
    const attr = b.trail.geometry.attributes.position;
    attr.setXYZ(b.trailN, x, z, -y);
    b.trailN++;
    attr.needsUpdate = true;
    b.trail.geometry.setDrawRange(0, b.trailN);
  }

  /** Animate a simulated path. Resolves when the ball stops. */
  playShot(id, path, { speed = 1, onLand } = {}) {
    return new Promise((resolve) => {
      const b = this.ball(id);
      this.anim = { id, path, t0: performance.now(), speed, resolve, b, landed: false, onLand, lastIdx: 0, lastTrailT: -1 };
    });
  }

  // ---------- aiming ----------
  /**
   * Aim line on the ground. With `pathPts` ([[x, y], …], e.g. a shaped shot's predicted flight)
   * it follows that curve; otherwise it's straight along the heading.
   */
  showAim(from, headingDeg, dist, visible = true, putting = false, pathPts = null) {
    this.aimLine.visible = this.targetRing.visible = visible;
    if (!visible) return;
    const h = (headingDeg * Math.PI) / 180;
    const attr = this.aimLine.geometry.attributes.position;
    const n = 40;
    let ex = 0, ey = 0;
    for (let i = 0; i <= n; i++) {
      if (pathPts && pathPts.length > 1) {
        const f = (i / n) * (pathPts.length - 1);
        const j = Math.min(pathPts.length - 2, Math.floor(f)), u = f - j;
        ex = pathPts[j][0] + (pathPts[j + 1][0] - pathPts[j][0]) * u;
        ey = pathPts[j][1] + (pathPts[j + 1][1] - pathPts[j][1]) * u;
      } else {
        const d = (dist * i) / n;
        ex = from[0] + Math.sin(h) * d; ey = from[1] + Math.cos(h) * d;
      }
      attr.setXYZ(i, ex, this.course.heightAt(ex, ey) + 0.3, -ey);
    }
    attr.needsUpdate = true;
    this.aimLine.geometry.computeBoundingSphere();
    this.aimLine.computeLineDistances();
    this.targetRing.position.set(ex, this.course.heightAt(ex, ey) + 0.25, -ey);
    this.targetRing.scale.setScalar(putting ? 0.1 : Math.max(1, dist / 60));
    this.wake();
  }

  /** Dashed "ghost" flight of a practice swing (path: [[x, y, z, t], …]); null hides it. */
  showGhost(path) {
    if (!this.ghost) {
      const g = new THREE.BufferGeometry();
      g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(TRAIL_MAX * 3), 3));
      this.ghost = new THREE.Line(g, new THREE.LineDashedMaterial({ color: 0x9be3ff, dashSize: 1.5, gapSize: 1, transparent: true, opacity: 0.9 }));
      this.ghost.frustumCulled = false;
      this.scene.add(this.ghost);
    }
    this.ghost.visible = !!path;
    if (!path) return;
    const attr = this.ghost.geometry.attributes.position;
    const n = Math.min(path.length, TRAIL_MAX);
    for (let i = 0; i < n; i++) attr.setXYZ(i, path[i][0], path[i][2] + 0.05, -path[i][1]);
    attr.needsUpdate = true;
    this.ghost.geometry.setDrawRange(0, n);
    this.ghost.computeLineDistances();
    this.wake();
  }

  /** Slope arrows on the putting surface (downhill direction; longer + redder = steeper). */
  showGreenGrid(center, radius = 14, visible = true) {
    if (this.greenGrid) { this.courseGroup.remove(this.greenGrid); this.greenGrid.geometry.dispose(); this.greenGrid = null; }
    if (!visible) return;
    const step = 1.5;
    const spots = [];
    for (let y = center[1] - radius; y <= center[1] + radius; y += step) {
      for (let x = center[0] - radius; x <= center[0] + radius; x += step) {
        const code = this.course.surfaceCodeAt(x, y);
        if (code === SURF.green || code === SURF.fringe) spots.push([x, y]);
      }
    }
    if (!spots.length) return; // never draw an empty instanced mesh
    const geo = new THREE.ConeGeometry(0.12, 0.6, 4);
    geo.rotateX(Math.PI / 2); // point along +z
    const mesh = new THREE.InstancedMesh(geo, new THREE.MeshBasicMaterial({ transparent: true, opacity: 0.75, depthWrite: false }), spots.length);
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), p = new THREE.Vector3();
    const col = new THREE.Color();
    spots.forEach(([x, y], i) => {
      const n = this.course.normalAt(x, y);
      const slope = Math.hypot(n[0], n[1]) / n[2]; // rise over run
      const yaw = Math.atan2(n[0], -n[1]);
      q.setFromAxisAngle(new THREE.Vector3(0, 1, 0), yaw);
      const k = Math.min(1, slope / 0.04);
      sc.set(1, 1, 0.4 + k * 1.2);
      p.copy(toThree(x, y, this.course.heightAt(x, y) + 0.06));
      mesh.setMatrixAt(i, m.compose(p, q, sc));
      col.setHSL(0.33 - 0.33 * k, 0.9, 0.55);
      mesh.setColorAt(i, col);
    });
    this.greenGrid = mesh;
    this.courseGroup.add(mesh);
    this.wake();
  }

  // ---------- cameras ----------
  cameraAddress(ball, headingDeg, putting = false, pin = null) {
    const h = (headingDeg * Math.PI) / 180;
    const dPin = pin ? Math.hypot(pin[0] - ball[0], pin[1] - ball[1]) : 10;
    const back = putting ? 3 + dPin * 0.25 : 9, up = putting ? 1.3 + dPin * 0.15 : 3.2;
    const bx = ball[0] - Math.sin(h) * back, by = ball[1] - Math.cos(h) * back;
    const ground = Math.max(this.course.heightAt(bx, by), ball[2]);
    this.camTarget.pos.copy(toThree(bx, by, ground + up));
    const ahead = putting ? dPin * 0.6 : 60;
    const lx = ball[0] + Math.sin(h) * ahead, ly = ball[1] + Math.cos(h) * ahead;
    this.camTarget.look.copy(toThree(lx, ly, this.course.heightAt(lx, ly) + (putting ? 0 : 2)));
    this.camTarget.lerp = 0.08;
    this.camMode = 'address';
    this.wake();
  }

  cameraOverview(a, b) {
    const mx = (a[0] + b[0]) / 2, my = (a[1] + b[1]) / 2;
    const d = Math.hypot(b[0] - a[0], b[1] - a[1]);
    const h = Math.atan2(b[0] - a[0], b[1] - a[1]);
    const cx = a[0] - Math.sin(h) * d * 0.35, cy = a[1] - Math.cos(h) * d * 0.35;
    this.camTarget.pos.copy(toThree(cx, cy, this.course.heightAt(cx, cy) + d * 0.45 + 30));
    this.camTarget.look.copy(toThree(mx + Math.sin(h) * d * 0.1, my + Math.cos(h) * d * 0.1, this.course.heightAt(mx, my)));
    this.camTarget.lerp = 0.025;
    this.camMode = 'overview';
    this.wake();
  }

  snapCamera() {
    this.camera.position.copy(this.camTarget.pos);
    this.lookCur.copy(this.camTarget.look);
    this.wake();
  }

  /** Force full-rate rendering for a while (something visible changed). */
  wake() { this.idleFrames = 0; }

  // ---------- frame loop ----------
  frame() {
    const dt = Math.min(0.05, this.clock.getDelta());
    const now = performance.now();
    if (this.paused || !this.course) return;
    this.frameNo++;

    // Idle: camera settled, nothing flying, no rain -> render ~15 fps (just the flag moving).
    const moving = this.anim || this.rain || this.camera.position.distanceToSquared(this.camTarget.pos) > 1e-4 || this.lookCur.distanceToSquared(this.camTarget.look) > 1e-4;
    this.idleFrames = moving ? 0 : this.idleFrames + 1;
    const idle = this.idleFrames > 30;
    if (idle && this.frameNo % 4 !== 0) return;
    this.trackPerf(now, idle);
    const cpu0 = performance.now();

    if (this.anim) this.stepAnim(now);

    // Flag ripples in the wind.
    if (this.cloth) {
      const pos = this.cloth.geometry.attributes.position;
      const tt = now / 1000;
      const amp = 0.06 * (0.3 + Math.min(1, this.windSpeed / 8));
      for (let i = 0; i < pos.count; i++) {
        const x = pos.getX(i);
        pos.setZ(i, Math.sin(x * 6 - tt * (4 + this.windSpeed)) * amp * x);
      }
      pos.needsUpdate = true;
      this.cloth.rotation.y = -(this.windDir - Math.PI / 2);
    }
    if (this.clouds?.visible) this.clouds.rotation.y += dt * 0.002 * (1 + this.windSpeed / 5);
    if (this.waterNormal) { this.waterNormal.offset.x += dt * 0.02 * (1 + this.windSpeed / 4); this.waterNormal.offset.y += dt * 0.013; }

    // Keep ball markers readable at any distance.
    for (const b of this.balls.values()) {
      if (!b.mesh.visible) continue;
      const p = b.mesh.position;
      const d = this.camera.position.distanceTo(p);
      const s = Math.max(1, d * 0.006);
      b.mesh.scale.setScalar(s);
      b.marker.position.copy(p).y += 0.0214 * s + d * 0.006;
      b.marker.scale.setScalar(Math.max(0.03, d * 0.0035));
      b.marker.visible = d > 25;
      const gz = this.course.heightAt(b.pos[0], b.pos[1]);
      b.shadow.position.set(p.x, gz + 0.03, p.z);
      b.shadow.scale.setScalar(0.03 * s * 1.3);
    }

    // Camera smoothing.
    const k = 1 - Math.pow(1 - this.camTarget.lerp, dt * 60);
    this.camera.position.lerp(this.camTarget.pos, k);
    this.lookCur.lerp(this.camTarget.look, Math.min(1, k * 1.4));
    const wp = this.camera.position;
    const gz = this.course.heightAt(wp.x, -wp.z);
    if (wp.y < gz + 1) wp.y = gz + 1;
    this.camera.lookAt(this.lookCur);

    if (this.rain) {
      this.rain.position.set(wp.x, wp.y - 20, wp.z);
      const p = this.rain.geometry.attributes.position;
      for (let i = 0; i < p.count; i++) { let y = p.getY(i) - dt * 25; if (y < 0) y += 80; p.setY(i, y); }
      p.needsUpdate = true;
    }
    this.renderer.render(this.scene, this.camera);
    // CPU time spent on this frame (JS + three.js command submission; GPU work is asynchronous).
    this.cpuEma = (this.cpuEma ?? 0) * 0.95 + (performance.now() - cpu0) * 0.05;
  }

  /** Frame-time stats (window.__ggPerf) and adaptive resolution in auto mode. */
  trackPerf(now, idle) {
    if (this.lastFrameAt && !idle) {
      this.frameTimes.push(now - this.lastFrameAt);
      if (this.frameTimes.length >= 90) {
        const s = [...this.frameTimes].sort((a, b) => a - b);
        const p50 = s[Math.floor(s.length * 0.5)], p95 = s[Math.floor(s.length * 0.95)];
        Object.assign(this.perf, {
          fps: Math.round(1000 / (s.reduce((a, b) => a + b, 0) / s.length)), p50: Math.round(p50 * 10) / 10, p95: Math.round(p95 * 10) / 10,
          drawCalls: this.renderer.info.render.calls, triangles: this.renderer.info.render.triangles,
          cpuMs: Math.round((this.cpuEma ?? 0) * 10) / 10,
        });
        this.frameTimes.length = 0;
        // Adaptive resolution on every preset: step down quickly when frames run long, back up
        // slowly once they've been comfortably fast for a while (60 Hz -> 16.7 ms frames).
        const old = this.renderScale;
        if (p95 > 26) { this.renderScale = Math.max(0.6, this.renderScale - 0.1); this.goodWindows = 0; }
        else if (p95 < 19.5) { if (++this.goodWindows >= 2) { this.renderScale = Math.min(1, this.renderScale + 0.05); this.goodWindows = 0; } }
        else this.goodWindows = 0;
        if (old !== this.renderScale) { this.perf.scale = Math.round(this.renderScale * 100) / 100; this.resize(); }
      }
    }
    this.lastFrameAt = idle ? null : now;
  }

  stepAnim(now) {
    const a = this.anim;
    const t = ((now - a.t0) / 1000) * a.speed;
    const path = a.path;
    let i = a.lastIdx;
    while (i < path.length - 1 && path[i + 1][3] <= t) i++;
    a.lastIdx = i;
    const p0 = path[i], p1 = path[Math.min(i + 1, path.length - 1)];
    const f = p1[3] > p0[3] ? Math.min(1, (t - p0[3]) / (p1[3] - p0[3])) : 1;
    const x = p0[0] + (p1[0] - p0[0]) * f, y = p0[1] + (p1[1] - p0[1]) * f, z = p0[2] + (p1[2] - p0[2]) * f;
    this.setBall(a.id, [x, y, z]);
    if (t - a.lastTrailT > 0.03) { this.pushTrail(a.b, x, y, z + 0.05); a.lastTrailT = t; }
    // Chase cam: behind and above, looking at the ball; widen as it flies.
    const ground = this.course.heightAt(x, y);
    const height = z - ground;
    const start = path[0];
    const dx = x - start[0], dy = y - start[1];
    const d = Math.hypot(dx, dy);
    const hd = d > 1 ? Math.atan2(dx, dy) : 0;
    if (!a.landed && height < 0.3 && t > 0.5) { a.landed = true; a.onLand?.([x, y, z]); }
    if (d > 2 || height > 2) {
      const back = 18 + d * 0.12;
      const cx = x - Math.sin(hd) * back, cy = y - Math.cos(hd) * back;
      this.camTarget.pos.set(cx, Math.max(z, ground) + 6 + height * 0.25, -cy);
      this.camTarget.look.set(x, z, -y);
      this.camTarget.lerp = 0.09;
    }
    if (t >= path[path.length - 1][3]) {
      const r = a.resolve;
      this.anim = null;
      r();
    }
  }
}

const TRAIL_MAX = 2048;
const ZERO_MATRIX = new THREE.Matrix4().makeScale(0, 0, 0);

/** Pixel bounding box of a world ring. */
function ringBox(ring, tx, ty) {
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
  for (const [x, y] of ring) { const px = tx(x), py = ty(y); x0 = Math.min(x0, px); x1 = Math.max(x1, px); y0 = Math.min(y0, py); y1 = Math.max(y1, py); }
  return [x0, y0, x1, y1];
}

/** Canopy-only foliage sprite (no trunk) for near 3D trees. */
function canopyTexture(kind) {
  const W = 256, H = 256;
  const cv = document.createElement('canvas');
  cv.width = W; cv.height = H;
  const ctx = cv.getContext('2d');
  const rng = mulberry32(kind.length * 131);
  const leaf = (x, y, r, shade) => {
    const g = ctx.createRadialGradient(x - r * 0.3, y - r * 0.35, r * 0.1, x, y, r);
    g.addColorStop(0, `hsl(98, 48%, ${50 + shade}%)`);
    g.addColorStop(0.6, `hsl(104, 52%, ${32 + shade}%)`);
    g.addColorStop(1, `hsl(112, 58%, ${18 + shade}%)`);
    ctx.fillStyle = g;
    ctx.beginPath(); ctx.arc(x, y, r, 0, 6.3); ctx.fill();
  };
  if (kind === 'conifer') {
    for (let layer = 0; layer < 12; layer++) {
      const y = 12 + layer * 19, w = 12 + layer * 9;
      for (let k = 0; k < 4; k++) {
        ctx.fillStyle = `hsl(${118 + rng() * 14}, 42%, ${16 + rng() * 14}%)`;
        ctx.beginPath(); ctx.moveTo(W / 2 + (rng() - 0.5) * 8, y - 16); ctx.lineTo(W / 2 + w * (0.8 + rng() * 0.3), y + 26); ctx.lineTo(W / 2 - w * (0.8 + rng() * 0.3), y + 26); ctx.closePath(); ctx.fill();
      }
    }
  } else {
    const n = kind === 'round' ? 140 : 90;
    for (let i = 0; i < n; i++) {
      const a = rng() * 6.3, d = Math.sqrt(rng()) * (kind === 'round' ? 100 : 80);
      const cy = kind === 'round' ? 120 : 90;
      leaf(W / 2 + Math.cos(a) * d, cy + Math.sin(a) * d * (kind === 'round' ? 0.9 : 0.6), 8 + rng() * 16, (rng() - 0.5) * 14);
    }
    // Small branches showing through gaps.
    ctx.strokeStyle = 'rgba(70,52,38,0.8)'; ctx.lineWidth = 2;
    for (let i = 0; i < 10; i++) { ctx.beginPath(); ctx.moveTo(W / 2, H); ctx.lineTo(W / 2 + (rng() - 0.5) * 160, 60 + rng() * 120); ctx.stroke(); }
  }
  const tex = new THREE.CanvasTexture(cv);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.generateMipmaps = true;
  tex.minFilter = THREE.LinearMipmapLinearFilter;
  return tex;
}

/** A clump of grass blades with alpha. */
function tuftTexture() {
  const S = 128;
  const cv = document.createElement('canvas');
  cv.width = cv.height = S;
  const ctx = cv.getContext('2d');
  const rng = mulberry32(77);
  for (let i = 0; i < 70; i++) {
    const x = S / 2 + (rng() - 0.5) * S * 0.7, lean = (rng() - 0.5) * 40, hgt = S * (0.5 + rng() * 0.5);
    ctx.strokeStyle = `hsl(${85 + rng() * 25}, ${40 + rng() * 20}%, ${25 + rng() * 25}%)`;
    ctx.lineWidth = 1.5 + rng() * 2;
    ctx.beginPath(); ctx.moveTo(x, S); ctx.quadraticCurveTo(x + lean * 0.3, S - hgt * 0.6, x + lean, S - hgt); ctx.stroke();
  }
  const tex = new THREE.CanvasTexture(cv);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

/** Tileable ripple normal map for water. */
function waterNormalTexture() {
  const S = 128;
  const cv = document.createElement('canvas');
  cv.width = cv.height = S;
  const ctx = cv.getContext('2d');
  const img = ctx.createImageData(S, S);
  const hgt = (x, y) => Math.sin((x / S) * 6.283 * 3) * 0.5 + Math.sin(((x + y) / S) * 6.283 * 5) * 0.3 + Math.cos((y / S) * 6.283 * 4) * 0.4;
  for (let y = 0; y < S; y++) {
    for (let x = 0; x < S; x++) {
      const dx = hgt(x + 1, y) - hgt(x - 1, y), dy = hgt(x, y + 1) - hgt(x, y - 1);
      const l = Math.hypot(dx, dy, 1);
      const o = (y * S + x) * 4;
      img.data[o] = (dx / l * 0.5 + 0.5) * 255; img.data[o + 1] = (dy / l * 0.5 + 0.5) * 255; img.data[o + 2] = (1 / l * 0.5 + 0.5) * 255; img.data[o + 3] = 255;
    }
  }
  ctx.putImageData(img, 0, 0);
  const tex = new THREE.CanvasTexture(cv);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
  return tex;
}

// ---------- generated textures ----------

/** Alternating mowing stripes clipped to the current path. */
function stripes(ctx, W, H, band, angle, light, dark) {
  ctx.save();
  ctx.clip('evenodd');
  ctx.translate(W / 2, H / 2);
  ctx.rotate(angle);
  const R = Math.hypot(W, H);
  for (let k = -R, i = 0; k < R; k += band, i++) {
    const c = i % 2 ? light : dark;
    if (!c) continue;
    ctx.fillStyle = c;
    ctx.fillRect(k, -R, band, 2 * R);
  }
  ctx.restore();
}

/** Grayscale grass-blade noise, tiled at a few metres to add close-up detail to the terrain. */
function grassDetailTexture() {
  const S = 256;
  const cv = document.createElement('canvas');
  cv.width = cv.height = S;
  const ctx = cv.getContext('2d');
  ctx.fillStyle = '#808080';
  ctx.fillRect(0, 0, S, S);
  const rng = mulberry32(21);
  for (let i = 0; i < 9000; i++) {
    const x = rng() * S, y = rng() * S, l = 2 + rng() * 6, v = Math.floor(90 + rng() * 80);
    ctx.strokeStyle = `rgba(${v},${v},${v},0.55)`;
    ctx.lineWidth = 0.7 + rng();
    ctx.beginPath(); ctx.moveTo(x, y); ctx.lineTo(x + (rng() - 0.5) * 2, y - l); ctx.stroke();
    // wrap so the texture tiles seamlessly
    if (y - l < 0) { ctx.beginPath(); ctx.moveTo(x, y + S); ctx.lineTo(x, y + S - l); ctx.stroke(); }
  }
  for (let i = 0; i < 60; i++) {
    const v = rng() < 0.5 ? 'rgba(60,60,60,0.10)' : 'rgba(200,200,200,0.08)';
    ctx.fillStyle = v;
    ctx.beginPath(); ctx.arc(rng() * S, rng() * S, 10 + rng() * 30, 0, 6.3); ctx.fill();
  }
  const tex = new THREE.CanvasTexture(cv);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
  tex.generateMipmaps = true;
  tex.minFilter = THREE.LinearMipmapLinearFilter;
  return tex;
}

/**
 * Close-up grass detail: tiled blade texture multiplied into the colour (fading out with distance to
 * avoid shimmer) and, with `normals`, a matching bump that makes the turf catch the light.
 */
function addGrassDetail(material, renderer, normals = false) {
  const detail = grassDetailTexture();
  detail.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy());
  material.onBeforeCompile = (shader) => {
    shader.uniforms.detailMap = { value: detail };
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nvarying vec2 vGround;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\nvGround = (modelMatrix * vec4(position, 1.0)).xz;');
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', '#include <common>\nuniform sampler2D detailMap;\nvarying vec2 vGround;')
      .replace('#include <map_fragment>', `#include <map_fragment>
        float camDist = length(vViewPosition);
        float near = 1.0 - smoothstep(20.0, 160.0, camDist);
        float d1 = texture2D(detailMap, vGround * 0.45).r;
        float d2 = texture2D(detailMap, vGround * 0.031).r;
        diffuseColor.rgb *= mix(1.0, 0.55 + d1 * 0.9, near * 0.6) * (0.9 + d2 * 0.2);`)
      .replace('#include <normal_fragment_maps>', normals ? `#include <normal_fragment_maps>
        if (near > 0.01) {
          float e = 0.04;
          float hx = texture2D(detailMap, (vGround + vec2(e, 0.0)) * 0.45).r;
          float hz = texture2D(detailMap, (vGround + vec2(0.0, e)) * 0.45).r;
          vec3 tx = normalize((viewMatrix * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
          vec3 tz = normalize((viewMatrix * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
          normal = normalize(normal + ((d1 - hx) * tx + (d1 - hz) * tz) * 2.5 * near);
        }` : '#include <normal_fragment_maps>');
  };
}

/** Painted tree sprite with alpha: 'round' deciduous, 'conifer', or 'tall' (pine-like). */
function treeTexture(kind) {
  const W = 128, H = 256;
  const cv = document.createElement('canvas');
  cv.width = W; cv.height = H;
  const ctx = cv.getContext('2d');
  const rng = mulberry32(kind.length * 97);
  // trunk
  ctx.fillStyle = '#5b4330';
  const trunkTop = kind === 'tall' ? 70 : kind === 'round' ? 150 : 200;
  ctx.fillRect(W / 2 - (kind === 'round' ? 6 : 4), trunkTop, kind === 'round' ? 12 : 8, H - trunkTop);
  const leaf = (x, y, r, shade) => {
    const g = ctx.createRadialGradient(x - r * 0.3, y - r * 0.35, r * 0.1, x, y, r);
    g.addColorStop(0, `hsl(100, 45%, ${46 + shade}%)`);
    g.addColorStop(0.7, `hsl(105, 50%, ${30 + shade}%)`);
    g.addColorStop(1, `hsl(110, 55%, ${20 + shade}%)`);
    ctx.fillStyle = g;
    ctx.beginPath(); ctx.arc(x, y, r, 0, 6.3); ctx.fill();
  };
  if (kind === 'round') {
    for (let i = 0; i < 46; i++) {
      const a = rng() * 6.3, d = Math.sqrt(rng()) * 44;
      leaf(W / 2 + Math.cos(a) * d, 92 + Math.sin(a) * d * 1.15, 14 + rng() * 14, (rng() - 0.5) * 10);
    }
  } else if (kind === 'conifer') {
    for (let layer = 0; layer < 9; layer++) {
      const y = 18 + layer * 22, w = 10 + layer * 6.5;
      ctx.fillStyle = `hsl(${120 + rng() * 10}, 40%, ${18 + rng() * 10}%)`;
      ctx.beginPath(); ctx.moveTo(W / 2, y - 14); ctx.lineTo(W / 2 + w, y + 22); ctx.lineTo(W / 2 - w, y + 22); ctx.closePath(); ctx.fill();
    }
  } else {
    for (let i = 0; i < 26; i++) {
      const a = rng() * 6.3, d = Math.sqrt(rng()) * 34;
      leaf(W / 2 + Math.cos(a) * d * 1.2, 40 + Math.sin(a) * d * 0.7, 10 + rng() * 10, (rng() - 0.5) * 12 - 6);
    }
  }
  const tex = new THREE.CanvasTexture(cv);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.generateMipmaps = true;
  tex.minFilter = THREE.LinearMipmapLinearFilter;
  return tex;
}

/** Soft cumulus clouds painted on an equirectangular strip (alpha), for the upper sky dome. */
function cloudTexture() {
  const W = 1024, H = 256;
  const cv = document.createElement('canvas');
  cv.width = W; cv.height = H;
  const ctx = cv.getContext('2d');
  const rng = mulberry32(31);
  for (let c = 0; c < 26; c++) {
    const cx = rng() * W, cy = H * (0.45 + rng() * 0.45), size = 20 + rng() * 45;
    for (let i = 0; i < 14; i++) {
      const x = cx + (rng() - 0.5) * size * 3, y = cy + (rng() - 0.5) * size * 0.6, r = size * (0.4 + rng() * 0.6);
      for (const dx of [0, -W, W]) {
        const g = ctx.createRadialGradient(x + dx, y, 0, x + dx, y, r);
        g.addColorStop(0, 'rgba(255,255,255,0.55)');
        g.addColorStop(1, 'rgba(255,255,255,0)');
        ctx.fillStyle = g;
        ctx.beginPath(); ctx.arc(x + dx, y, r, 0, 6.3); ctx.fill();
      }
    }
  }
  const tex = new THREE.CanvasTexture(cv);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.wrapS = THREE.RepeatWrapping;
  return tex;
}

/** Minimal geometry merge (positions, normals, uvs, indices) — avoids pulling in addons. */
function mergeGeometries(list) {
  const out = new THREE.BufferGeometry();
  const pos = [], nrm = [], uv = [], idx = [];
  let base = 0;
  for (const g of list) {
    pos.push(...g.attributes.position.array);
    nrm.push(...g.attributes.normal.array);
    uv.push(...g.attributes.uv.array);
    for (const i of g.index.array) idx.push(i + base);
    base += g.attributes.position.count;
  }
  out.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  out.setAttribute('normal', new THREE.Float32BufferAttribute(nrm, 3));
  out.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  out.setIndex(idx);
  return out;
}

export { toThree };
