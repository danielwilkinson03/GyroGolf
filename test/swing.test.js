import { test } from 'node:test';
import assert from 'node:assert/strict';
import { SwingDetector, clubSpeedFor } from '../shared/swing.js';
import { CLUB_BY_ID } from '../shared/clubs.js';

/**
 * Synthetic swing with consistent geometry: a backswing of `backAngle` rad, then a downswing that
 * accelerates (speed ∝ t²) so the club returns to the address angle exactly at `impact` rad/s, then a
 * follow-through. Rotation is about device x (+ = backswing). Options add real-world mess.
 */
export function synthSwing({ impact = 26, backAngle = 2.3, backMs = 900, roll = 0, sideways = 0, hz = 200, dip = 0, wobble = 0, followMs = 350 } = {}) {
  const out = [];
  let t = 0;
  const dt = 1000 / hz;
  const push = (rx, ry, rz) => { out.push({ t, rx, ry, rz }); t += dt; };
  for (let i = 0; i < Math.round(600 / dt); i++) push(0, 0, 0); // still at address
  // Backswing: half-sine speed profile with the requested total angle.
  const A = (backAngle * Math.PI) / (2 * backMs / 1000);
  for (let k = 0; k < backMs / dt; k++) {
    let w = A * Math.sin((Math.PI * k * dt) / backMs);
    if (wobble && k > (backMs / dt) * 0.5 && k < (backMs / dt) * 0.55) w = -wobble; // brief reversal (wrist hinge)
    push(w, 0, 0);
  }
  // Downswing: w = impact·(τ/T)², angle = impact·T/3 = backAngle.
  const T = (3 * backAngle) / impact;
  const n = Math.round((T * 1000) / dt);
  for (let k = 1; k <= n; k++) {
    let w = impact * (k / n) ** 2;
    if (dip && k > n * 0.45 && k < n * 0.6) w *= 1 - dip; // speed dip mid-downswing
    push(-w * Math.cos(sideways), ((roll * Math.PI) / 180) / T, -w * Math.sin(sideways));
  }
  // Follow-through: decelerate to a stop.
  const m = Math.round(followMs / dt);
  for (let k = 1; k <= m; k++) { const w = impact * (1 - k / m); push(-w * Math.cos(sideways), 0, -w * Math.sin(sideways)); }
  for (let i = 0; i < 20; i++) push(0, 0, 0);
  return out;
}

function run(det, samples) {
  det.arm();
  const events = [];
  for (const s of samples) { const e = det.feed(s); if (e) events.push({ ...e, t: s.t }); }
  return events;
}

test('detects a full swing; impact speed vs calibration gives power', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const ev = run(det, synthSwing({ impact: 26 }));
  assert.deepEqual(ev.map((e) => e.type), ['address', 'backswing', 'top', 'swing']);
  const sw = ev.at(-1).swing;
  assert.ok(Math.abs(sw.power - 1) < 0.05, `power ${sw.power}`);
  assert.ok(Math.abs(sw.faceAngle) < 1, `face ${sw.faceAngle}`);
  assert.ok(sw.tempo > 2.5 && sw.tempo < 4, `tempo ${sw.tempo}`);
  assert.ok(Math.abs(sw.backAngle - 2.3) < 0.1, `backswing ${sw.backAngle}`);
});

test('the swing is not finished until the follow-through (not at a speed dip)', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const samples = synthSwing({ impact: 22, dip: 0.6 });
  const ev = run(det, samples);
  assert.equal(ev.at(-1).type, 'swing');
  // Impact is when the club passes the address angle — near the end of the downswing ramp.
  const sw = ev.at(-1).swing;
  assert.ok(Math.abs(sw.power * 26 - 22) < 2, `impact speed ${sw.power * 26}`);
  // And the event fires once the downswing is over (in the follow-through), not mid-downswing.
  const rampEnd = 600 + 900 + ((3 * 2.3) / 22) * 1000;
  assert.ok(ev.at(-1).t >= rampEnd, `reported at ${ev.at(-1).t} ms, downswing ends ${rampEnd.toFixed(0)} ms`);
});

test('a brief reversal during the backswing does not start the downswing', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const ev = run(det, synthSwing({ impact: 24, wobble: 1.5 }));
  assert.deepEqual(ev.map((e) => e.type), ['address', 'backswing', 'top', 'swing']);
  assert.ok(Math.abs(ev.at(-1).swing.power * 26 - 24) < 2);
});

test('a slow 20% chip registers as a chip (not as a backswing or a whiff)', () => {
  const det = new SwingDetector({ refOmega: 19 });
  const ev = run(det, synthSwing({ impact: 3.8, backAngle: 0.7, backMs: 700 }));
  assert.equal(ev.at(-1).type, 'swing', ev.map((e) => e.type).join(','));
  const sw = ev.at(-1).swing;
  assert.ok(Math.abs(sw.power - 0.2) < 0.03, `power ${sw.power}`);
  const full = clubSpeedFor(CLUB_BY_ID.SW, { power: 1 });
  assert.ok(clubSpeedFor(CLUB_BY_ID.SW, sw) < full * 0.25);
});

test('a softer swing gives proportionally less club speed', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const sw = run(det, synthSwing({ impact: 13, backAngle: 1.6 })).at(-1).swing;
  const full = clubSpeedFor(CLUB_BY_ID['7I'], { power: 1 });
  const half = clubSpeedFor(CLUB_BY_ID['7I'], sw);
  assert.ok(Math.abs(half / full - 0.5) < 0.06, `${half} / ${full}`);
});

test('rolling the phone during the downswing opens the face', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const open = run(det, synthSwing({ roll: 6 })).at(-1).swing;
  assert.ok(open.faceAngle > 4 && open.faceAngle < 8, `face ${open.faceAngle}`);
  const lefty = new SwingDetector({ refOmega: 26, leftHanded: true });
  assert.ok(run(lefty, synthSwing({ roll: 6 })).at(-1).swing.faceAngle < -4);
});

test('swinging off-plane registers a path', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const sw = run(det, synthSwing({ sideways: 0.12 })).at(-1).swing;
  assert.ok(Math.abs(sw.path) > 4, `path ${sw.path}`);
});

test('putter mode detects a short pendulum stroke', () => {
  const det = new SwingDetector({ putter: true });
  const ev = run(det, synthSwing({ impact: 1.8, backAngle: 0.15, backMs: 500, followMs: 250 }));
  assert.equal(ev.at(-1).type, 'swing', ev.map((e) => e.type).join(','));
  const v = clubSpeedFor(CLUB_BY_ID.PT, ev.at(-1).swing);
  assert.ok(v > 1.4 && v < 1.9, `putter head speed ${v}`);
});

test('waggles at address do not trigger a swing', () => {
  const det = new SwingDetector();
  det.arm();
  let t = 0;
  const events = [];
  for (let i = 0; i < 100; i++) { const e = det.feed({ t: (t += 10), rx: 0, ry: 0, rz: 0 }); if (e) events.push(e.type); }
  // Small back-and-forth waggles (±0.1 rad).
  for (let i = 0; i < 200; i++) { const e = det.feed({ t: (t += 10), rx: 1.2 * Math.sin(i / 8), ry: 0, rz: 0 }); if (e) events.push(e.type); }
  assert.ok(!events.includes('swing') && !events.includes('top'), events.join(','));
});

test('stopping short of the ball is a whiff, not a shot', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const s = synthSwing({ impact: 20 });
  // Cut the swing off well into the downswing (club half-way back down) and hold still.
  const downStart = s.findIndex((x, i) => i > 150 && x.rx < 0);
  const n = Math.round(((3 * 2.3) / 20) * 1000 / 5);
  const cut = s.slice(0, downStart + Math.round(n * 0.8));
  let t = cut.at(-1).t;
  for (let i = 0; i < 600; i++) cut.push({ t: (t += 5), rx: 0, ry: 0, rz: 0 });
  const ev = run(det, cut);
  assert.equal(ev.at(-1).type, 'whiff');
});
