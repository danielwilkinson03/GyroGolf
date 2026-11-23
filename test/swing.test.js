import { test } from 'node:test';
import assert from 'node:assert/strict';
import { SwingDetector, clubSpeedFor } from '../shared/swing.js';
import { CLUB_BY_ID } from '../shared/clubs.js';

/** Build a synthetic swing: still → backswing (+x rotation) → downswing (−x) → follow-through. */
function synthSwing({ peak = 26, backMs = 900, downMs = 300, roll = 0, sideways = 0, hz = 100 } = {}) {
  const out = [];
  let t = 0;
  const dt = 1000 / hz;
  const push = (rx, ry, rz) => { out.push({ t, rx, ry, rz }); t += dt; };
  for (let i = 0; i < 60; i++) push(0, 0, 0); // address, 600 ms still
  // Backswing: smooth hump of +x rotation.
  for (let k = 0; k < backMs / dt; k++) push(4 * Math.sin((Math.PI * k * dt) / backMs), 0, 0);
  // Downswing: −x, ramping to peak at impact. Integrated roll about y gives face angle.
  const n = downMs / dt;
  for (let k = 0; k <= n; k++) {
    const f = k / n;
    const w = peak * Math.sin((Math.PI / 2) * f);
    push(-w * Math.cos(sideways), ((roll * Math.PI) / 180) / (downMs / 1000), -w * Math.sin(sideways));
  }
  // Follow-through: slows down.
  for (let k = 1; k < 20; k++) { const w = peak * Math.max(0, 1 - k / 6); push(-w * Math.cos(sideways), 0, -w * Math.sin(sideways)); }
  return out;
}

function run(det, samples) {
  det.arm();
  const events = [];
  for (const s of samples) { const e = det.feed(s); if (e) events.push(e); }
  return events;
}

test('detects a full swing and reports power relative to calibration', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const ev = run(det, synthSwing({ peak: 26 }));
  assert.deepEqual(ev.map((e) => e.type), ['address', 'backswing', 'top', 'swing']);
  const sw = ev.at(-1).swing;
  assert.ok(Math.abs(sw.power - 1) < 0.05, `power ${sw.power}`);
  assert.ok(Math.abs(sw.faceAngle) < 1, `face ${sw.faceAngle}`);
  assert.ok(sw.tempo > 2.5 && sw.tempo < 3.5, `tempo ${sw.tempo}`);
});

test('a softer swing gives proportionally less club speed', () => {
  const det = new SwingDetector({ refOmega: 26 });
  const sw = run(det, synthSwing({ peak: 13 })).at(-1).swing;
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

test('putter mode detects a gentle pendulum stroke', () => {
  const det = new SwingDetector({ putter: true });
  const ev = run(det, synthSwing({ peak: 2, backMs: 600, downMs: 300 }));
  const sw = ev.at(-1).swing;
  assert.equal(ev.at(-1).type, 'swing');
  const v = clubSpeedFor(CLUB_BY_ID.PT, sw);
  assert.ok(v > 1.5 && v < 2.1, `putter head speed ${v}`);
});

test('waggles at address do not trigger a swing', () => {
  const det = new SwingDetector();
  det.arm();
  let t = 0;
  const events = [];
  for (let i = 0; i < 60; i++) { const e = det.feed({ t: (t += 10), rx: 0, ry: 0, rz: 0 }); if (e) events.push(e.type); }
  for (let i = 0; i < 100; i++) { const e = det.feed({ t: (t += 10), rx: 0.8 * Math.sin(i / 5), ry: 0, rz: 0 }); if (e) events.push(e.type); }
  assert.deepEqual(events, ['address']);
});
