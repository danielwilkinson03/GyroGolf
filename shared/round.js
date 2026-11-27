// Round rules: turn order, strokes, penalties and the scorecard. Pure logic, no rendering.

import { simulateShot } from './physics.js';
import { CLUBS, launchFromSwing } from './clubs.js';

export const MAX_STROKES = 10; // pick up after this many on a hole

export class Round {
  /**
   * players: [{ id, name }]
   * settings: { holes: [numbers], teeIndex: 0 (back) | 1 (forward) }
   */
  constructor(course, players, settings = {}) {
    this.course = course;
    this.players = players.map((p, i) => ({ ...p, order: i }));
    this.holeNumbers = settings.holes ?? course.holes.map((h) => h.number);
    this.teeIndex = settings.teeIndex ?? 0;
    this.holeIdx = 0;
    this.scores = Object.fromEntries(this.players.map((p) => [p.id, {}]));
    this.startHole();
  }

  /** Plain data for saving (resume after the TV app restarts). */
  toJSON() {
    return {
      players: this.players, holeNumbers: this.holeNumbers, teeIndex: this.teeIndex, holeIdx: this.holeIdx,
      scores: this.scores, balls: this.balls, teeOrder: this.teeOrder, lastHoleWinnerOrder: this.lastHoleWinnerOrder,
    };
  }

  static fromJSON(course, j) {
    const r = Object.create(Round.prototype);
    Object.assign(r, structuredClone(j));
    r.course = course;
    return r;
  }

  get hole() { return this.course.hole(this.holeNumbers[this.holeIdx]); }
  get finished() { return this.holeIdx >= this.holeNumbers.length; }

  teePosition(hole = this.hole) {
    const t = hole.tees[Math.min(this.teeIndex, hole.tees.length - 1)];
    return [t[0], t[1], this.course.heightAt(t[0], t[1])];
  }

  startHole() {
    if (this.finished) return;
    const tee = this.teePosition();
    this.balls = {};
    for (const p of this.players) {
      this.balls[p.id] = { pos: [...tee], prevPos: [...tee], strokes: 0, holed: false, lie: 'tee', teed: true, pickedUp: false };
    }
    this.lastHoleWinnerOrder = this.lastHoleWinnerOrder ?? this.players.map((p) => p.id);
    this.teeOrder = [...this.lastHoleWinnerOrder];
  }

  pinPosition() {
    const p = this.hole.pin;
    return [p[0], p[1], this.course.heightAt(p[0], p[1])];
  }

  distanceToPin(pid) {
    const b = this.balls[pid];
    const pin = this.hole.pin;
    return Math.hypot(b.pos[0] - pin[0], b.pos[1] - pin[1]);
  }

  /** Who plays next: everyone tees off in honour order, then farthest from the hole. */
  currentPlayerId() {
    const active = this.players.filter((p) => !this.balls[p.id].holed);
    if (!active.length) return null;
    const onTee = this.teeOrder.filter((id) => this.balls[id]?.teed && !this.balls[id].holed);
    if (onTee.length) return onTee[0];
    return active.sort((a, b) => this.distanceToPin(b.id) - this.distanceToPin(a.id))[0].id;
  }

  /**
   * Record a simulated shot. Penalties follow the Rules of Golf:
   *  - water: 1 stroke, drop near where it went in (on dry ground, no nearer the hole)
   *  - out of bounds: local Rule E-5 — 2 strokes, drop back in play near where it left the
   *    playable area (no need to replay from the tee)
   *  - at rest in the woods: unplayable, 1 stroke, drop at the nearest clear spot no nearer the hole
   */
  applyShot(pid, sim) {
    const b = this.balls[pid];
    b.prevPos = [...b.pos];
    b.strokes += 1;
    b.teed = false;
    let penalty = 0;
    let message = '';
    const pin = this.hole.pin;
    if (sim.result === 'holed') {
      b.holed = true;
      b.pos = this.pinPosition();
      message = holedMessage(b.strokes, this.hole.par);
    } else if (sim.result === 'water') {
      penalty = 1;
      b.pos = this.dropFromWater(sim.path, b.prevPos);
      message = 'In the water — penalty stroke, drop taken';
    } else if (sim.result === 'out') {
      penalty = 2;
      b.pos = this.dropFromOut(sim.path, b.prevPos);
      message = 'Out of bounds — 2-stroke penalty, dropped back in play';
    } else {
      b.pos = [...sim.end];
      if (this.course.isUnplayable(b.pos[0], b.pos[1])) {
        const drop = this.course.findDrop(b.pos[0], b.pos[1], pin, 80);
        if (drop) {
          penalty = 1;
          b.pos = drop;
          message = 'Unplayable in the trees — penalty stroke, drop taken';
        }
      }
    }
    b.strokes += penalty;
    if (!b.holed) b.lie = this.course.surfaceAt(b.pos[0], b.pos[1]);
    if (!b.holed && b.strokes >= MAX_STROKES) {
      b.holed = true;
      b.pickedUp = true;
      message = 'Picked up';
    }
    if (b.holed) this.scores[pid][this.hole.number] = b.strokes;
    return { penalty, message, lie: b.lie, holed: b.holed, strokes: b.strokes };
  }

  /** Last point of the flight still over playable ground, then the nearest drop spot to it. */
  dropFromOut(path, fallback) {
    const c = this.course;
    for (let i = path.length - 1; i >= 0; i--) {
      let [x, y] = path[i];
      if (c.surfaceAt(x, y) !== 'out') {
        // Step a few metres back along the flight so the drop is clearly inside the boundary.
        const prev = path[Math.max(0, i - 1)];
        const d = Math.hypot(prev[0] - x, prev[1] - y);
        if (d > 0.01) { const k = Math.min(1, 4 / d); x += (prev[0] - x) * k; y += (prev[1] - y) * k; }
        const drop = c.findDrop(x, y, this.hole.pin, 45);
        if (drop) return drop;
        break;
      }
    }
    return [...fallback];
  }

  dropFromWater(path, fallback) {
    // Walk back along the flight path to the last dry point, then 2 m further back.
    for (let i = path.length - 1; i >= 0; i--) {
      const [x, y] = path[i];
      if (this.course.surfaceAt(x, y) !== 'water' && this.course.heightAt(x, y) >= path[i][2] - 3) {
        const j = Math.max(0, i - 3);
        const p = path[j];
        if (this.course.surfaceAt(p[0], p[1]) !== 'water') return [p[0], p[1], this.course.heightAt(p[0], p[1])];
      }
    }
    return [...fallback];
  }

  holeComplete() { return this.players.every((p) => this.balls[p.id].holed); }

  /** Add a late joiner: they start the current hole from the tee (earlier holes stay blank). */
  addPlayer(p) {
    if (this.players.some((x) => x.id === p.id)) return false;
    this.players.push({ ...p, order: this.players.length });
    this.scores[p.id] = {};
    const tee = this.teePosition();
    this.balls[p.id] = { pos: [...tee], prevPos: [...tee], strokes: 0, holed: false, lie: 'tee', teed: true, pickedUp: false };
    this.teeOrder.push(p.id);
    this.lastHoleWinnerOrder?.push(p.id);
    return true;
  }

  /** Drop a player from the round (e.g. their phone left). Returns false if they're the last one. */
  removePlayer(pid) {
    if (this.players.length <= 1 || !this.players.some((p) => p.id === pid)) return false;
    this.players = this.players.filter((p) => p.id !== pid);
    delete this.balls[pid];
    this.teeOrder = this.teeOrder.filter((id) => id !== pid);
    this.lastHoleWinnerOrder = this.lastHoleWinnerOrder?.filter((id) => id !== pid);
    return true;
  }

  nextHole() {
    // Honour: lowest score on the hole just played tees off first.
    const n = this.hole.number;
    this.lastHoleWinnerOrder = [...this.players]
      .sort((a, b) => (this.scores[a.id][n] ?? 99) - (this.scores[b.id][n] ?? 99) || a.order - b.order)
      .map((p) => p.id);
    this.holeIdx += 1;
    this.startHole();
  }

  totals() {
    return this.players.map((p) => {
      const s = this.scores[p.id];
      let strokes = 0, par = 0;
      for (const n of this.holeNumbers) {
        if (s[n] != null) { strokes += s[n]; par += this.course.hole(n).par; }
      }
      return { id: p.id, name: p.name, strokes, toPar: strokes - par };
    });
  }
}

export function holedMessage(strokes, par) {
  if (strokes === 1) return 'HOLE IN ONE!';
  const d = strokes - par;
  return ({ '-3': 'Albatross!', '-2': 'Eagle!', '-1': 'Birdie!', 0: 'Par', 1: 'Bogey', 2: 'Double bogey', 3: 'Triple bogey' })[d] ?? `${strokes} strokes`;
}

/** Heading (deg, 0 = north, 90 = east) from a to b. */
export function headingTo(a, b) {
  return (Math.atan2(b[0] - a[0], b[1] - a[1]) * 180) / Math.PI;
}

/**
 * Caddie: simulate a full stock swing with every club along the aim line from the ball's
 * actual position, in the actual conditions, and pick the one that finishes closest to target.
 */
export function suggestClub(course, pos, target, env, lie, playerPower = 1, opts = {}) {
  const dist = Math.hypot(target[0] - pos[0], target[1] - pos[1]);
  const onGreen = lie === 'green' || (lie === 'fringe' && dist < 25);
  if (onGreen) return { clubId: 'PT', results: [] };
  const aim = headingTo(pos, target);
  const results = [];
  for (const club of CLUBS) {
    if (club.putter) continue;
    if (club.id === 'DR' && lie !== 'tee') continue;
    const L = launchFromSwing(club, { clubSpeed: club.clubSpeed * playerPower }, lie);
    const sim = simulateShot(pos, L, aim, course, { ...env, firmness: env.firmness }, { dt: 0.01, noTrees: true });
    const along = sim.total;
    results.push({ clubId: club.id, carry: sim.carry, total: along, end: sim.end });
  }
  // Long shots: use total distance; approaches: carry should reach without flying the green much.
  const approach = dist < 230;
  let best = results[0];
  let bestErr = Infinity;
  for (const r of results) {
    const d = approach ? r.carry + Math.min(8, (r.total - r.carry)) : r.total;
    const err = d >= dist ? (d - dist) * (approach ? 1.2 : 1) : (dist - d) * (approach ? 1 : 0.6);
    if (err < bestErr) { bestErr = err; best = r; }
  }
  // Very short shots: a wedge it is.
  if (dist < 60) best = results.find((r) => r.clubId === (dist < 30 ? 'LW' : 'SW')) ?? best;
  return { clubId: best.clubId, results };
}
