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
const SURFACE_VERSION = 1; // bump when the ground painting changes
export const QUALITY = {
  low: { pixelRatio: 1, lod: [2, 4, 8], lodDist: [240, 650], trees: 2500, nearTrees: 0, ppm: 1.5, maxTex: 2048, detail: false, normals: false, tufts: 0, shadows: false, scale: 1 },
  medium: { pixelRatio: 1, lod: [1, 2, 4], lodDist: [280, 750], trees: 6000, nearTrees: 0, ppm: 2.5, maxTex: 3072, detail: true, normals: true, tufts: 0, shadows: false, scale: 1 },
  high: { pixelRatio: 1.5, lod: [1, 1, 2], lodDist: [380, 950], trees: 12000, nearTrees: 0, ppm: 4, maxTex: 4096, detail: true, normals: true, tufts: 0, shadows: true, scale: 0.9 },
  // Phone host (flagship GPU, streamed to the TV): full 1080p, finest terrain everywhere, sharper
  // ground texture and 4K shadow maps.
  ultra: { pixelRatio: 2, lod: [1, 1, 1], lodDist: [500, 1200], trees: 20000, nearTrees: 0, ppm: 5, maxTex: 4096, detail: true, normals: true, tufts: 0, shadows: true, shadowMap: 4096, scale: 1 },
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
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: opts.antialias ?? !this.tv, powerPreference: 'high-performance' });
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
    // TVs: the GPU ran 18 ms/frame at 0.9 scale (41% janky frames in gfxinfo) — cap lower.
    this.maxScale = this.tv && !opts.antialias ? 0.8 : 1;
    this.fpsCap = 60; // 30 when the host is hot (phone thermal API) or asked to save power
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
    this.renderScale = Math.min(this.maxScale ?? 1, this.q.scale); // fresh start for adaptive resolution
    this.goodWindows = 0;
    this.struggles = 0;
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
          // Same tone mapping + colour conversion as the fogged ground, so the horizon matches exactly.
          #include <tonemapping_fragment>
          #include <colorspace_fragment>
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
    const t0 = performance.now();
    const lt = (this.loadTimes = {});
    let lap = t0;
    const mark = (k) => { const n = performance.now(); lt[k] = Math.round(n - lap); lap = n; };
    const trees = this.treeSpots(course);
    grp.add(this.buildTerrain(course, trees)); // includes painting the ground texture
    mark('terrain+texture');
    lt.texture = this.texMs;
    lt.textureCached = this.surfaceFromCache ? 1 : 0;
    grp.add(this.buildTrees(course, trees));
    mark('trees');
    grp.add(this.buildWater(course));
    mark('water');
    this.flag = this.buildFlag();
    grp.add(this.flag);
    // Sun shadows (High): a shadow camera that follows the action.
    this.sun.castShadow = this.q.shadows;
    if (this.q.shadows) {
      const sc = this.sun.shadow;
      sc.mapSize.set(this.q.shadowMap ?? 2048, this.q.shadowMap ?? 2048);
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
    if (this.q.shadows) {
      const gz = this.course.heightAt(x, y);
      this.sun.target.position.set(x, gz, -y);
      this.sun.position.copy(this.sun.target.position).addScaledVector(SUN, 600);
      this.sun.target.updateMatrixWorld();
    }
    this.wake();
  }

  /** The course's own tree list (shared with the physics): [x, y, h, kind, w]. */
  treeSpots(course) {
    return course.trees.map((t) => [t.x, t.y, t.h, t.kind, t.w]);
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
    const tTex = performance.now();
    const mat = new THREE.MeshLambertMaterial({ map: this.buildSurfaceTexture(course, trees) });
    this.texMs = Math.round(performance.now() - tTex);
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

  /** Cache key for the painted ground: anything that changes the pixels changes the key. */
  surfaceKey(course) {
    const maxTex = Math.min(this.renderer.capabilities.maxTextureSize, this.tv ? this.q.maxTex : this.q.maxTex * 2);
    let h = 2166136261;
    const str = JSON.stringify(course.data.features) + course.data.id + (course.data.version ?? '');
    for (let i = 0; i < str.length; i += 7) h = Math.imul(h ^ str.charCodeAt(i), 16777619);
    return `https://gyrogolf.cache/surface/v${SURFACE_VERSION}/${encodeURIComponent(course.data.id)}/${this.effectiveQuality}-${maxTex}-${this.q.shadows ? 1 : 0}-${(h >>> 0).toString(36)}-${str.length}.webp`;
  }

  /** Look up a previously painted ground texture (call before loadCourse; it's async). */
  async prefetchSurface(course) {
    this.cachedSurface = null;
    try {
      if (!('caches' in window)) return false;
      const key = this.surfaceKey(course);
      const res = await (await caches.open('gg-surface')).match(key);
      if (!res) return false;
      this.cachedSurface = { key, bitmap: await createImageBitmap(await res.blob(), { imageOrientation: 'flipY' }) };
      return true;
    } catch (e) {
      console.warn('surface cache read failed', e);
      return false;
    }
  }

  surfaceTexture(img, flipped) {
    const tex = img instanceof HTMLCanvasElement ? new THREE.CanvasTexture(img) : new THREE.Texture(img);
    if (flipped) tex.flipY = false; // ImageBitmaps were flipped at decode time
    tex.needsUpdate = true;
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.anisotropy = Math.min(8, this.renderer.capabilities.getMaxAnisotropy());
    tex.generateMipmaps = true;
    tex.minFilter = THREE.LinearMipmapLinearFilter;
    return tex;
  }

  buildSurfaceTexture(course, trees) {
    const key = this.surfaceKey(course);
    if (this.cachedSurface?.key === key) {
      const bmp = this.cachedSurface.bitmap;
      this.cachedSurface = null;
      this.surfaceFromCache = true;
      const tex = this.surfaceTexture(bmp, true);
      tex.onUpdate = () => bmp.close?.();
      return tex;
    }
    this.surfaceFromCache = false;
    const tex = this.paintSurfaceTexture(course, trees);
    return tex;
  }

  paintSurfaceTexture(course, trees) {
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
    const tex = this.surfaceTexture(cv, false);
    // Save it so the next load of this course skips painting (the slowest step on a TV). toBlob
    // snapshots the pixels now and encodes off the main thread.
    const key = this.surfaceKey(course);
    let snap = false;
    try {
      if ('caches' in window) {
        cv.toBlob((blob) => {
          if (!blob) return;
          caches.open('gg-surface').then(async (c) => {
            const prefix = key.slice(0, key.lastIndexOf('/') + 1);
            for (const r of await c.keys()) if (r.url.startsWith(prefix) && r.url !== key) await c.delete(r);
            await c.put(key, new Response(blob, { headers: { 'Content-Type': 'image/webp' } }));
          }).catch(() => {});
        }, 'image/webp', 0.9);
        snap = true;
      }
    } catch (e) { console.warn('surface cache write failed', e); }
    // Once it's on the GPU, drop the canvas pixels (tens of MB on a TV).
    tex.onUpdate = () => { if (snap) setTimeout(() => { cv.width = 1; cv.height = 1; }, 0); else { cv.width = 1; cv.height = 1; } };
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
   * Trees: camera-facing billboards (rotate about their trunk to face the viewer, so a card is never
   * seen edge-on), drawn from high-resolution procedural sprites of three species. On High they
   * cast real shadows (the depth pass turns them to face the sun).
   */
  buildTrees(course, spots) {
    const rng = mulberry32(5);
    const g = new THREE.Group();
    const kinds = ['oak', 'pine', 'tall'];
    const geo = new THREE.PlaneGeometry(1, 1);
    geo.translate(0, 0.5, 0);
    const res = this.effectiveQuality === 'low' ? 1 : 2;
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), p = new THREE.Vector3();
    for (let ti = 0; ti < 3; ti++) {
      const list = spots.filter((sp) => sp[3] === ti);
      if (!list.length) continue;
      const tex = treeSprite(kinds[ti], res);
      const mat = new THREE.MeshBasicMaterial({ map: tex, alphaTest: 0.5, side: THREE.DoubleSide });
      billboard(mat);
      const mesh = new THREE.InstancedMesh(geo, mat, list.length);
      mesh.frustumCulled = false; // instances are spread over the whole course
      list.forEach(([x, y, h, , width], i) => {
        // Same position and size the physics uses (course.trees), so what you see is what you hit.
        const gz = this.course.heightAt(x, y);
        p.set(x, gz - 0.25, -y); sc.set(width, h, 1);
        mesh.setMatrixAt(i, m.compose(p, q, sc));
        mesh.setColorAt(i, new THREE.Color().setHSL(0.25 + rng() * 0.05, 0.1 + rng() * 0.15, 0.82 + rng() * 0.18));
      });
      if (this.q.shadows) {
        mesh.castShadow = true;
        const depth = new THREE.MeshDepthMaterial({ depthPacking: THREE.RGBADepthPacking, map: tex, alphaTest: 0.5 });
        billboard(depth);
        mesh.customDepthMaterial = depth;
      }
      g.add(mesh);
    }
    return g;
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
      if (!geo.index || geo.index.count === 0) continue; // degenerate polygon: nothing to draw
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
      trail.visible = false; // empty lines are never drawn (avoids zero-count GL draws)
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
    b.trail.visible = false;
  }

  pushTrail(b, x, y, z) {
    if (b.trailN >= TRAIL_MAX) return;
    const attr = b.trail.geometry.attributes.position;
    attr.setXYZ(b.trailN, x, z, -y);
    b.trailN++;
    attr.needsUpdate = true;
    b.trail.geometry.setDrawRange(0, b.trailN);
    b.trail.visible = b.trailN > 1;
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
    this.ghost.visible = !!path && path.length > 1;
    if (!this.ghost.visible) return;
    const attr = this.ghost.geometry.attributes.position;
    const n = Math.min(path.length, TRAIL_MAX);
    for (let i = 0; i < n; i++) attr.setXYZ(i, path[i][0], path[i][2] + 0.05, -path[i][1]);
    attr.needsUpdate = true;
    this.ghost.geometry.setDrawRange(0, n);
    this.ghost.computeLineDistances();
    this.wake();
  }

  /**
   * Practice putt: a translucent ghost ball rolls the predicted path in real time, leaving a faint
   * trail (the camera stays put). Replaces any previous ghost.
   */
  playGhostBall(path) {
    if (!this.ghostBall) {
      this.ghostBall = new THREE.Mesh(new THREE.SphereGeometry(0.0214 * 1.15, 16, 12), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.55, depthWrite: false }));
      this.scene.add(this.ghostBall);
    }
    this.showGhost(null);
    this.ghostBall.visible = true;
    this.ghostAnim = { path, t0: performance.now(), idx: 0 };
    this.wake();
  }

  stepGhost(now) {
    const a = this.ghostAnim;
    const t = (now - a.t0) / 1000;
    const path = a.path;
    while (a.idx < path.length - 1 && path[a.idx + 1][3] <= t) a.idx++;
    const p0 = path[a.idx], p1 = path[Math.min(a.idx + 1, path.length - 1)];
    const f = p1[3] > p0[3] ? Math.min(1, (t - p0[3]) / (p1[3] - p0[3])) : 1;
    const x = p0[0] + (p1[0] - p0[0]) * f, y = p0[1] + (p1[1] - p0[1]) * f, z = p0[2] + (p1[2] - p0[2]) * f;
    this.ghostBall.position.set(x, z + 0.0214, -y);
    this.showGhost(path.slice(0, a.idx + 1).concat([[x, y, z, t]]));
    this.idleFrames = 0;
    if (t >= path[path.length - 1][3] + 1.5) {
      this.ghostAnim = null;
      this.ghostBall.visible = false;
    }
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
    // Flat chevrons lying on the green, pointing downhill: white = gentle, yellow/red = steep.
    const shape = new THREE.Shape([new THREE.Vector2(-0.16, -0.12), new THREE.Vector2(0, 0.18), new THREE.Vector2(0.16, -0.12), new THREE.Vector2(0, -0.02)]);
    const geo = new THREE.ShapeGeometry(shape);
    geo.rotateX(-Math.PI / 2); // lie flat, pointing along -z
    geo.rotateY(Math.PI);      // point along +z (then yawed per arrow)
    const mesh = new THREE.InstancedMesh(geo, new THREE.MeshBasicMaterial({ transparent: true, opacity: 0.7, depthWrite: false, side: THREE.DoubleSide }), spots.length);
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), p = new THREE.Vector3();
    const col = new THREE.Color();
    spots.forEach(([x, y], i) => {
      const n = this.course.normalAt(x, y);
      const slope = Math.hypot(n[0], n[1]) / n[2]; // rise over run
      const yaw = Math.atan2(n[0], -n[1]);
      q.setFromAxisAngle(new THREE.Vector3(0, 1, 0), yaw);
      const k = Math.min(1, slope / 0.035);
      sc.setScalar(0.7 + k * 0.8);
      p.copy(toThree(x, y, this.course.heightAt(x, y) + 0.04));
      mesh.setMatrixAt(i, m.compose(p, q, sc));
      col.setHSL(0.15 - 0.15 * k, k * 0.95, 0.95 - 0.4 * k);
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

  /** Compile every shader and upload every texture (call behind the loading screen). */
  async warmup() {
    try {
      if (this.renderer.compileAsync) await this.renderer.compileAsync(this.scene, this.camera);
      else this.renderer.compile(this.scene, this.camera);
      this.renderer.render(this.scene, this.camera); // texture uploads + mipmaps
      this.renderer.getContext().finish(); // wait for the GPU so the load log is honest
    } catch (e) { console.warn('warmup', e); }
  }

  /** Frame-rate cap (60 or 30) and resolution ceiling: the phone host lowers them when it runs hot. */
  setBudget({ fpsCap, maxScale } = {}) {
    if (fpsCap) this.fpsCap = fpsCap;
    if (maxScale) { this.maxScale = maxScale; if (this.renderScale > maxScale) { this.renderScale = maxScale; this.perf.scale = maxScale; this.resize(); } }
    this.frameTimes.length = 0;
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
    const moving = this.anim || this.ghostAnim || this.rain || this.camera.position.distanceToSquared(this.camTarget.pos) > 1e-4 || this.lookCur.distanceToSquared(this.camTarget.look) > 1e-4;
    this.idleFrames = moving ? 0 : this.idleFrames + 1;
    const idle = this.idleFrames > 30;
    if (idle && this.frameNo % 4 !== 0) return;
    if (this.fpsCap < 60 && !idle && this.lastRenderAt && now - this.lastRenderAt < 1000 / this.fpsCap - 4) return;
    this.lastRenderAt = now;
    this.trackPerf(now, idle);
    const cpu0 = performance.now();

    if (this.anim) this.stepAnim(now);
    if (this.ghostAnim) this.stepGhost(now);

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
        const budget = 1000 / this.fpsCap;
        const missed = s.filter((t) => t > budget * 1.2).length / s.length; // frames that missed vsync
        this.perf.missed = Math.round(missed * 1000) / 10;
        if (p95 > budget * 1.55 || missed > 0.08) {
          if (this.renderScale <= 0.6 && p95 > 30 && ++this.struggles >= 3) { this.struggles = 0; this.onStruggle?.(); }
          this.renderScale = Math.max(0.6, this.renderScale - 0.1); this.goodWindows = 0;
        }
        // Only step up when there's real headroom under the 16.7 ms budget: stepping up at p95 19 ms
        // made build 6 hover right at the deadline (26% janky frames on the TV).
        else if (missed < 0.01) { if (++this.goodWindows >= 3) { this.renderScale = Math.min(this.maxScale, this.renderScale + 0.05); this.goodWindows = 0; } }
        else this.goodWindows = 0;
        this.perf.fpsCap = this.fpsCap;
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

/**
 * Turn an instanced quad into a cylindrical billboard: it keeps its position and size from the
 * instance matrix but always faces the current camera (for shadow maps, the sun).
 */
function billboard(material) {
  material.onBeforeCompile = (shader) => {
    shader.vertexShader = shader.vertexShader.replace('#include <project_vertex>', `
      vec3 bbCenter = (modelMatrix * instanceMatrix * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
      float bbW = length(instanceMatrix[0].xyz), bbH = length(instanceMatrix[1].xyz);
      vec3 camRight = vec3(viewMatrix[0][0], viewMatrix[1][0], viewMatrix[2][0]);
      vec3 bbRight = normalize(vec3(camRight.x, 0.0, camRight.z) + vec3(1e-5, 0.0, 0.0));
      vec3 bbWorld = bbCenter + bbRight * position.x * bbW + vec3(0.0, position.y * bbH, 0.0);
      vec4 mvPosition = viewMatrix * vec4(bbWorld, 1.0);
      gl_Position = projectionMatrix * mvPosition;`);
  };
}

/**
 * Procedural tree sprite: thousands of small shaded leaves in lumps (lit from the sun's side, darker
 * underneath and inside), branches showing through gaps, a trunk with bark shading.
 * kind: 'oak' (broad), 'pine' (tall conifer), 'tall' (high-canopy pine like Augusta's).
 */
const spriteCache = new Map();
function treeSprite(kind, res = 2) {
  // Painting a sprite is thousands of canvas ops; reuse it across holes/courses.
  const key = `${kind}:${res}`;
  if (spriteCache.has(key)) return spriteCache.get(key);
  const tex = paintTreeSprite(kind, res);
  spriteCache.set(key, tex);
  return tex;
}

function paintTreeSprite(kind, res) {
  const W = 128 * res, H = 256 * res, u = res;
  const cv = document.createElement('canvas');
  cv.width = W; cv.height = H;
  const ctx = cv.getContext('2d');
  const rng = mulberry32(kind.length * 977 + res);
  const trunkTop = kind === 'tall' ? 0.32 : kind === 'oak' ? 0.62 : 0.85;
  // Trunk with bark shading.
  const tw = (kind === 'oak' ? 9 : 6) * u;
  const tg = ctx.createLinearGradient(W / 2 - tw, 0, W / 2 + tw, 0);
  tg.addColorStop(0, '#3b2a1e'); tg.addColorStop(0.4, '#6a4d36'); tg.addColorStop(1, '#2c1f16');
  ctx.fillStyle = tg;
  ctx.beginPath(); ctx.moveTo(W / 2 - tw, H); ctx.lineTo(W / 2 - tw * 0.55, H * trunkTop * 0.9); ctx.lineTo(W / 2 + tw * 0.55, H * trunkTop * 0.9); ctx.lineTo(W / 2 + tw, H); ctx.fill();
  // Branches.
  ctx.strokeStyle = '#4a3526';
  for (let i = 0; i < 9; i++) {
    const y0 = H * (trunkTop + (1 - trunkTop) * rng() * 0.3);
    ctx.lineWidth = (1 + rng() * 2) * u;
    ctx.beginPath(); ctx.moveTo(W / 2, y0); ctx.quadraticCurveTo(W / 2 + (rng() - 0.5) * W * 0.5, y0 - H * 0.1, W / 2 + (rng() - 0.5) * W * 0.8, y0 - H * (0.1 + rng() * 0.25)); ctx.stroke();
  }
  // Canopy lumps.
  const lumps = [];
  if (kind === 'pine') {
    for (let k = 0; k < 9; k++) { const t = k / 8; lumps.push([W / 2 + (rng() - 0.5) * 6 * u, H * (0.06 + t * 0.74), W * (0.1 + t * 0.32), H * 0.07]); }
  } else if (kind === 'tall') {
    for (let k = 0; k < 7; k++) lumps.push([W / 2 + (rng() - 0.5) * W * 0.45, H * (0.06 + rng() * 0.24), W * (0.14 + rng() * 0.12), H * (0.05 + rng() * 0.04)]);
  } else {
    for (let k = 0; k < 11; k++) lumps.push([W / 2 + (rng() - 0.5) * W * 0.6, H * (0.12 + rng() * 0.42), W * (0.16 + rng() * 0.14), H * (0.08 + rng() * 0.06)]);
  }
  const hue = kind === 'oak' ? 92 : 118;
  const leafSize = (kind === 'oak' ? 2.6 : 2) * u;
  for (const [cx, cy, rx, ry] of lumps) {
    const n = Math.round((rx * ry) / (u * u) * 1.1);
    for (let i = 0; i < n; i++) {
      const a = rng() * Math.PI * 2, r = Math.sqrt(rng());
      const x = cx + Math.cos(a) * r * rx, y = cy + Math.sin(a) * r * ry;
      // Sphere-ish normal within the lump: lit from upper left (the sun), dark underneath/inside.
      const nx = (x - cx) / rx, ny = (y - cy) / ry;
      const light = Math.max(0, -0.55 * nx - 0.75 * ny + 0.35 * Math.sqrt(Math.max(0, 1 - nx * nx - ny * ny)));
      const l = 12 + light * 30 + (rng() - 0.5) * 8 - (r < 0.5 ? 4 : 0);
      ctx.fillStyle = `hsl(${hue + (rng() - 0.5) * 18}, ${38 + rng() * 22}%, ${l}%)`;
      ctx.beginPath(); ctx.ellipse(x, y, leafSize * (0.6 + rng() * 0.8), leafSize * (0.4 + rng() * 0.5), rng() * 3, 0, 6.3); ctx.fill();
    }
  }
  const tex = new THREE.CanvasTexture(cv);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.generateMipmaps = true;
  tex.minFilter = THREE.LinearMipmapLinearFilter;
  return tex;
}

/** Pixel bounding box of a world ring. */
function ringBox(ring, tx, ty) {
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
  for (const [x, y] of ring) { const px = tx(x), py = ty(y); x0 = Math.min(x0, px); x1 = Math.max(x1, px); y0 = Math.min(y0, py); y1 = Math.max(y1, py); }
  return [x0, y0, x1, y1];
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
