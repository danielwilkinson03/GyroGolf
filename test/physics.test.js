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
