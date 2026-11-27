import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { Course } from '../shared/course.js';
import { Round, suggestClub, holedMessage } from '../shared/round.js';

const data = JSON.parse(fs.readFileSync(new URL('../courses/gyrogolf-links-demo.json', import.meta.url)));
const course = new Course(data);

test('course surfaces: tees, greens, water and out of bounds are where they were mapped', () => {
  for (const h of course.holes) {
    assert.equal(course.surfaceAt(...h.tees[0]), 'tee', `hole ${h.number} tee`);
    assert.equal(course.surfaceAt(...h.pin), 'green', `hole ${h.number} pin`);
  }
  assert.equal(course.surfaceAt(-175, 430), 'water');
  assert.equal(course.surfaceAt(-555, -455), 'out');
  const n = course.normalAt(0, 0);
  assert.ok(Math.abs(Math.hypot(...n) - 1) < 1e-9);
});

const sim = (end, result = 'ok', path = null) => ({ end, result, path: path ?? [[...end, 0]], carry: 0, total: 0 });

test('honour on the tee, then farthest from the hole plays', () => {
  const r = new Round(course, [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }]);
  assert.equal(r.currentPlayerId(), 'a');
  const pin = r.hole.pin;
  r.applyShot('a', sim([pin[0], pin[1] - 150, 0]));
  assert.equal(r.currentPlayerId(), 'b'); // b still on the tee
  r.applyShot('b', sim([pin[0], pin[1] - 80, 0]));
  assert.equal(r.currentPlayerId(), 'a'); // a is farther
});

test('water costs a stroke and drops on dry land; OB is a 2-stroke drop back in play', () => {
  const r = new Round(course, [{ id: 'a', name: 'A' }]);
  const tee = r.balls.a.pos;
  const path = [[0, 300, 20, 0], [-100, 400, 15, 1], [-175, 430, 0, 2]];
  const out = r.applyShot('a', sim([-175, 430, 0], 'water', path));
  assert.equal(out.penalty, 1);
  assert.equal(r.balls.a.strokes, 2);
  assert.notEqual(course.surfaceAt(r.balls.a.pos[0], r.balls.a.pos[1]), 'water');
  // Sliced out of bounds: flight path crosses the boundary on the west side.
  const outPath = [[-300, 300, 30, 0], [-470, 300, 20, 1], [-520, 300, 5, 2], [-555, 300, 0, 3]];
  const ob = r.applyShot('a', sim([-555, 300, 0], 'out', outPath));
  assert.equal(ob.penalty, 2);
  assert.equal(r.balls.a.strokes, 5);
  const [x, y] = r.balls.a.pos;
  assert.ok(course.isDropSpot(x, y), `dropped on ${course.surfaceAt(x, y)}`);
  assert.ok(x > -520 && x < -440, `dropped near where it left the course (x=${x.toFixed(0)})`);
  assert.notDeepEqual(r.balls.a.pos, tee);
});

test('holing out records the score and the round advances', () => {
  const r = new Round(course, [{ id: 'a', name: 'A' }], { holes: [1, 2] });
  r.applyShot('a', sim([0, 0, 0]));
  r.applyShot('a', sim([0, 0, 0], 'holed'));
  assert.ok(r.holeComplete());
  assert.equal(r.scores.a[1], 2);
  r.nextHole();
  assert.equal(r.hole.number, 2);
  r.applyShot('a', sim([0, 0, 0], 'holed'));
  r.nextHole();
  assert.ok(r.finished);
  const t = r.totals()[0];
  assert.equal(t.strokes, 3);
  assert.equal(t.toPar, 3 - (course.hole(1).par + course.hole(2).par));
  assert.equal(holedMessage(1, 3), 'HOLE IN ONE!');
  assert.equal(holedMessage(3, 4), 'Birdie!');
});

test('the caddie picks the putter on the green and a long club off the tee', () => {
  const env = { wind: { x: 0, y: 0 }, firmness: 0.6 };
  const h = course.hole(1);
  const pin = [...h.pin, course.heightAt(...h.pin)];
  assert.equal(suggestClub(course, [pin[0] + 5, pin[1], pin[2]], pin, env, 'green').clubId, 'PT');
  const tee = [...h.tees[0], course.heightAt(...h.tees[0])];
  assert.equal(suggestClub(course, tee, h.pin, env, 'tee').clubId, 'DR');
  const p150 = [pin[0], pin[1] - 150, course.heightAt(pin[0], pin[1] - 150)];
  const mid = suggestClub(course, p150, pin, env, 'fairway').clubId;
  assert.ok(['9I', '8I', '7I', '6I', '5I'].includes(mid), `150 m -> ${mid}`);
});

test('a player can be removed mid-hole and play continues', () => {
  const r = new Round(course, [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }]);
  assert.equal(r.currentPlayerId(), 'a');
  assert.ok(r.removePlayer('a'));
  assert.equal(r.currentPlayerId(), 'b');
  assert.equal(r.removePlayer('b'), false, 'never removes the last player');
  r.applyShot('b', sim([0, 0, 0], 'holed'));
  assert.ok(r.holeComplete());
});

test('generated detail: bunkers sit below their surroundings, greens and tees above', () => {
  const flatC = new Course(data, { sculpt: false });
  const avg = (c, type) => {
    let s = 0, n = 0;
    for (const f of data.features.filter((f) => f.type === type)) {
      const [cx, cy] = f.rings[0].reduce((a, p) => [a[0] + p[0], a[1] + p[1]], [0, 0]).map((v) => v / f.rings[0].length);
      s += c.heightAt(cx, cy) - flatC.heightAt(cx, cy); n++;
    }
    return s / n;
  };
  assert.ok(avg(course, 'bunker') < -0.2, `bunkers ${avg(course, 'bunker')}`);
  assert.ok(avg(course, 'green') > 0.05, `greens ${avg(course, 'green')}`);
  assert.ok(avg(course, 'tee') > 0.1, `tees ${avg(course, 'tee')}`);
  assert.ok(Math.abs(data.terrain.heights[0] - flatC.heights[0]) < 1e-5, 'source data untouched');
});

test('a late joiner starts the current hole from the tee', () => {
  const r = new Round(course, [{ id: 'a', name: 'A' }], { holes: [1, 2] });
  r.applyShot('a', sim([r.hole.pin[0], r.hole.pin[1] - 100, 0]));
  assert.ok(r.addPlayer({ id: 'b', name: 'B' }));
  assert.equal(r.addPlayer({ id: 'b', name: 'B' }), false);
  assert.equal(r.currentPlayerId(), 'b', 'b tees off');
  assert.equal(r.balls.b.lie, 'tee');
});

test('a ball at rest in the woods is an unplayable drop to clear ground', () => {
  const r = new Round(course, [{ id: 'a', name: 'A' }]);
  const woods = data.features.find((f) => f.type === 'woods').rings[0];
  const [cx, cy] = woods.reduce((acc, p) => [acc[0] + p[0], acc[1] + p[1]], [0, 0]).map((v) => v / woods.length);
  assert.equal(course.surfaceAt(cx, cy), 'woods');
  const out = r.applyShot('a', sim([cx, cy, 0]));
  assert.equal(out.penalty, 1);
  assert.ok(course.isDropSpot(r.balls.a.pos[0], r.balls.a.pos[1]));
});

test('a round can be saved and resumed exactly where it was', () => {
  const r = new Round(course, [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }], { holes: [1, 2, 3] });
  r.applyShot('a', sim([r.hole.pin[0], r.hole.pin[1] - 120, 0]));
  const saved = JSON.parse(JSON.stringify(r.toJSON()));
  const back = Round.fromJSON(course, saved);
  assert.equal(back.currentPlayerId(), r.currentPlayerId());
  assert.deepEqual(back.balls.a.pos, r.balls.a.pos);
  assert.equal(back.hole.number, 1);
  back.applyShot('b', sim([0, 0, 0], 'holed'));
  assert.equal(back.scores.b[1], 1);
});

test('among trees you play it; only against a trunk or deep in a wood is it unplayable', () => {
  const grove = [[-300, 150], [-306, 154], [-296, 157], [-302, 145], [-308, 149]].map(([x, y]) => [x, y, 15]);
  const c2 = new Course({ ...data, trees: [...data.trees, ...grove] });
  const t = c2.trees.find((tr) => Math.hypot(tr.x + 300, tr.y - 150) < 0.5);
  // Among the trees but 3 m from any trunk: a bad lie, still playable.
  const r = new Round(c2, [{ id: 'a', name: 'A' }]);
  const spot = [t.x + 3, t.y - 2];
  assert.ok(c2.nearestTrunk(...spot, 5) > 1.2 && !c2.isUnplayable(...spot));
  assert.equal(r.applyShot('a', sim([...spot, 0])).penalty, 0);
  // Right at the base of a trunk: unplayable, drop to clear ground.
  const r2 = new Round(c2, [{ id: 'a', name: 'A' }]);
  const out = r2.applyShot('a', sim([t.x + 0.5, t.y, 0]));
  assert.equal(out.penalty, 1);
  assert.match(out.message, /Unplayable/);
  assert.ok(c2.isDropSpot(r2.balls.a.pos[0], r2.balls.a.pos[1]));
});
