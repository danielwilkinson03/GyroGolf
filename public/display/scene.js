// Three.js rendering of a course. World frame (x east, y north, z up) maps to
// three.js as (x, z, -y) so that +y in three is up.

import * as THREE from 'three';
import { SURF } from '/shared/course.js';
import { mulberry32 } from '/shared/physics.js';

const toThree = (x, y, z) => new THREE.Vector3(x, z, -y);

const COLORS = {
  [SURF.out]: [0x5f7a3a, 0.10],
  [SURF.rough]: [0x4e8a2f, 0.10],
  [SURF.deep_rough]: [0x6f7f3a, 0.14],
  [SURF.woods]: [0x2f5a22, 0.10],
  [SURF.fairway]: [0x6bbf3f, 0.05],
  [SURF.tee]: [0x74c745, 0.03],
  [SURF.fringe]: [0x62b23c, 0.04],
  [SURF.green]: [0x7fd24c, 0.025],
  [SURF.bunker]: [0xe8d9a8, 0.06],
  [SURF.water]: [0x2b6fa8, 0.05],
  [SURF.path]: [0xb9ab8c, 0.06],
};

export class CourseScene {
  /** opts.lowPower: TV-class GPUs — 1x pixel ratio, no MSAA, smaller textures, fewer trees. */
  constructor(canvas, opts = {}) {
    this.lowPower = !!opts.lowPower;
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: !this.lowPower, powerPreference: 'high-performance' });
    this.renderer.setPixelRatio(this.lowPower ? 1 : Math.min(window.devicePixelRatio, 1.5));
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.scene = new THREE.Scene();
    this.camera = new THREE.PerspectiveCamera(50, 1, 0.1, 6000);
    this.clock = new THREE.Clock();
    this.balls = new Map();
    this.camTarget = { pos: new THREE.Vector3(0, 50, 50), look: new THREE.Vector3(), lerp: 0.06 };
    this.lookCur = new THREE.Vector3();
    this.anim = null;
    this.windDir = 0;
    this.windSpeed = 0;
    this.setupSky();
    window.addEventListener('resize', () => this.resize());
    this.resize();
    this.renderer.setAnimationLoop(() => this.frame());
  }

  resize() {
    const w = window.innerWidth, h = window.innerHeight;
    this.renderer.setSize(w, h, false);
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
  }

  setupSky() {
    const s = this.scene;
    s.background = new THREE.Color(0x9fd0f0);
    s.fog = new THREE.Fog(0xb8dcf2, 400, 2600);
    this.hemi = new THREE.HemisphereLight(0xdff1ff, 0x3a5a2a, 1.1);
    s.add(this.hemi);
    this.sun = new THREE.DirectionalLight(0xfff3dd, 2.2);
    this.sun.position.set(-300, 500, 200);
    s.add(this.sun);
    // Sky dome with a vertical gradient.
    const g = new THREE.SphereGeometry(5000, 32, 16);
    const m = new THREE.ShaderMaterial({
      side: THREE.BackSide, depthWrite: false, fog: false,
      uniforms: { top: { value: new THREE.Color(0x3d8fd6) }, bottom: { value: new THREE.Color(0xcfe8f7) } },
      vertexShader: 'varying float h; void main(){ h = normalize(position).y; gl_Position = projectionMatrix*modelViewMatrix*vec4(position,1.0);}',
      fragmentShader: 'uniform vec3 top; uniform vec3 bottom; varying float h; void main(){ gl_FragColor = vec4(mix(bottom, top, clamp(h*1.6,0.0,1.0)),1.0);}',
    });
    this.sky = new THREE.Mesh(g, m);
    s.add(this.sky);
  }

  setWeather(cond) {
    const rainy = [51, 53, 55, 61, 63, 65, 80, 81, 82].includes(cond.weatherCode);
    const foggy = [45, 48].includes(cond.weatherCode);
    const overcast = cond.weatherCode >= 3;
    this.scene.fog.near = foggy ? 60 : overcast ? 300 : 400;
    this.scene.fog.far = foggy ? 500 : overcast ? 1800 : 2600;
    const top = overcast ? 0x8da3b5 : 0x3d8fd6;
    this.sky.material.uniforms.top.value.set(top);
    this.sky.material.uniforms.bottom.value.set(overcast ? 0xc5d0d8 : 0xcfe8f7);
    this.scene.fog.color.set(overcast ? 0xc5d0d8 : 0xb8dcf2);
    this.sun.intensity = overcast ? 1.2 : 2.2;
    this.setRain(rainy);
  }

  setRain(on) {
    if (this.rain) { this.scene.remove(this.rain); this.rain = null; }
    if (!on) return;
    const n = this.lowPower ? 1500 : 4000;
    const pos = new Float32Array(n * 3);
    for (let i = 0; i < n; i++) { pos[i * 3] = (Math.random() - 0.5) * 200; pos[i * 3 + 1] = Math.random() * 80; pos[i * 3 + 2] = (Math.random() - 0.5) * 200; }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    this.rain = new THREE.Points(g, new THREE.PointsMaterial({ color: 0xaabbcc, size: 0.15, transparent: true, opacity: 0.6 }));
    this.scene.add(this.rain);
  }

  // ---------- course ----------
  loadCourse(course) {
    if (this.courseGroup) this.scene.remove(this.courseGroup);
    this.course = course;
    const grp = new THREE.Group();
    this.courseGroup = grp;
    this.scene.add(grp);
    grp.add(this.buildTerrain(course));
    grp.add(this.buildTrees(course));
    this.flag = this.buildFlag();
    grp.add(this.flag);
    this.aimLine = new THREE.Line(new THREE.BufferGeometry(), new THREE.LineDashedMaterial({ color: 0xffffff, dashSize: 2, gapSize: 1.5, transparent: true, opacity: 0.8 }));
    grp.add(this.aimLine);
    this.targetRing = new THREE.Mesh(new THREE.RingGeometry(2.2, 3, 32), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.7, side: THREE.DoubleSide, depthTest: false }));
    this.targetRing.rotation.x = -Math.PI / 2;
    grp.add(this.targetRing);
  }

  buildTerrain(course) {
    const t = course.t;
    const w = (t.cols - 1) * t.cellSize, h = (t.rows - 1) * t.cellSize;
    const geo = new THREE.PlaneGeometry(w, h, t.cols - 1, t.rows - 1);
    geo.rotateX(-Math.PI / 2); // plane now in x/z, +z = south
    const pos = geo.attributes.position;
    // PlaneGeometry vertex order: rows from top (-z in rotated = north) to bottom.
    for (let r = 0; r < t.rows; r++) {
      for (let c = 0; c < t.cols; c++) {
        const i = r * t.cols + c;
        const wx = t.minX + c * t.cellSize;
        const wy = t.minY + (t.rows - 1 - r) * t.cellSize;
        pos.setXYZ(i, wx, course.heights[(t.rows - 1 - r) * t.cols + c], -wy);
      }
    }
    geo.computeVertexNormals();
    // UVs: map world x/y to the surface texture.
    const uv = geo.attributes.uv;
    const b = course.data.bounds;
    for (let i = 0; i < pos.count; i++) {
      const wx = pos.getX(i), wy = -pos.getZ(i);
      uv.setXY(i, (wx - course.sMinX) / (course.sCols * course.res), (wy - course.sMinY) / (course.sRows * course.res));
    }
    const tex = this.buildSurfaceTexture(course);
    const mat = new THREE.MeshLambertMaterial({ map: tex });
    const mesh = new THREE.Mesh(geo, mat);
    // Big flat skirt so the world doesn't end at the edge of the data.
    const skirt = new THREE.Mesh(new THREE.PlaneGeometry(12000, 12000), new THREE.MeshLambertMaterial({ color: 0x557a35 }));
    skirt.rotation.x = -Math.PI / 2;
    skirt.position.set((b.minX + b.maxX) / 2, -0.5, -(b.minY + b.maxY) / 2);
    const g = new THREE.Group();
    g.add(mesh, skirt);
    return g;
  }

  buildSurfaceTexture(course) {
    // Vector-draw the mapped polygons (anti-aliased edges) at up to 4 px per metre.
    const maxTex = Math.min(this.renderer.capabilities.maxTextureSize, this.lowPower ? 4096 : 8192);
    const wM = course.sCols * course.res, hM = course.sRows * course.res;
    const ppm = Math.min(this.lowPower ? 2.5 : 4, maxTex / Math.max(wM, hM));
    const W = Math.round(wM * ppm), H = Math.round(hM * ppm);
    const cv = document.createElement('canvas');
    cv.width = W; cv.height = H;
    const ctx = cv.getContext('2d');
    // World (x east, y north) -> canvas pixels (north at the top).
    const tx = (x) => (x - course.sMinX) * ppm;
    const ty = (y) => H - (y - course.sMinY) * ppm;
    const hex = (code) => '#' + COLORS[code][0].toString(16).padStart(6, '0');
    const tracePath = (rings) => {
      ctx.beginPath();
      for (const r of rings) {
        r.forEach(([x, y], i) => (i ? ctx.lineTo(tx(x), ty(y)) : ctx.moveTo(tx(x), ty(y))));
        ctx.closePath();
      }
    };
    const feats = course.data.features;
    const hasBoundary = feats.some((f) => f.type === 'boundary');
    ctx.fillStyle = hex(hasBoundary ? SURF.out : SURF.rough);
    ctx.fillRect(0, 0, W, H);
    const order = ['boundary', 'rough', 'deep_rough', 'woods', 'fairway', 'path', 'tee', 'green', 'bunker', 'water'];
    const codeOf = { boundary: SURF.rough, rough: SURF.rough, deep_rough: SURF.deep_rough, woods: SURF.woods, fairway: SURF.fairway, path: SURF.path, tee: SURF.tee, green: SURF.green, bunker: SURF.bunker, water: SURF.water };
    for (const type of order) {
      for (const f of feats) {
        if (f.type !== type) continue;
        tracePath(f.rings);
        if (type === 'green') {
          // Fringe collar first, then the putting surface.
          ctx.lineWidth = 3 * ppm; ctx.lineJoin = 'round';
          ctx.strokeStyle = hex(SURF.fringe); ctx.stroke();
        }
        if (type === 'bunker') { ctx.lineWidth = 0.8 * ppm; ctx.strokeStyle = '#4c7a2c'; ctx.stroke(); }
        if (type === 'water') { ctx.lineWidth = 1 * ppm; ctx.strokeStyle = '#3b6a3a'; ctx.stroke(); }
        ctx.fillStyle = hex(codeOf[type]);
        ctx.fill('evenodd');
        // Mowing stripes, clipped to the shape.
        if (type === 'fairway' || type === 'tee' || type === 'green') {
          ctx.save();
          ctx.clip('evenodd');
          ctx.fillStyle = type === 'green' ? 'rgba(255,255,255,0.045)' : 'rgba(255,255,255,0.07)';
          const band = (type === 'green' ? 3 : 9) * ppm;
          ctx.translate(W / 2, H / 2);
          ctx.rotate(type === 'green' ? -0.6 : 0.785);
          const R = Math.hypot(W, H);
          for (let k = -R; k < R; k += band * 2) ctx.fillRect(k, -R, band, 2 * R);
          ctx.restore();
        }
      }
    }
    // Grain: a tiling noise pattern blended over everything.
    const n = document.createElement('canvas');
    n.width = n.height = 128;
    const nctx = n.getContext('2d');
    const img = nctx.createImageData(128, 128);
    const rng = mulberry32(7);
    for (let i = 0; i < 128 * 128; i++) {
      const v = 128 + (rng() - 0.5) * 60;
      img.data[i * 4] = img.data[i * 4 + 1] = img.data[i * 4 + 2] = v;
      img.data[i * 4 + 3] = 40;
    }
    nctx.putImageData(img, 0, 0);
    ctx.globalCompositeOperation = 'overlay';
    ctx.fillStyle = ctx.createPattern(n, 'repeat');
    ctx.fillRect(0, 0, W, H);
    ctx.globalCompositeOperation = 'source-over';
    const tex = new THREE.CanvasTexture(cv);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.anisotropy = this.renderer.capabilities.getMaxAnisotropy();
    tex.generateMipmaps = true;
    tex.minFilter = THREE.LinearMipmapLinearFilter;
    return tex;
  }

  buildTrees(course) {
    const rng = mulberry32(3);
    const spots = course.trees.map((t) => [t.x, t.y, t.h]);
    // Populate woodland polygons.
    const step = 7;
    for (let y = course.sMinY; y < course.sMinY + course.sRows * course.res; y += step) {
      for (let x = course.sMinX; x < course.sMinX + course.sCols * course.res; x += step) {
        const jx = x + (rng() - 0.5) * step, jy = y + (rng() - 0.5) * step;
        if (course.surfaceCodeAt(jx, jy) === SURF.woods && rng() < 0.75) spots.push([jx, jy, 10 + rng() * 9]);
      }
    }
    const max = Math.min(spots.length, this.lowPower ? 4000 : 12000);
    const canopyGeo = new THREE.ConeGeometry(1, 1, 7);
    canopyGeo.translate(0, 0.5, 0);
    const trunkGeo = new THREE.CylinderGeometry(0.12, 0.18, 1, 5);
    trunkGeo.translate(0, 0.5, 0);
    const canopy = new THREE.InstancedMesh(canopyGeo, new THREE.MeshLambertMaterial({ color: 0x2f6b2a }), max);
    const trunk = new THREE.InstancedMesh(trunkGeo, new THREE.MeshLambertMaterial({ color: 0x5a4030 }), max);
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), p = new THREE.Vector3();
    const col = new THREE.Color();
    for (let i = 0; i < max; i++) {
      const [x, y, h] = spots[i];
      const gz = course.heightAt(x, y);
      const r = h * (0.28 + rng() * 0.1);
      p.set(x, gz + h * 0.25, -y); sc.set(r, h * 0.8, r);
      q.setFromAxisAngle(new THREE.Vector3(0, 1, 0), rng() * 6.28);
      canopy.setMatrixAt(i, m.compose(p, q, sc));
      col.setHSL(0.27 + rng() * 0.06, 0.45, 0.22 + rng() * 0.1);
      canopy.setColorAt(i, col);
      p.set(x, gz, -y); sc.set(1, h * 0.3, 1);
      trunk.setMatrixAt(i, m.compose(p, q, sc));
    }
    const g = new THREE.Group();
    g.add(canopy, trunk);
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
      const trail = new THREE.Line(new THREE.BufferGeometry(), new THREE.LineBasicMaterial({ color, transparent: true, opacity: 0.85 }));
      this.scene.add(mesh, marker, shadow, trail);
      this.balls.set(id, { mesh, marker, shadow, trail, pos: [0, 0, 0] });
    }
    return this.balls.get(id);
  }

  removeBalls() {
    for (const b of this.balls.values()) this.scene.remove(b.mesh, b.marker, b.shadow, b.trail);
    this.balls.clear();
  }

  setBall(id, pos, visible = true) {
    const b = this.ball(id);
    b.pos = [...pos];
    b.mesh.position.copy(toThree(pos[0], pos[1], pos[2] + 0.0214));
    b.mesh.visible = b.marker.visible = b.shadow.visible = visible;
  }

  clearTrail(id) {
    const b = this.ball(id);
    b.trail.geometry.dispose();
    b.trail.geometry = new THREE.BufferGeometry();
  }

  /** Animate a simulated path. Resolves when the ball stops. */
  playShot(id, path, { speed = 1, onLand } = {}) {
    return new Promise((resolve) => {
      const b = this.ball(id);
      const pts = [];
      this.anim = { id, path, t0: performance.now(), speed, resolve, pts, b, landed: false, onLand };
    });
  }

  // ---------- aiming ----------
  showAim(from, headingDeg, dist, visible = true) {
    this.aimLine.visible = this.targetRing.visible = visible;
    if (!visible) return;
    const h = (headingDeg * Math.PI) / 180;
    const pts = [];
    const n = 40;
    let end;
    for (let i = 0; i <= n; i++) {
      const d = (dist * i) / n;
      const x = from[0] + Math.sin(h) * d, y = from[1] + Math.cos(h) * d;
      end = [x, y];
      pts.push(toThree(x, y, this.course.heightAt(x, y) + 0.3));
    }
    this.aimLine.geometry.dispose();
    this.aimLine.geometry = new THREE.BufferGeometry().setFromPoints(pts);
    this.aimLine.computeLineDistances();
    this.targetRing.position.copy(toThree(end[0], end[1], this.course.heightAt(end[0], end[1]) + 0.25));
    const s = Math.max(1, dist / 60);
    this.targetRing.scale.setScalar(s);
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
      // Downhill direction in world (x, y) is along (n.x, n.y); in three.js that's (n.x, 0, -n.y).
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
  }

  cameraOverview(a, b) {
    // High view showing from a to b (used for hole intros).
    const mx = (a[0] + b[0]) / 2, my = (a[1] + b[1]) / 2;
    const d = Math.hypot(b[0] - a[0], b[1] - a[1]);
    const h = Math.atan2(b[0] - a[0], b[1] - a[1]);
    const cx = a[0] - Math.sin(h) * d * 0.35, cy = a[1] - Math.cos(h) * d * 0.35;
    this.camTarget.pos.copy(toThree(cx, cy, this.course.heightAt(cx, cy) + d * 0.45 + 30));
    this.camTarget.look.copy(toThree(mx + Math.sin(h) * d * 0.1, my + Math.cos(h) * d * 0.1, this.course.heightAt(mx, my)));
    this.camTarget.lerp = 0.025;
    this.camMode = 'overview';
  }

  snapCamera() {
    this.camera.position.copy(this.camTarget.pos);
    this.lookCur.copy(this.camTarget.look);
  }

  // ---------- frame loop ----------
  frame() {
    const dt = Math.min(0.05, this.clock.getDelta());
    const now = performance.now();
    if (this.anim) this.stepAnim(now);

    // Flag ripples in the wind.
    if (this.cloth) {
      const pos = this.cloth.geometry.attributes.position;
      const tt = now / 1000;
      for (let i = 0; i < pos.count; i++) {
        const x = pos.getX(i);
        pos.setZ(i, Math.sin(x * 6 - tt * (4 + this.windSpeed)) * 0.06 * x * (0.3 + Math.min(1, this.windSpeed / 8)));
      }
      pos.needsUpdate = true;
      // Flag points downwind (three.js yaw; world heading -> rotation about y).
      this.cloth.rotation.y = -(this.windDir - Math.PI / 2);
    }

    // Keep ball markers readable at any distance.
    for (const b of this.balls.values()) {
      const p = b.mesh.position;
      const d = this.camera.position.distanceTo(p);
      const s = Math.max(1, d * 0.006);
      b.mesh.scale.setScalar(s);
      b.marker.position.copy(p).y += 0.0214 * s + d * 0.006;
      b.marker.scale.setScalar(Math.max(0.03, d * 0.0035));
      b.marker.visible = b.mesh.visible && d > 25;
      const gz = this.course ? this.course.heightAt(b.pos[0], b.pos[1]) : 0;
      b.shadow.position.set(p.x, gz + 0.03, p.z);
      b.shadow.scale.setScalar(0.03 * s * 1.3);
    }

    // Camera smoothing.
    const k = 1 - Math.pow(1 - this.camTarget.lerp, dt * 60);
    this.camera.position.lerp(this.camTarget.pos, k);
    this.lookCur.lerp(this.camTarget.look, k * 1.4 > 1 ? 1 : k * 1.4);
    // Never go underground.
    if (this.course) {
      const wp = this.camera.position;
      const gz = this.course.heightAt(wp.x, -wp.z);
      if (wp.y < gz + 1) wp.y = gz + 1;
    }
    this.camera.lookAt(this.lookCur);

    if (this.rain) {
      this.rain.position.set(this.camera.position.x, this.camera.position.y - 20, this.camera.position.z);
      const p = this.rain.geometry.attributes.position;
      for (let i = 0; i < p.count; i++) { let y = p.getY(i) - dt * 25; if (y < 0) y += 80; p.setY(i, y); }
      p.needsUpdate = true;
    }
    this.renderer.render(this.scene, this.camera);
  }

  stepAnim(now) {
    const a = this.anim;
    const t = ((now - a.t0) / 1000) * a.speed;
    const path = a.path;
    let i = a.lastIdx ?? 0;
    while (i < path.length - 1 && path[i + 1][3] <= t) i++;
    a.lastIdx = i;
    const p0 = path[i], p1 = path[Math.min(i + 1, path.length - 1)];
    const f = p1[3] > p0[3] ? Math.min(1, (t - p0[3]) / (p1[3] - p0[3])) : 1;
    const pos = [p0[0] + (p1[0] - p0[0]) * f, p0[1] + (p1[1] - p0[1]) * f, p0[2] + (p1[2] - p0[2]) * f];
    this.setBall(a.id, pos);
    // Trail.
    a.pts.push(toThree(pos[0], pos[1], pos[2] + 0.05));
    if (a.pts.length % 2 === 0) {
      a.b.trail.geometry.dispose();
      a.b.trail.geometry = new THREE.BufferGeometry().setFromPoints(a.pts);
    }
    // Chase cam: behind and above, looking at the ball; widen as it flies.
    const ground = this.course.heightAt(pos[0], pos[1]);
    const height = pos[2] - ground;
    const start = path[0];
    const dx = pos[0] - start[0], dy = pos[1] - start[1];
    const d = Math.hypot(dx, dy);
    const hd = d > 1 ? Math.atan2(dx, dy) : 0;
    if (!a.landed && height < 0.3 && t > 0.5) { a.landed = true; a.onLand?.(pos); }
    if (d > 2 || height > 2) {
      const back = 18 + d * 0.12;
      const cx = pos[0] - Math.sin(hd) * back, cy = pos[1] - Math.cos(hd) * back;
      this.camTarget.pos.copy(toThree(cx, cy, Math.max(pos[2], ground) + 6 + height * 0.25));
      this.camTarget.look.copy(toThree(pos[0], pos[1], pos[2]));
      this.camTarget.lerp = 0.09;
    }
    if (t >= path[path.length - 1][3]) {
      const r = a.resolve;
      this.anim = null;
      r();
    }
  }
}

export { toThree };
