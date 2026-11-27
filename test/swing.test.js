import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { SwingDetector, clubSpeedFor, qmul, qaxis, qnorm } from '../shared/swing.js';
import { CLUB_BY_ID } from '../shared/clubs.js';
import { mulberry32 } from '../shared/physics.js';

const DEG = Math.PI / 180;

/**
 * Synthetic swing as a real 3D rotation, sampled like the phone's gyro (body-frame rad/s).
 * The shaft (phone y) swings through a plane by angle φ(t) while the phone rolls about the shaft
 * by ρ(t): open on the way back, back to `faceDeg` at impact, rolled over in the follow-through —
 * which is what moves real data from rz in the backswing to rx through impact.
 */
export function synth3D({
  impact = 23.6, backAngle = 2.6, backMs = 900, rollBack = 1.4, faceDeg = 0, rollFollow = -1.5,
  pathDeg = 0, followMs = 350, dip = 0, hz = 200, noise = 0.03, bias = [0.012, -0.006, 0.009],
  preWaggle = false, seed = 1, gripDeg = 0,
} = {}) {
  const rng = mulberry32(seed);
  const dt = 1 / hz;
  // Backswing moves the head away from the target (-z), so the plane normal is -x. A path other than
  // square means the downswing comes down a plane turned from the backswing's (e.g. over the top).
  const planeN = (yawDeg) => [-Math.cos(yawDeg * DEG), 0, Math.sin(yawDeg * DEG)];
  const rollImpact = faceDeg * DEG;
  const frames = []; // [phi, rho, planeYawDeg]
  const hold = (ms, phi = 0, rho = 0, yw = 0) => { for (let i = 0; i < ms / 1000 / dt; i++) frames.push([phi, rho, yw]); };
  hold(700);
  if (preWaggle) {
    // A fidget in the opposite direction to the takeaway (the "wrong sign" lock in build 4).
    for (let t = 0; t < 1.0; t += dt) frames.push([-0.13 * Math.sin((2 * Math.PI * t) / 0.5), 0, 0]);
    hold(250);
  }
  // Backswing: half-sine speed profile.
  const Tb = backMs / 1000;
  for (let t = 0; t < Tb; t += dt) {
    const phi = (backAngle / 2) * (1 - Math.cos((Math.PI * t) / Tb));
    frames.push([phi, rollBack * (phi / backAngle), 0]);
  }
  // Downswing: speed ∝ τ² so the club comes back through the ball at `impact` rad/s.
  const T = (3 * backAngle) / impact;
  let phi = backAngle;
  for (let t = dt; t <= T + 1e-9; t += dt) {
    let w = impact * (t / T) ** 2;
    if (dip && t > T * 0.45 && t < T * 0.6) w *= 1 - dip;
    phi -= w * dt;
    // The plane turns to the downswing plane early in the downswing (slowly, where the club is high).
    const yw = pathDeg * Math.min(1, t / (T * 0.4));
    // Roll flows smoothly through impact (square at the ball, still rolling over after it).
    frames.push([phi, rollImpact + ((rollBack - rollImpact) * phi) / backAngle, yw]);
  }
  // Follow-through: decelerate; the phone rolls over.
  const Tf = followMs / 1000;
  let followAngle = 0;
  for (let t = dt; t <= Tf; t += dt) {
    const w = impact * (1 - t / Tf);
    phi -= w * dt;
    followAngle += w * dt;
    // Keep rolling at the same rate per radian of swing, easing out by `rollFollow`.
    const rho = rollImpact + ((rollBack - rollImpact) * phi) / backAngle;
    frames.push([phi, Math.max(rollImpact + rollFollow, rho), pathDeg]);
  }
  hold(150, phi, frames.at(-1)[1], pathDeg);
  // Orientation -> body-frame angular velocity.
  // gripDeg: how the phone is turned about the shaft in the hands (0 = screen to target).
  const qGrip = qaxis([0, 1, 0], gripDeg * DEG);
  const qOf = ([p, r, yw]) => qnorm(qmul(qmul(qaxis(planeN(yw), p), qaxis([0, 1, 0], r)), qGrip));
  const out = [];
  for (let i = 0; i < frames.length - 1; i++) {
    const a = qOf(frames[i]), b = qOf(frames[i + 1]);
    const d = qmul([a[0], -a[1], -a[2], -a[3]], b);
    const sgn = d[0] < 0 ? -1 : 1;
    const k = (2 * sgn) / dt;
    out.push({ t: i * dt * 1000, rx: d[1] * k + bias[0] + (rng() - 0.5) * noise, ry: d[2] * k + bias[1] + (rng() - 0.5) * noise, rz: d[3] * k + bias[2] + (rng() - 0.5) * noise });
  }
  return out;
}

/** Feed samples, re-arming after every swing/whiff/timeout like calibration does. */
function replay(det, samples) {
  det.arm();
  const events = [];
  for (const s of samples) {
    const e = det.feed(s);
    if (!e) continue;
    events.push({ ...e, t: s.t });
    if (e.type === 'swing' || e.type === 'whiff' || e.type === 'timeout') det.arm();
  }
  return events;
}
const swings = (ev) => ev.filter((e) => e.type === 'swing').map((e) => e.swing);

test('full swing with the forearm rolling the phone over registers (build 4 blocker)', () => {
  const det = new SwingDetector({ refOmega: 18.9 });
  const ev = replay(det, synth3D({ impact: 23.6 }));
  const sw = swings(ev);
  assert.equal(sw.length, 1, ev.map((e) => e.type).join(','));
  assert.ok(Math.abs(sw[0].peakOmega - 23.6) < 1.5, `impact speed ${sw[0].peakOmega}`);
  assert.ok(Math.abs(sw[0].faceAngle) < 2, `face ${sw[0].faceAngle}`);
  assert.ok(Math.abs(sw[0].path) < 2, `path ${sw[0].path}`);
  assert.ok(Math.abs(sw[0].backAngle - 2.6) < 0.15, `backswing ${sw[0].backAngle}`);
});

test('fires at impact time, in the follow-through, never mid-swing', () => {
  const det = new SwingDetector({ refOmega: 18.9 });
  const samples = synth3D({ impact: 20, dip: 0.5 });
  const ev = replay(det, samples);
  const shot = ev.find((e) => e.type === 'swing');
  assert.ok(shot, ev.map((e) => e.type).join(','));
  // Impact in the synthetic data is the end of the downswing ramp.
  const impactT = (0.7 + 0.9 + (3 * 2.6) / 20) * 1000;
  assert.ok(shot.t >= impactT - 10 && shot.t <= impactT + 450, `fired at ${shot.t.toFixed(0)} ms, impact ${impactT.toFixed(0)} ms`);
});

test('face and path come from the 3D pose, not clamped garbage', () => {
  const det = new SwingDetector({ refOmega: 18.9 });
  const open = swings(replay(det, synth3D({ faceDeg: 6 })))[0];
  assert.ok(open.faceAngle > 4.5 && open.faceAngle < 7.5, `face ${open.faceAngle}`);
  const closed = swings(replay(det, synth3D({ faceDeg: -5 })))[0];
  assert.ok(closed.faceAngle < -3.5 && closed.faceAngle > -6.5, `face ${closed.faceAngle}`);
  const inOut = swings(replay(det, synth3D({ pathDeg: 5 })))[0];
  assert.ok(inOut.path > 3 && inOut.path < 7, `path ${inOut.path}`);
  const outIn = swings(replay(det, synth3D({ pathDeg: -4 })))[0];
  assert.ok(outIn.path < -2 && outIn.path > -6, `path ${outIn.path}`);
  const lefty = new SwingDetector({ refOmega: 18.9, leftHanded: true });
  assert.ok(swings(replay(lefty, synth3D({ faceDeg: 6 })))[0].faceAngle < -4.5);
});

test('works however the phone is turned in the hands (screen to target, to the body, anything)', () => {
  for (const gripDeg of [0, 90, -90, 180, 37]) {
    const sw = swings(replay(new SwingDetector({ refOmega: 18.9 }), synth3D({ gripDeg, impact: 22, faceDeg: 4, pathDeg: -3 })));
    assert.equal(sw.length, 1, `grip ${gripDeg}`);
    assert.ok(Math.abs(sw[0].peakOmega - 22) < 1.5, `grip ${gripDeg}: speed ${sw[0].peakOmega}`);
    assert.ok(Math.abs(sw[0].faceAngle - 4) < 1.5, `grip ${gripDeg}: face ${sw[0].faceAngle}`);
    assert.ok(Math.abs(sw[0].path + 3) < 2.5, `grip ${gripDeg}: path ${sw[0].path}`);
  }
});

test('a fidget the other way before the takeaway does not lock the wrong direction', () => {
  const det = new SwingDetector({ refOmega: 18.9 });
  const sw = swings(replay(det, synth3D({ preWaggle: true, impact: 21 })));
  assert.equal(sw.length, 1);
  assert.ok(Math.abs(sw[0].peakOmega - 21) < 1.5, `impact ${sw[0].peakOmega}`);
});

test('half swings, chips and putts all register with sensible power', () => {
  const cal = 18.9;
  const half = swings(replay(new SwingDetector({ refOmega: cal }), synth3D({ impact: 11, backAngle: 1.5, backMs: 750, rollBack: 0.9 })));
  assert.equal(half.length, 1);
  assert.ok(Math.abs(half[0].power - 11 / cal) < 0.06, `half ${half[0].power}`);
  const chip = swings(replay(new SwingDetector({ refOmega: cal }), synth3D({ impact: 3.6, backAngle: 0.6, backMs: 650, rollBack: 0.3, rollFollow: -0.3, followMs: 300 })));
  assert.equal(chip.length, 1, 'chip registers');
  assert.ok(Math.abs(chip[0].power - 0.19) < 0.04, `chip ${chip[0].power}`);
  assert.ok(clubSpeedFor(CLUB_BY_ID.SW, chip[0]) < CLUB_BY_ID.SW.clubSpeed * 0.25);
  // Real putting strokes (recorded) go back at ~1–1.7 rad/s and come through at 2.5–5 rad/s.
  const putt = swings(replay(new SwingDetector({ putter: true }), synth3D({ impact: 2.6, backAngle: 0.25, backMs: 400, rollBack: 0, rollFollow: 0, followMs: 250, noise: 0.01, bias: [0.004, 0, 0.003] })));
  assert.equal(putt.length, 1, 'putt registers');
  const v = clubSpeedFor(CLUB_BY_ID.PT, putt[0]);
  assert.ok(v > 2.0 && v < 2.6, `putter head ${v}`);
});

test('three swings in a row (calibration flow) all register', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const s = [];
  for (const [i, imp] of [22, 23.6, 21].entries()) {
    const off = s.length ? s.at(-1).t + 5 : 0;
    for (const x of synth3D({ impact: imp, seed: i + 3 })) s.push({ ...x, t: x.t + off });
  }
  assert.equal(swings(replay(det, s)).length, 3);
});

test('waggles and fidgets at address never fire a swing', () => {
  const det = new SwingDetector({ refOmega: 18.9 });
  const rng = mulberry32(9);
  const s = [];
  let t = 0;
  for (let i = 0; i < 200; i++) s.push({ t: (t += 5), rx: 0.01, ry: 0, rz: 0.01 });
  // 6 s of club waggles, re-grips and small shuffles.
  for (let i = 0; i < 1200; i++) {
    const k = i * 0.005;
    s.push({ t: (t += 5), rx: 1.6 * Math.sin(k * 9) + (rng() - 0.5) * 0.3, ry: 0.8 * Math.sin(k * 3), rz: 1.1 * Math.cos(k * 7) + (rng() - 0.5) * 0.3 });
  }
  const ev = replay(det, s);
  assert.equal(swings(ev).length, 0, ev.map((e) => e.type).join(','));
});

test('stopping short of the ball is a whiff, not a shot', () => {
  const det = new SwingDetector({ refOmega: 18.9 });
  const s = synth3D({ impact: 20 });
  // Cut it off half-way down and hold still.
  const cut = s.slice(0, Math.round((0.7 + 0.9 + 0.32) * 200));
  let t = cut.at(-1).t;
  for (let i = 0; i < 600; i++) cut.push({ t: (t += 5), rx: 0.01, ry: 0, rz: 0.01 });
  const ev = replay(det, cut);
  assert.equal(swings(ev).length, 0);
});

// Real recordings: test/fixtures/swings/<kind>-<count>-<device>.json, rows [t_ms, rx, ry, rz].
// kind = full | half | chip | putt | waggle; count = swings expected (0 for waggle).
// fileURLToPath, not URL.pathname: on Windows .pathname is "/C:/…" and the fixtures would be skipped.
const FIXTURES = path.join(path.dirname(fileURLToPath(import.meta.url)), 'fixtures', 'swings');
for (const file of fs.existsSync(FIXTURES) ? fs.readdirSync(FIXTURES).filter((f) => f.endsWith('.json')) : []) {
  test(`real recording ${file}`, () => {
    const [kind, count] = file.split('-');
    const rows = JSON.parse(fs.readFileSync(path.join(FIXTURES, file), 'utf8'));
    const raw = (Array.isArray(rows[0]) ? rows : rows.samples).map(([t, rx, ry, rz]) => ({ t, rx, ry, rz }));
    // In the app you tap Ready and hold address before swinging; some split recordings start only
    // ~0.35 s before the first swing, so lead in with 0.6 s of stillness like the app flow.
    const lead = [];
    for (let k = 120; k >= 1; k--) lead.push({ t: raw[0].t - k * 5, rx: 0, ry: 0, rz: 0 });
    const samples = [...lead, ...raw];
    const det = new SwingDetector({ putter: kind === 'putt', refOmega: 18.9 });
    const got = swings(replay(det, samples));
    assert.equal(got.length, Number(count), `${got.length} swings: ${got.map((g) => g.peakOmega.toFixed(1)).join(', ')}`);
    // Swing speed (peak rotation through impact) in the range each kind of swing really has.
    const range = { full: [15, 30], half: [10, 22], chip: [5, 13], putt: [1.5, 6.5] }[kind];
    for (const g of got) {
      assert.ok(g.peakOmega >= range[0] && g.peakOmega <= range[1], `${kind} speed ${g.peakOmega.toFixed(1)} rad/s outside ${range}`);
      assert.ok(g.tempo > 1 && g.tempo < 6, `tempo ${g.tempo.toFixed(1)}`);
    }
  });
}
