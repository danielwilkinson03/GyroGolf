// The phone-only game's headless core (public/core/core.js): a round driven only by commands and
// sensor samples, exactly as the Godot app drives it.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createCore } from '../public/core/core.js';
import { courseMeta } from '../shared/course.js';

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const DEMO = JSON.parse(fs.readFileSync(path.join(ROOT, 'courses', 'gyrogolf-links-demo.json'), 'utf8'));

function harness(prefs = { calVersion: 2, refOmega: 18.9 }) {
  const events = [];
  let seed = 1;
  const core = createCore({
    emit: (e) => events.push(e),
    listCourses: async () => [courseMeta(DEMO)],
    loadCourse: async () => structuredClone(DEMO),
    getConditions: async () => ({ live: false, source: 'test', tempC: 18, humidity: 50, windSpeed: 0, windFromDeg: 0, weatherCode: 0, firmness: 0.6 }),
    loadPrefs: () => prefs,
    savePrefs: () => {},
    random: () => ((seed = (seed * 16807) % 2147483647) / 2147483647),
  });
  const last = (t) => [...events].reverse().find((e) => e.t === t);
  return { core, events, last };
}

test('core: a hole from tee to cup with simulated swings', async () => {
  const { core, last } = harness();
  await core.cmd({ t: 'init' });
  assert.equal(last('courses').list.length, 1);
  await core.cmd({ t: 'start', courseId: DEMO.id, holes: 'front', conditions: 'calm' });
  const geo = last('course');
  assert.ok(geo.heights.length > 1000 && geo.surfaceCodes.length > 1000 && geo.trees.length > 100);
  assert.equal(last('hole').number, 1);
  await core.cmd({ t: 'introDone' });
  let turn = last('turn');
  assert.equal(turn.clubId, 'DR');
  assert.ok(turn.preview.length > 5, 'predicted flight for the aim line');
  for (let shot = 0; shot < 12 && core.state.phase !== 'scorecard'; shot++) {
    turn = last('turn');
    await core.cmd({ t: 'ready' });
    assert.equal(core.state.phase, 'swinging');
    await core.cmd({ t: 'simSwing', power: turn.putting ? turn.target ?? 0.5 : turn.powerHint ?? 1 });
    const s = last('shot');
    assert.ok(s.path.length > 3 && s.stats.carry >= 0);
    await core.cmd({ t: 'shotShown' });
  }
  assert.equal(core.state.phase, 'scorecard');
  assert.ok(last('scorecard').scores.p1[1] >= 1);
  await core.cmd({ t: 'next' });
  assert.equal(last('hole').number, 2);
});

test('core: a real recorded drive through the gyro path becomes a shot', async () => {
  const { core, last } = harness();
  await core.cmd({ t: 'init' });
  await core.cmd({ t: 'start', courseId: DEMO.id, conditions: 'calm' });
  await core.cmd({ t: 'introDone' });
  await core.cmd({ t: 'ready' });
  const rows = JSON.parse(fs.readFileSync(path.join(ROOT, 'test/fixtures/swings/full-3-pixel9pro-b5.json'), 'utf8'));
  const flat = [];
  for (let k = 120; k >= 1; k--) flat.push(rows[0][0] - k * 5, 0, 0, 0);
  for (const r of rows) flat.push(...r);
  for (let i = 0; i < flat.length && core.state.phase === 'swinging'; i += 4 * 8) core.gyro(flat.slice(i, i + 4 * 8));
  const s = last('shot');
  assert.ok(s, 'the recorded swing produced a shot');
  assert.ok(s.swing.peakOmega > 20 && s.swing.peakOmega < 30, `peak ${s.swing.peakOmega}`);
  assert.ok(s.stats.carry > 150, `carry ${s.stats.carry}`);
});

test('core: ghost ball on the first practice stroke of every putt, meter only after', async () => {
  const { core, last, events } = harness();
  await core.cmd({ t: 'init' });
  await core.cmd({ t: 'start', courseId: DEMO.id, conditions: 'calm' });
  await core.cmd({ t: 'introDone' });
  // Put the ball on the green, 6 m from the pin, and switch to the putter.
  const r = core.state.round;
  const pin = r.hole.pin;
  r.balls.p1.pos = [pin[0] + 6, pin[1], r.course.heightAt(pin[0] + 6, pin[1])];
  r.balls.p1.lie = 'green';
  r.balls.p1.teed = false;
  await core.cmd({ t: 'clubSet', id: 'PT' });
  const practice = async () => { await core.cmd({ t: 'practice' }); await core.cmd({ t: 'simSwing', power: 0.6 }); return last('practice'); };
  assert.ok((await practice()).ghost, 'first practice stroke of this putt rolls a ghost');
  assert.equal((await practice()).ghost, null, 'second practice stroke: meter only');
  r.balls.p1.pos = [pin[0] + 3, pin[1], r.course.heightAt(pin[0] + 3, pin[1])];
  r.balls.p1.strokes += 1;
  assert.ok((await practice()).ghost, 'a new putt (new ball position) gets its ghost again');
  assert.ok(events.filter((e) => e.t === 'practice').length === 3);
});

test('core: calibration from three real full swings', async () => {
  const { core, last } = harness({ calVersion: 0 });
  await core.cmd({ t: 'init' });
  assert.equal(last('courses').prefs.needsCal, true);
  await core.cmd({ t: 'calibrate' });
  const rows = JSON.parse(fs.readFileSync(path.join(ROOT, 'test/fixtures/swings/full-3-pixel9pro-b5.json'), 'utf8'));
  const flat = [];
  for (let k = 120; k >= 1; k--) flat.push(rows[0][0] - k * 5, 0, 0, 0);
  for (const r of rows) flat.push(...r);
  core.gyro(flat);
  const done = last('cal');
  assert.equal(done.state, 'done', JSON.stringify(done));
  assert.equal(done.prefs.needsCal, false);
  assert.ok(done.prefs.refOmega > 20 && done.prefs.refOmega < 30, `ref ${done.prefs.refOmega}`);
});
