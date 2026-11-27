import { test } from 'node:test';
import assert from 'node:assert/strict';
import { simulateShot, airDensity, greenDecel } from '../shared/physics.js';
import { CLUB_BY_ID, launchFromSwing } from '../shared/clubs.js';

const flat = { heightAt: () => 0, normalAt: () => [0, 0, 1], surfaceAt: () => 'fairway' };
const M_TO_YD = 1.0936133;
const stock = (id, extra = {}) => launchFromSwing(CLUB_BY_ID[id], { clubSpeed: CLUB_BY_ID[id].clubSpeed, ...extra }, 'tee');

test('tour-speed carries match TrackMan averages within 6%', () => {
  const targets = { DR: 275, '7I': 172, PW: 136 }; // yards
  for (const [id, yd] of Object.entries(targets)) {
    const r = simulateShot([0, 0, 0], stock(id), 0, flat, { tempC: 15, humidity: 50 });
    const carry = r.carry * M_TO_YD;
    assert.ok(Math.abs(carry - yd) / yd < 0.06, `${id} carried ${carry.toFixed(0)} yd, expected ~${yd}`);
  }
});

test('headwind shortens and tailwind lengthens a drive', () => {
  const calm = simulateShot([0, 0, 0], stock('DR'), 0, flat, {}).carry;
  const into = simulateShot([0, 0, 0], stock('DR'), 0, flat, { wind: { x: 0, y: -8 } }).carry;
  const down = simulateShot([0, 0, 0], stock('DR'), 0, flat, { wind: { x: 0, y: 8 } }).carry;
  assert.ok(into < calm - 15, `into ${into} vs calm ${calm}`);
  assert.ok(down > calm + 8, `down ${down} vs calm ${calm}`);
});

test('crosswind and open face both push the ball right', () => {
  const r1 = simulateShot([0, 0, 0], stock('7I'), 0, flat, { wind: { x: 6, y: 0 } });
  assert.ok(r1.end[0] > 3, `crosswind drift ${r1.end[0]}`);
  const slice = stock('7I', { faceAngle: 4, path: -4 });
  const r2 = simulateShot([0, 0, 0], slice, 0, flat, {});
  assert.ok(r2.end[0] > 15, `slice finished ${r2.end[0]} m right`);
  const hook = stock('7I', { faceAngle: -4, path: 4 });
  assert.ok(simulateShot([0, 0, 0], hook, 0, flat, {}).end[0] < -15);
});

test('thin air at altitude carries further (Denver effect)', () => {
  assert.ok(airDensity(15, 1600) < airDensity(15, 0) * 0.86);
  const sea = simulateShot([0, 0, 0], stock('7I'), 0, flat, { altitudeM: 0 }).carry;
  const high = simulateShot([0, 0, 0], stock('7I'), 0, flat, { altitudeM: 1600 }).carry;
  assert.ok(high > sea * 1.04, `${high} vs ${sea}`);
});

test('stimpmeter: ball leaving the ramp rolls the stimp distance on a flat green', () => {
  const green = { ...flat, surfaceAt: () => 'green', greenSpeed: 10 };
  const putt = { speed: 1.83, launchDeg: 0, azimuthDeg: 0, spinRpm: 0, spinAxisDeg: 0 };
  // firmness 0.5 makes the firmness factor exactly 1.
  const r = simulateShot([0, 0, 0], putt, 0, green, { firmness: 0.5 });
  assert.ok(Math.abs(r.total - 3.048 / 1.0) < 0.15, `rolled ${r.total.toFixed(2)} m`);
  assert.ok(Math.abs(greenDecel(10) - 0.549) < 0.01);
});

test('water ends the shot with result "water"', () => {
  const pond = { ...flat, surfaceAt: (x, y) => (y > 100 && y < 400 ? 'water' : 'fairway') };
  const r = simulateShot([0, 0, 0], stock('7I'), 0, pond, {});
  assert.equal(r.result, 'water');
});

test('a well-struck putt at the right pace drops', () => {
  const green = { ...flat, surfaceAt: () => 'green', greenSpeed: 10 };
  const v = Math.sqrt(2 * greenDecel(10) * 3.3); // 3 m putt, finishing 30 cm past
  const r = simulateShot([0, 0, 0], { speed: v, launchDeg: 0, azimuthDeg: 0, spinRpm: 0, spinAxisDeg: 0 }, 0, green, { firmness: 0.5 }, { hole: { x: 0, y: 3 } });
  assert.equal(r.result, 'holed');
});

test('trees only exist where they are drawn: passing beside one never touches the ball', () => {
  // One 15 m oak, 10 m left of the target line, 60 m out.
  const tree = { x: -10, y: 60, h: 15, w: 12, kind: 0 };
  const oneTree = {
    ...flat,
    treeAt(x, y, z) {
      const d = Math.hypot(x - tree.x, y - tree.y);
      if (z < 0 || z > tree.h) return null;
      if (d < 0.35 && z < 5) return { tree, part: 'trunk' };
      const rel = (z - 4.5) / 10.5;
      const r = 6 * 0.85 * Math.sqrt(Math.max(0, 1 - (2 * rel - 1) ** 2));
      return rel >= 0 && rel <= 1 && d < r ? { tree, part: 'canopy' } : null;
    },
  };
  for (let seed = 1; seed <= 20; seed++) {
    const clear = simulateShot([0, 0, 0], stock('7I'), 0, oneTree, {}, { seed });
    const open = simulateShot([0, 0, 0], stock('7I'), 0, flat, {}, { seed });
    assert.ok(Math.abs(clear.total - open.total) < 0.5, `seed ${seed}: ball touched by a tree it never reached`);
  }
  // Straight at the tree, low: it can be deflected, but never hangs in the air.
  const low = { ...stock('PW'), launchDeg: 8 };
  for (let seed = 1; seed <= 20; seed++) {
    const r = simulateShot([-10, 40, 0], low, 0, oneTree, {}, { seed });
    const landed = r.path.findIndex((p) => p[2] <= 0.01 && p[3] > 0.3);
    assert.ok(landed < 0 || r.path[landed][3] < 6, `seed ${seed}: airborne too long`);
  }
});

test('shot shaping: draw curves left, fade right, high flies higher, more spin stops quicker', () => {
  const shaped = (shape) => simulateShot([0, 0, 0], launchFromSwing(CLUB_BY_ID['6I'], { clubSpeed: CLUB_BY_ID['6I'].clubSpeed, shape }, 'fairway'), 0, flat, { firmness: 0.6 });
  const straight = shaped({});
  const draw = shaped({ curve: -1 }), fade = shaped({ curve: 1 });
  assert.ok(draw.end[0] < -8 && fade.end[0] > 8, `draw ${draw.end[0].toFixed(1)} fade ${fade.end[0].toFixed(1)}`);
  // Shaped shots still finish near the target line (they start the other way and bend back).
  assert.ok(Math.abs(draw.end[0]) < 30 && Math.abs(fade.end[0]) < 30);
  assert.ok(shaped({ height: 1 }).apex > straight.apex + 3 && shaped({ height: -1 }).apex < straight.apex - 3);
  const rollOf = (r) => r.total - r.carry;
  assert.ok(rollOf(shaped({ spin: 1 })) < rollOf(shaped({ spin: -1 })), 'more spin, less release');
});

test('difficulty: Easy tames a big miss, Pro keeps it; small errors vanish on Easy', async () => {
  const { applyDifficulty } = await import('../shared/difficulty.js');
  const miss = { faceAngle: -20, path: 10, strike: 0.6, power: 1 };
  const easy = applyDifficulty(miss, 'easy'), normal = applyDifficulty(miss, 'normal'), pro = applyDifficulty(miss, 'pro');
  assert.ok(Math.abs(easy.faceAngle) <= 6 && Math.abs(normal.faceAngle) <= 12 && pro.faceAngle === -20);
  assert.ok(easy.strike > normal.strike && normal.strike > pro.strike);
  assert.equal(applyDifficulty({ faceAngle: 2.5, path: -2 }, 'easy').faceAngle, 0);
  const hooked = (sw) => simulateShot([0, 0, 0], launchFromSwing(CLUB_BY_ID['7I'], { clubSpeed: CLUB_BY_ID['7I'].clubSpeed, ...sw }, 'fairway'), 0, flat, {});
  assert.ok(Math.abs(hooked(easy).end[0]) < Math.abs(hooked(pro).end[0]) / 2.5, 'Easy keeps a hook far closer to the target line');
  // Lie penalty from the rough is milder on Easy.
  const fromRough = (lieK) => launchFromSwing(CLUB_BY_ID['7I'], { clubSpeed: CLUB_BY_ID['7I'].clubSpeed, lieK }, 'deep_rough').speed;
  assert.ok(fromRough(0.4) > fromRough(1));
});
