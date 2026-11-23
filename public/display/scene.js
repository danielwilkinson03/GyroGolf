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
 * Quality presets. `auto` picks medium on TVs and high elsewhere, then adapts render resolution
 * to keep the frame rate up.
 */
export const QUALITY = {
  low: { pixelRatio: 1, trees: 2500, ppm: 2, detail: false, clouds: false, water: true, maxScale: 1 },
  medium: { pixelRatio: 1.5, trees: 6000, ppm: 3, detail: true, clouds: true, water: true, maxScale: 1 },
  high: { pixelRatio: 2, trees: 14000, ppm: 4, detail: true, clouds: true, water: true, maxScale: 1 },
};

const C = {
  out: '#5d7a39', rough: '#4b8a2e', firstCut: '#579a35', deepRough: '#6e7c3b', woods: '#2e5a22',
  fairway: '#68bb3d', tee: '#72c445', fringe: '#5fb03a', green: '#7ccf4b', bunker: '#e6d6a3',
  bunkerShade: 'rgba(120, 96, 52, 0.35)', water: '#245f91', waterEdge: '#3c84b5', path: '#b6a889',
};

// Sun direction (three.js space). Shadows painted into the ground texture use the same direction.
const SUN = new THREE.Vector3(-300, 520, 200).normalize();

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
    this.renderer.toneMappingExposure = 1.05;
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
    this.renderScale = this.tv ? 0.85 : 1;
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

  /** Switch preset. Course detail (trees, textures) follows on the next loadCourse(). */
  applyQuality(name) {
    this.qualityName = QUALITY[name] || name === 'auto' ? name : 'auto';
    this.effectiveQuality = this.qualityName === 'auto' ? (this.tv ? 'medium' : 'high') : this.qualityName;
    this.perf.quality = this.qualityName === 'auto' ? `auto (${this.effectiveQuality})` : this.effectiveQuality;
    this.resize();
    if (this.clouds) this.clouds.visible = this.q.clouds;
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
    s.background = new THREE.Color(0x9fd0f0);
    s.fog = new THREE.Fog(0xc4e0f2, 450, 2800);
    this.hemi = new THREE.HemisphereLight(0xe4f2ff, 0x3a5a2a, 1.15);
    s.add(this.hemi);
    this.sun = new THREE.DirectionalLight(0xfff1d6, 2.4);
    this.sun.position.copy(SUN).multiplyScalar(600);
    s.add(this.sun);
    // Sky dome: vertical gradient with a warm glow around the sun.
    const m = new THREE.ShaderMaterial({
      side: THREE.BackSide, depthWrite: false, fog: false,
      uniforms: {
        top: { value: new THREE.Color(0x2f86d6) }, bottom: { value: new THREE.Color(0xd2eaf8) },
        sunDir: { value: SUN.clone() }, sunColor: { value: new THREE.Color(0xfff2d0) },
      },
      vertexShader: 'varying vec3 vDir; void main(){ vDir = normalize(position); gl_Position = projectionMatrix*modelViewMatrix*vec4(position,1.0);}',
      fragmentShader: `uniform vec3 top; uniform vec3 bottom; uniform vec3 sunDir; uniform vec3 sunColor; varying vec3 vDir;
        void main(){
          float h = clamp(vDir.y * 1.5, 0.0, 1.0);
          vec3 col = mix(bottom, top, pow(h, 0.8));
          float s = max(dot(normalize(vDir), sunDir), 0.0);
          col += sunColor * (pow(s, 400.0) * 1.5 + pow(s, 12.0) * 0.18);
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
    clouds.visible = this.q.clouds;
    this.clouds = clouds;
    s.add(clouds);
  }

  setWeather(cond) {
    const rainy = [51, 53, 55, 61, 63, 65, 80, 81, 82].includes(cond.weatherCode);
    const foggy = [45, 48].includes(cond.weatherCode);
    const overcast = cond.weatherCode >= 3;
    this.scene.fog.near = foggy ? 60 : overcast ? 320 : 450;
    this.scene.fog.far = foggy ? 500 : overcast ? 1900 : 2800;
    const u = this.sky.material.uniforms;
    u.top.value.set(overcast ? 0x8a9fb2 : 0x2f86d6);
    u.bottom.value.set(overcast ? 0xc8d2da : 0xd2eaf8);
    u.sunColor.value.set(overcast ? 0x000000 : 0xfff2d0);
    this.scene.fog.color.set(overcast ? 0xc8d2da : 0xc4e0f2);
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
      this.courseGroup.traverse((o) => { o.geometry?.dispose?.(); if (o.material) [].concat(o.material).forEach((m) => { m.map?.dispose?.(); m.dispose?.(); }); });
    }
    this.course = course;
    const grp = new THREE.Group();
    this.courseGroup = grp;
    this.scene.add(grp);
    const trees = this.treeSpots(course);
    grp.add(this.buildTerrain(course, trees));
    grp.add(this.buildTrees(course, trees));
    if (this.q.water) grp.add(this.buildWater(course));
    this.flag = this.buildFlag();
    grp.add(this.flag);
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

  buildTerrain(course, trees) {
    const t = course.t;
    const w = (t.cols - 1) * t.cellSize, h = (t.rows - 1) * t.cellSize;
    const geo = new THREE.PlaneGeometry(w, h, t.cols - 1, t.rows - 1);
    geo.rotateX(-Math.PI / 2); // plane now in x/z, +z = south
    const pos = geo.attributes.position;
    for (let r = 0; r < t.rows; r++) {
      for (let c = 0; c < t.cols; c++) {
        const i = r * t.cols + c;
        const wx = t.minX + c * t.cellSize;
        const wy = t.minY + (t.rows - 1 - r) * t.cellSize;
        pos.setXYZ(i, wx, course.heights[(t.rows - 1 - r) * t.cols + c], -wy);
      }
    }
    geo.computeVertexNormals();
    const uv = geo.attributes.uv;
    for (let i = 0; i < pos.count; i++) {
      const wx = pos.getX(i), wy = -pos.getZ(i);
      uv.setXY(i, (wx - course.sMinX) / (course.sCols * course.res), (wy - course.sMinY) / (course.sRows * course.res));
    }
    const mat = new THREE.MeshLambertMaterial({ map: this.buildSurfaceTexture(course, trees) });
    if (this.q.detail) addGrassDetail(mat, this.renderer);
    const mesh = new THREE.Mesh(geo, mat);
    // Big flat skirt so the world doesn't end at the edge of the data.
    const b = course.data.bounds;
    const skirt = new THREE.Mesh(new THREE.PlaneGeometry(12000, 12000), new THREE.MeshLambertMaterial({ color: 0x4f7432 }));
    skirt.rotation.x = -Math.PI / 2;
    let minH = Infinity;
    for (const v of course.heights) if (v < minH) minH = v;
    skirt.position.set((b.minX + b.maxX) / 2, minH - 0.6, -(b.minY + b.maxY) / 2);
    const g = new THREE.Group();
    g.add(mesh, skirt);
    return g;
  }

  buildSurfaceTexture(course, trees) {
    // Vector-draw the mapped polygons (anti-aliased edges), then add the detail a broadcast course
    // has: first cut of rough, mowing patterns, bunker shading, water banks and tree shadows.
    const maxTex = Math.min(this.renderer.capabilities.maxTextureSize, this.tv ? 4096 : 8192);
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
    // Tree shadows, cast away from the sun.
    const sx = -SUN.x, sy = SUN.z; // world (east, north) direction shadows fall
    const sl = Math.hypot(sx, sy) || 1;
    ctx.fillStyle = 'rgba(10, 35, 10, 0.28)';
    for (const [x, y, h] of trees) {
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
    return tex;
  }

  buildTrees(course, spots) {
    // Crossed billboards with painted foliage: three species, instanced per species.
    const rng = mulberry32(5);
    const g = new THREE.Group();
    const types = [treeTexture('round'), treeTexture('conifer'), treeTexture('tall')];
    const quad = (rot) => {
      const p = new THREE.PlaneGeometry(1, 1);
      p.translate(0, 0.5, 0);
      p.rotateY(rot);
      return p;
    };
    const geo = mergeGeometries([quad(0), quad(Math.PI / 2)]);
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), p = new THREE.Vector3(), up = new THREE.Vector3(0, 1, 0);
    const col = new THREE.Color();
    for (let ti = 0; ti < 3; ti++) {
      const list = spots.filter((s) => s[3] === ti);
      if (!list.length) continue;
      // Unlit: the sprites carry their own shading, and both sides of each card look the same.
      const mat = new THREE.MeshBasicMaterial({ map: types[ti], alphaTest: 0.45, side: THREE.DoubleSide });
      const mesh = new THREE.InstancedMesh(geo, mat, list.length);
      list.forEach(([x, y, h], i) => {
        const gz = this.course.heightAt(x, y);
        const width = h * (ti === 1 ? 0.55 : ti === 2 ? 0.5 : 0.8) * (0.85 + rng() * 0.3);
        p.set(x, gz - 0.2, -y); sc.set(width, h, width);
        q.setFromAxisAngle(up, rng() * Math.PI);
        mesh.setMatrixAt(i, m.compose(p, q, sc));
        col.setHSL(0.25 + rng() * 0.06, 0.2 + rng() * 0.2, 0.62 + rng() * 0.2);
        mesh.setColorAt(i, col);
      });
      g.add(mesh);
    }
    return g;
  }

  buildWater(course) {
    // A gently shiny surface over each mapped water area, sitting at its banks' average level.
    const g = new THREE.Group();
    const mat = new THREE.MeshPhongMaterial({
      color: 0x1f5f90, specular: 0xbfd8ee, shininess: 90, transparent: true, opacity: 0.88, side: THREE.DoubleSide,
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
      const mesh = new THREE.Mesh(geo, mat);
      mesh.position.y = level;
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
  showAim(from, headingDeg, dist, visible = true, putting = false) {
    this.aimLine.visible = this.targetRing.visible = visible;
    if (!visible) return;
    const h = (headingDeg * Math.PI) / 180;
    const attr = this.aimLine.geometry.attributes.position;
    const n = 40;
    let ex = 0, ey = 0;
    for (let i = 0; i <= n; i++) {
      const d = (dist * i) / n;
      ex = from[0] + Math.sin(h) * d; ey = from[1] + Math.cos(h) * d;
      attr.setXYZ(i, ex, this.course.heightAt(ex, ey) + 0.3, -ey);
    }
    attr.needsUpdate = true;
    this.aimLine.geometry.computeBoundingSphere();
    this.aimLine.computeLineDistances();
    this.targetRing.position.set(ex, this.course.heightAt(ex, ey) + 0.25, -ey);
    this.targetRing.scale.setScalar(putting ? 0.1 : Math.max(1, dist / 60));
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
        if (this.qualityName === 'auto') {
          const old = this.renderScale;
          if (p50 > 24) this.renderScale = Math.max(0.55, this.renderScale - 0.1);
          else if (p50 < 15 && p95 < 22) this.renderScale = Math.min(this.q.maxScale, this.renderScale + 0.05);
          if (old !== this.renderScale) { this.perf.scale = Math.round(this.renderScale * 100) / 100; this.resize(); }
        }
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

/** Multiply terrain colour by tiled grass detail that fades out with distance (avoids shimmer). */
function addGrassDetail(material, renderer) {
  const detail = grassDetailTexture();
  detail.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy());
  material.onBeforeCompile = (shader) => {
    shader.uniforms.detailMap = { value: detail };
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nvarying vec2 vGround;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\nvGround = position.xz;');
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', '#include <common>\nuniform sampler2D detailMap;\nvarying vec2 vGround;')
      .replace('#include <map_fragment>', `#include <map_fragment>
        float camDist = length(vViewPosition);
        float near = 1.0 - smoothstep(20.0, 140.0, camDist);
        float d1 = texture2D(detailMap, vGround * 0.45).r;
        float d2 = texture2D(detailMap, vGround * 0.031).r;
        diffuseColor.rgb *= mix(1.0, 0.55 + d1 * 0.9, near * 0.6) * (0.9 + d2 * 0.2);`);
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
