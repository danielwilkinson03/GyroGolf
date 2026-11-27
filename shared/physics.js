// Golf ball flight + ground physics.
// World frame: x = east, y = north, z = up (metres). Time in seconds.

const BALL_MASS = 0.04593; // kg
const BALL_RADIUS = 0.021335; // m
const BALL_AREA = Math.PI * BALL_RADIUS ** 2;
const G = 9.80665;
const RPM_TO_RADS = (2 * Math.PI) / 60;
const DEG = Math.PI / 180;

/** Air density (kg/m^3) from temperature (C), altitude (m), relative humidity (0..100). */
export function airDensity(tempC = 15, altitudeM = 0, humidity = 50, pressureHpa = null) {
  const T = tempC + 273.15;
  // Station pressure: use measured if given, otherwise the standard atmosphere at altitude.
  const p = (pressureHpa ?? 1013.25 * (1 - 2.25577e-5 * altitudeM) ** 5.25588) * 100;
  // Water vapour partial pressure (Tetens).
  const es = 610.78 * Math.exp((17.27 * tempC) / (tempC + 237.3));
  const pv = (humidity / 100) * es;
  const pd = p - pv;
  return pd / (287.058 * T) + pv / (461.495 * T);
}

/** Aerodynamic coefficients as a function of spin ratio S = r*omega/v. */
export function aeroCoefficients(v, omega) {
  const S = v > 0.1 ? (BALL_RADIUS * omega) / v : 0;
  const cd = 0.22 + 0.3 * Math.min(S, 0.5);
  const cl = S > 0 ? 0.32 * (1 - Math.exp(-S / 0.12)) : 0;
  return { cd, cl, S };
}

/** Wind at height h above ground, scaled from the 10 m reference with a log profile. */
export function windAtHeight(wind, h) {
  if (!wind) return [0, 0];
  const z0 = 0.03; // roughness length for short grass
  const hh = Math.max(0.5, h);
  const k = Math.log(hh / z0) / Math.log(10 / z0);
  return [wind.x * k, wind.y * k];
}

/**
 * Convert launch conditions into initial state.
 * aimDeg: compass-ish heading in the local frame, 0 = +y (north), 90 = +x (east).
 */
export function initialState(pos, launch, aimDeg) {
  const heading = (aimDeg + launch.azimuthDeg) * DEG;
  const el = launch.launchDeg * DEG;
  const fwd = [Math.sin(heading), Math.cos(heading), 0];
  const right = [Math.cos(heading), -Math.sin(heading), 0];
  const v = [
    launch.speed * Math.cos(el) * fwd[0],
    launch.speed * Math.cos(el) * fwd[1],
    launch.speed * Math.sin(el),
  ];
  const tilt = launch.spinAxisDeg * DEG;
  const omega = launch.spinRpm * RPM_TO_RADS;
  // Backspin axis points to the right of travel; tilting it makes the ball curve.
  const spinAxis = [
    Math.cos(tilt) * right[0],
    Math.cos(tilt) * right[1],
    -Math.sin(tilt),
  ];
  return { p: [...pos], v, omega, spinAxis, rolling: false };
}

const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const len = (a) => Math.hypot(a[0], a[1], a[2]);

/**
 * Surface properties.
 * restitution: normal bounce coefficient, friction: tangential loss on impact,
 * roll: rolling resistance deceleration (m/s^2) on flat ground.
 */
export const SURFACES = {
  tee: { restitution: 0.35, friction: 0.35, roll: 1.3, spinBite: 0.5 },
  fairway: { restitution: 0.33, friction: 0.35, roll: 1.4, spinBite: 0.55 },
  fringe: { restitution: 0.3, friction: 0.4, roll: 1.1, spinBite: 0.6 },
  green: { restitution: 0.28, friction: 0.35, roll: 0.55, spinBite: 0.75 },
  rough: { restitution: 0.22, friction: 0.6, roll: 4.0, spinBite: 0.25 },
  deep_rough: { restitution: 0.12, friction: 0.8, roll: 8.0, spinBite: 0.1 },
  bunker: { restitution: 0.05, friction: 0.9, roll: 14.0, spinBite: 0.05 },
  woods: { restitution: 0.2, friction: 0.7, roll: 6.0, spinBite: 0.2 },
  path: { restitution: 0.55, friction: 0.15, roll: 0.9, spinBite: 0.2 },
  water: { restitution: 0, friction: 1, roll: 100, spinBite: 0 },
  out: { restitution: 0.25, friction: 0.5, roll: 4.0, spinBite: 0.2 },
};

/**
 * Simulate a full shot until the ball stops.
 * terrain: { heightAt(x,y), normalAt(x,y), surfaceAt(x,y), treeHeightAt?(x,y), greenSpeed? }
 * env: { wind: {x,y} m/s at 10 m, tempC, altitudeM, humidity, pressureHpa, firmness 0..1 }
 * Returns { path: [[x,y,z,t]...], end: [x,y,z], carry, total, result: 'ok'|'water'|'out'|'holed', apex, flightTime }
 */
export function simulateShot(start, launch, aimDeg, terrain, env = {}, opts = {}) {
  const rho = airDensity(env.tempC, env.altitudeM ?? terrain.baseAltitude ?? 0, env.humidity, env.pressureHpa);
  const firm = env.firmness ?? 0.5; // dry/firm ground releases more; wet ground checks up
  const dt = opts.dt ?? 0.005;
  const maxT = opts.maxTime ?? 60;
  const hole = opts.hole; // { x, y } cup position
  const rng = mulberry32(opts.seed ?? 1);

  const s = initialState(start, launch, aimDeg);
  const path = [[...s.p, 0]];
  let t = 0;
  let inAir = launch.launchDeg > 3 && launch.speed > 0.5;
  let carryPoint = null;
  let carryT = null;
  let apex = start[2];
  let bounces = 0;
  let treeHits = 0;
  const hitTrees = new Set();
  let result = 'ok';
  let sampleClock = 0;
  const groundAt = (x, y) => terrain.heightAt(x, y);

  while (t < maxT) {
    t += dt;
    if (inAir) {
      const ground = groundAt(s.p[0], s.p[1]);
      const w = windAtHeight(env.wind, s.p[2] - ground);
      const vr = [s.v[0] - w[0], s.v[1] - w[1], s.v[2]];
      const sp = len(vr);
      const { cd, cl } = aeroCoefficients(sp, s.omega);
      const q = 0.5 * rho * BALL_AREA * sp; // times v-vector gives force
      const drag = [-q * cd * vr[0], -q * cd * vr[1], -q * cd * vr[2]];
      let lift = [0, 0, 0];
      if (s.omega > 0 && sp > 0.1) {
        const ld = cross(s.spinAxis, vr);
        const ll = len(ld);
        if (ll > 1e-9) lift = ld.map((c) => (c / ll) * q * cl * sp);
      }
      const a = [
        (drag[0] + lift[0]) / BALL_MASS,
        (drag[1] + lift[1]) / BALL_MASS,
        (drag[2] + lift[2]) / BALL_MASS - G,
      ];
      s.v[0] += a[0] * dt; s.v[1] += a[1] * dt; s.v[2] += a[2] * dt;
      s.p[0] += s.v[0] * dt; s.p[1] += s.v[1] * dt; s.p[2] += s.v[2] * dt;
      s.omega *= Math.exp(-dt / 24); // spin decay
      apex = Math.max(apex, s.p[2]);

      // Trees: only where a tree is actually drawn. Inside a crown there's a chance per metre of
      // clipping a branch; a trunk is always hit. A hit deflects the ball and costs speed but never
      // stops it dead in the air. (Predictions pass noTrees: they show the shot, not random hits.)
      if (!opts.noTrees && treeHits < 2) {
        const hz = s.p[2] - groundAt(s.p[0], s.p[1]);
        const hit = terrain.treeAt ? terrain.treeAt(s.p[0], s.p[1], hz) : legacyTree(terrain, s.p, hz);
        if (hit && !hitTrees.has(hit.tree)) {
          const metres = Math.hypot(s.v[0], s.v[1]) * dt;
          if (hit.part === 'trunk' || rng() < metres / 8) {
            hitTrees.add(hit.tree);
            treeHits++;
            const k = hit.part === 'trunk' ? 0.25 + 0.2 * rng() : 0.4 + 0.35 * rng();
            const hs = Math.hypot(s.v[0], s.v[1]) * k;
            const spread = hit.part === 'trunk' ? 3.6 : 1.4;
            const ang = Math.atan2(s.v[0], s.v[1]) + (rng() - 0.5) * spread;
            s.v = [Math.sin(ang) * hs, Math.cos(ang) * hs, Math.min(s.v[2] * k, 2) - 0.5];
            s.omega *= 0.4;
          }
        }
      }

      const g2 = groundAt(s.p[0], s.p[1]);
      if (s.p[2] <= g2) {
        s.p[2] = g2;
        const surf = terrain.surfaceAt(s.p[0], s.p[1]);
        if (!carryPoint) { carryPoint = [...s.p]; carryT = t; }
        if (surf === 'water') { result = 'water'; break; }
        const props = SURFACES[surf] ?? SURFACES.fairway;
        const n = terrain.normalAt(s.p[0], s.p[1]);
        const vn = s.v[0] * n[0] + s.v[1] * n[1] + s.v[2] * n[2];
        const vt = [s.v[0] - vn * n[0], s.v[1] - vn * n[1], s.v[2] - vn * n[2]];
        const e = props.restitution * (0.8 + 0.4 * firm);
        // Backspin bites on landing: more spin, softer ground and steeper descent = more check.
        const spinFactor = Math.min(1, s.omega / 900) * props.spinBite * (1.2 - 0.6 * firm);
        const steep = Math.min(1, Math.abs(vn) / (len(s.v) + 1e-6));
        let keep = (1 - props.friction * (0.6 + 0.4 * steep)) - spinFactor * steep * 0.9;
        keep = Math.max(-0.25, Math.min(1, keep));
        const newVn = -vn * e;
        s.v = [vt[0] * keep + newVn * n[0], vt[1] * keep + newVn * n[1], vt[2] * keep + newVn * n[2]];
        s.omega *= 0.5;
        bounces++;
        if (newVn < 0.6 || bounces > 12) {
          inAir = false;
          s.v[2] = 0;
        }
        // Holed on the fly / on the bounce (rare, but it happens).
        if (hole && Math.hypot(s.p[0] - hole.x, s.p[1] - hole.y) < 0.054 && len(s.v) < 6) { result = 'holed'; break; }
      }
    } else {
      // Rolling on the ground, following the slope.
      const surf = terrain.surfaceAt(s.p[0], s.p[1]);
      if (surf === 'water') { result = 'water'; break; }
      const props = SURFACES[surf] ?? SURFACES.fairway;
      let roll = props.roll * (1.25 - 0.5 * firm);
      if (surf === 'green' && terrain.greenSpeed) roll = greenDecel(terrain.greenSpeed) * (1.15 - 0.3 * firm);
      const n = terrain.normalAt(s.p[0], s.p[1]);
      // Gravity component along the slope. A ball rolling without slipping only feels 5/7 of it
      // (the rest goes into spinning the ball up): a = (5/7)·g·sin(slope).
      const gx = (5 / 7) * G * n[0] * n[2];
      const gy = (5 / 7) * G * n[1] * n[2];
      const speed = Math.hypot(s.v[0], s.v[1]);
      let ax = gx, ay = gy;
      if (speed > 1e-4) {
        ax -= (roll * s.v[0]) / speed;
        ay -= (roll * s.v[1]) / speed;
      }
      const slopeAcc = Math.hypot(gx, gy);
      if (speed < 0.03 && slopeAcc < roll * 1.05) { s.v = [0, 0, 0]; break; }
      s.v[0] += ax * dt; s.v[1] += ay * dt;
      // Rolling resistance can't reverse the ball on its own.
      if (speed > 1e-4 && s.v[0] * (s.v[0] - ax * dt) + s.v[1] * (s.v[1] - ay * dt) < 0 && slopeAcc < roll) { s.v = [0, 0, 0]; break; }
      s.p[0] += s.v[0] * dt; s.p[1] += s.v[1] * dt;
      s.p[2] = groundAt(s.p[0], s.p[1]);

      if (hole) {
        const d = Math.hypot(s.p[0] - hole.x, s.p[1] - hole.y);
        // Cup is 108 mm across. Ball drops if centre passes within the cup and isn't going too fast.
        const sp = Math.hypot(s.v[0], s.v[1]);
        if (d < 0.054 && sp < 1.63) { result = 'holed'; s.p = [hole.x, hole.y, groundAt(hole.x, hole.y) - 0.05]; break; }
        if (d < 0.054 + BALL_RADIUS * 0.5 && sp < 0.9) { result = 'holed'; s.p = [hole.x, hole.y, groundAt(hole.x, hole.y) - 0.05]; break; }
      }
    }

    sampleClock += dt;
    if (sampleClock >= 0.033) {
      sampleClock = 0;
      path.push([s.p[0], s.p[1], s.p[2], t]);
    }
  }

  if (result === 'ok' && terrain.surfaceAt(s.p[0], s.p[1]) === 'out') result = 'out';
  path.push([s.p[0], s.p[1], s.p[2], t]);
  const carry = carryPoint ? Math.hypot(carryPoint[0] - start[0], carryPoint[1] - start[1]) : 0;
  const total = Math.hypot(s.p[0] - start[0], s.p[1] - start[1]);
  return {
    path,
    end: [...s.p],
    carry,
    total,
    result,
    apex: apex - start[2],
    flightTime: path.length ? t : 0,
    landing: carryPoint,
    landingT: carryT, // seconds: when the ball first touched down (end of the flight)
  };
}

/** Stimpmeter reading (feet) -> deceleration (m/s^2). Stimp ball leaves ramp at 1.83 m/s. */
/** Older terrain objects that only report a canopy height. */
function legacyTree(terrain, p, hz) {
  const h = terrain.treeHeightAt ? terrain.treeHeightAt(p[0], p[1]) : 0;
  return h > 0 && hz < h ? { tree: 'legacy', part: 'canopy' } : null;
}

export function greenDecel(stimpFt) {
  const d = stimpFt * 0.3048;
  return (1.83 ** 2) / (2 * d);
}

export function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export const CONSTANTS = { BALL_MASS, BALL_RADIUS, G };
