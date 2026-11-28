// GyroGolf game core: everything except drawing. Runs headless inside the phone app (a hidden
// WebView next to the Godot renderer) and under Node (tests, desktop renderer, screenshots).
// It is the same shared code the old apps used: SwingDetector (replay-tested on real recordings),
// calibration, difficulty, ball physics, rules, caddie, practice ghost putts.
//
//   const core = createCore(deps); core.cmd({t: ...}); core.gyro([t, rx, ry, rz, ...])
//   deps: emit(event), listCourses(), loadCourse(id), getConditions(lat, lon), loadPrefs(), savePrefs(p),
//         vibrate?(ms), random?()
// Commands and events are plain JSON (documented in docs/CORE_PROTOCOL.md).

import { SwingDetector, clubSpeedFor } from '../../shared/swing.js';
import { CLUBS, CLUB_BY_ID, launchFromSwing } from '../../shared/clubs.js';
import { Course } from '../../shared/course.js';
import { Round, headingTo, suggestClub } from '../../shared/round.js';
import { simulateShot } from '../../shared/physics.js';
import { applyDifficulty, difficulty } from '../../shared/difficulty.js';

export const LEVELS = { pro: 1.0, amateur: 0.86, junior: 0.7 };
export const CAL_VERSION = 2;
const NO_SHAPE = { curve: 0, height: 0, spin: 0 };
const DEFAULT_CONDITIONS = { live: false, source: 'default', tempC: 16, humidity: 60, windSpeed: 3, windFromDeg: 240, weatherCode: 1, firmness: 0.6 };
const median = (a) => { const s = [...a].sort((x, y) => x - y); return s[Math.floor(s.length / 2)]; };
const round1 = (v) => Math.round(v * 10) / 10;

export function createCore(deps) {
  const emit = (e) => deps.emit(e);
  const rnd = deps.random ?? Math.random;
  const prefs = {
    lefty: false, refOmega: 22, faceBias: 0, pathBias: 0, calVersion: 0, name: 'Player',
    settings: { holes: 'all', tee: 0, conditions: 'live', level: 'amateur', difficulty: 'normal', units: 'yd' },
    ...(safe(() => deps.loadPrefs?.()) ?? {}),
  };
  const s = {
    phase: 'menu', // menu | loading | intro | aiming | swinging | flying | scorecard | calibrating
    courses: [], course: null, round: null, conditions: null, env: null,
    aim: 0, clubId: 'DR', suggested: 'DR', shape: { ...NO_SHAPE }, swinging: null, practice: false,
    ghosts: new Set(), cal: null, meterPeak: 0, lastMeter: 0, players: [{ id: 'p1', name: prefs.name }],
  };
  const detector = new SwingDetector({ leftHanded: prefs.lefty, refOmega: prefs.refOmega });

  function save() { safe(() => deps.savePrefs?.(prefs)); }
  function status() {
    return { needsCal: prefs.calVersion !== CAL_VERSION, refOmega: prefs.refOmega, faceBias: prefs.faceBias, pathBias: prefs.pathBias, lefty: prefs.lefty, name: prefs.name, settings: prefs.settings };
  }

  // ---------------- courses + round ----------------
  async function courses() {
    s.courses = await deps.listCourses();
    emit({ t: 'courses', list: s.courses, prefs: status() });
  }

  async function start(c) {
    const meta = s.courses.find((x) => x.id === c.courseId) ?? s.courses[0];
    if (!meta) return emit({ t: 'error', text: 'No courses available' });
    Object.assign(prefs.settings, pick(c, ['holes', 'tee', 'conditions', 'level', 'difficulty', 'units']));
    if (c.name) { prefs.name = String(c.name).slice(0, 16); s.players[0].name = prefs.name; }
    save();
    s.phase = 'loading';
    emit({ t: 'loading', text: `Loading ${meta.name}…` });
    const t0 = Date.now();
    const weatherP = loadConditions(meta.origin);
    const data = await deps.loadCourse(meta.id);
    s.course = new Course(data);
    emit({ t: 'course', ...courseGeometry(s.course) });
    s.conditions = (await Promise.race([weatherP, sleep(1500).then(() => null)])) ?? DEFAULT_CONDITIONS;
    s.env = envFromConditions(s.conditions);
    const nums = s.course.holes.map((h) => h.number);
    const set = prefs.settings.holes === 'front' ? nums.filter((n) => n <= 9) : prefs.settings.holes === 'back' ? nums.filter((n) => n > 9) : nums;
    s.round = new Round(s.course, s.players.map((p) => ({ id: p.id, name: p.name })), { holes: set.length ? set : nums, teeIndex: Number(prefs.settings.tee) || 0 });
    s.ghosts = new Set();
    emit({ t: 'loaded', ms: Date.now() - t0, conditions: s.conditions });
    introHole();
  }

  async function loadConditions(origin) {
    const mode = prefs.settings.conditions;
    if (mode === 'calm') return { live: false, source: 'calm', tempC: 20, humidity: 50, windSpeed: 0, windFromDeg: 0, weatherCode: 0, firmness: 0.6 };
    if (mode === 'windy') return { live: false, source: 'windy', tempC: 12, humidity: 70, windSpeed: 11, windGust: 16, windFromDeg: 250, weatherCode: 2, firmness: 0.7 };
    if (mode === 'wet') return { live: false, source: 'wet', tempC: 10, humidity: 95, windSpeed: 5, windFromDeg: 200, weatherCode: 63, firmness: 0.15 };
    try { return origin ? await deps.getConditions(origin.lat, origin.lon) : null; } catch { return null; }
  }

  function envFromConditions(c) {
    const r = (c.windFromDeg * Math.PI) / 180;
    const k = difficulty(prefs.settings.difficulty).wind;
    return {
      wind: { x: -c.windSpeed * k * Math.sin(r), y: -c.windSpeed * k * Math.cos(r) },
      tempC: c.tempC, humidity: c.humidity, pressureHpa: c.pressureHpa ?? null,
      altitudeM: s.course.baseAltitude, firmness: c.firmness ?? 0.6, gust: (c.windGust ?? c.windSpeed) * k,
    };
  }

  function shotEnv() {
    const e = s.env;
    const sp = Math.hypot(e.wind.x, e.wind.y);
    if (sp < 0.1) return e;
    const gust = Math.max(0, e.gust - sp) * rnd() * 0.6;
    const k = (sp + gust * (rnd() < 0.5 ? 1 : 0.3)) / sp;
    return { ...e, wind: { x: e.wind.x * k, y: e.wind.y * k } };
  }

  function introHole() {
    const r = s.round;
    const h = r.hole;
    s.phase = 'intro';
    emit({ t: 'hole', number: h.number, par: h.par, lengthM: h.lengthM, tee: r.teePosition(), pin: r.pinPosition(), line: h.line ?? [], index: r.holeIdx, count: r.holeNumbers.length, conditions: s.conditions, wind: windInfo(0) });
    // The renderer flies over the hole and answers {t:'introDone'}.
  }

  function defaultAim() {
    const r = s.round, pid = r.currentPlayerId(), ball = r.balls[pid], hole = r.hole, d = r.distanceToPin(pid);
    const line = hole.line ?? [];
    if (d > 260 && line.length > 2) {
      for (const pt of line.slice(1, -1)) {
        const dp = Math.hypot(pt[0] - ball.pos[0], pt[1] - ball.pos[1]);
        const toPin = Math.hypot(pt[0] - hole.pin[0], pt[1] - hole.pin[1]);
        if (toPin < d - 30 && dp > 60) return headingTo(ball.pos, pt);
      }
    }
    return headingTo(ball.pos, hole.pin);
  }

  function beginTurn() {
    const r = s.round;
    const pid = r.currentPlayerId();
    if (!pid) return holeDone();
    s.phase = 'aiming';
    const b = r.balls[pid];
    s.shape = { ...NO_SHAPE };
    s.aim = defaultAim();
    const reach = Math.min(r.distanceToPin(pid), 300);
    const h = (s.aim * Math.PI) / 180;
    const sug = suggestClub(s.course, b.pos, [b.pos[0] + Math.sin(h) * reach, b.pos[1] + Math.cos(h) * reach], s.env, b.lie, LEVELS[prefs.settings.level]);
    s.clubId = sug.clubId;
    s.suggested = sug.clubId;
    sendTurn();
  }

  /** Everything the renderer and HUD need for the current shot, incl. the predicted flight. */
  function sendTurn() {
    const r = s.round;
    const pid = r.currentPlayerId();
    if (!pid || s.phase !== 'aiming') return;
    const b = r.balls[pid];
    const club = CLUB_BY_ID[s.clubId];
    const putting = !!club.putter;
    const diff = difficulty(prefs.settings.difficulty);
    let preview = null, previewDist;
    const calm = { ...s.env, wind: { x: 0, y: 0 } };
    if (!putting) {
      const L = launchFromSwing(club, { clubSpeed: club.clubSpeed * LEVELS[prefs.settings.level], shape: s.shape }, b.lie);
      const sim = simulateShot(b.pos, L, s.aim, s.course, calm, { dt: 0.01, noTrees: true });
      previewDist = sim.carry;
      const landT = sim.landingT ?? Infinity;
      preview = sim.path.filter((p) => p[3] <= landT).filter((_, i) => i % 3 === 0).map((p) => [round1(p[0]), round1(p[1]), round1(p[2])]);
      if (sim.landing) preview.push([round1(sim.landing[0]), round1(sim.landing[1]), round1(sim.landing[2] ?? s.course.heightAt(sim.landing[0], sim.landing[1]))]);
    } else previewDist = Math.min(r.distanceToPin(pid), 30);
    const dist = r.distanceToPin(pid);
    const powerHint = putting ? null : Math.max(0.3, Math.min(1, dist / Math.max(1, previewDist)));
    const puttOmega = putting ? puttTargetOmega(b.pos) : null;
    if (putting && diff.puttLine) {
      const v = puttOmega * 0.9 * 1.5;
      const sim = simulateShot(b.pos, { speed: v, launchDeg: 0, azimuthDeg: 0, spinRpm: 0, spinAxisDeg: 0 }, s.aim, s.course, calm, { dt: 0.01, maxTime: 30, hole: { x: r.hole.pin[0], y: r.hole.pin[1] } });
      preview = sim.path.filter((_, i) => i % 4 === 0).map((p) => [round1(p[0]), round1(p[1]), Math.round(p[2] * 100) / 100]);
    }
    s.turn = { putting, powerHint, puttOmega };
    const pin = r.pinPosition();
    emit({
      t: 'turn', player: pid, name: s.players.find((p) => p.id === pid)?.name, hole: r.hole.number, par: r.hole.par,
      stroke: b.strokes + 1, lie: b.lie, ball: b.pos, pin, dist, elev: pin[2] - b.pos[2], aim: s.aim,
      clubId: s.clubId, club: club.name, suggested: s.suggested, putting, powerHint,
      target: swingTarget(), shape: s.shape, wind: windInfo(s.aim), preview, previewDist,
      slopeArrows: putting && diff.slopeArrows, units: prefs.settings.units, needsCal: prefs.calVersion !== CAL_VERSION,
      balls: s.players.map((p) => ({ id: p.id, pos: r.balls[p.id].pos, holed: r.balls[p.id].holed })),
    });
  }

  function puttTargetOmega(pos) {
    const r = s.round, pin = r.hole.pin;
    const dist = Math.hypot(pin[0] - pos[0], pin[1] - pos[1]);
    const h = (s.aim * Math.PI) / 180;
    const along = (end) => (end[0] - pos[0]) * Math.sin(h) + (end[1] - pos[1]) * Math.cos(h);
    let lo = 0.2, hi = 14;
    for (let i = 0; i < 14; i++) {
      const v = (lo + hi) / 2;
      const sim = simulateShot(pos, { speed: v, launchDeg: 0, azimuthDeg: 0, spinRpm: 0, spinAxisDeg: 0 }, s.aim, s.course, { ...s.env, wind: { x: 0, y: 0 } }, { dt: 0.01, maxTime: 30 });
      if (along(sim.end) < dist + 0.4) lo = v; else hi = v;
    }
    const lieK = { green: 1, fringe: 1, fairway: 0.85 }[r.balls[r.currentPlayerId()].lie] ?? 0.6;
    return (lo + hi) / 2 / lieK / 1.5 / 0.9;
  }

  function swingTarget() {
    const t = s.turn;
    if (!t) return null;
    if (t.putting) { const k = t.puttOmega ? t.puttOmega / detector.opts.putterRefOmega : null; return k && k <= 2 ? k : null; }
    return t.powerHint ?? 1;
  }

  function windInfo(aim) {
    const e = s.env ?? { wind: { x: 0, y: 0 } };
    const sp = Math.hypot(e.wind.x, e.wind.y);
    const towards = (Math.atan2(e.wind.x, e.wind.y) * 180) / Math.PI;
    return { speed: sp, towardsDeg: towards, rel: (((towards - aim) % 360) + 540) % 360 - 180 };
  }

  // ---------------- swinging ----------------
  function ready(practice) {
    if (s.phase !== 'aiming' && s.phase !== 'swinging') return;
    s.phase = 'swinging';
    s.practice = !!practice;
    s.meterPeak = 0;
    detector.setOptions({ putter: !!s.turn?.putting, leftHanded: prefs.lefty, refOmega: prefs.refOmega });
    detector.arm();
    emit({ t: 'swingState', state: 'arming', practice: s.practice, text: practice ? 'Practice swing — hold still at address…' : 'Hold still at address…', target: swingTarget() });
  }

  function cancel() {
    if (s.phase === 'swinging') { detector.reset(); s.phase = 'aiming'; emit({ t: 'swingState', state: 'cancelled' }); sendTurn(); }
    if (s.phase === 'calibrating') { detector.reset(); s.phase = s.cal?.back ?? 'menu'; s.cal = null; emit({ t: 'cal', state: 'cancelled', prefs: status() }); if (s.phase === 'aiming') sendTurn(); }
  }

  function gyro(flat) {
    for (let i = 0; i + 3 < flat.length; i += 4) sample({ t: flat[i], rx: flat[i + 1], ry: flat[i + 2], rz: flat[i + 3] });
  }

  function sample(smp) {
    if (s.phase === 'calibrating') return calSample(smp);
    if (s.phase !== 'swinging') return;
    const ev = detector.feed(smp);
    const pr = detector.progress();
    if (pr.phase === 'downswing') s.meterPeak = Math.max(s.meterPeak, pr.value);
    if (smp.t - s.lastMeter > 50) { s.lastMeter = smp.t; emit({ t: 'meter', phase: pr.phase, value: pr.phase === 'downswing' ? s.meterPeak : pr.value, target: swingTarget() }); }
    if (!ev) return;
    if (ev.type === 'address') { deps.vibrate?.(15); emit({ t: 'swingState', state: 'address', text: 'Swing when ready' }); }
    if (ev.type === 'backswing') emit({ t: 'swingState', state: 'backswing', text: 'Backswing…' });
    if (ev.type === 'timeout') emit({ t: 'swingState', state: 'arming', text: 'Hold still at address…' });
    if (ev.type === 'whiff') { emit({ t: 'swingState', state: 'whiff', text: 'Too gentle — try again' }); detector.arm(); }
    if (ev.type === 'swing') swung(ev.swing);
  }

  /** A swing from the sensors (or {t:'simSwing'} for tests and phones without a gyroscope). */
  function swung(sw) {
    if (!s.turn?.putting && sw.faceAngle != null && prefs.calVersion === CAL_VERSION) {
      sw.faceAngle -= prefs.faceBias ?? 0;
      sw.path -= prefs.pathBias ?? 0;
    }
    sw.target = swingTarget();
    deps.vibrate?.(40);
    if (s.practice) { practiceShot(sw); s.phase = 'aiming'; return; }
    takeShot(sw);
  }

  function readout(sw) {
    return { power: sw.power, target: sw.target, face: sw.faceAngle, path: sw.path, tempo: sw.tempo, peakOmega: sw.peakOmega };
  }

  function takeShot(sw) {
    const r = s.round;
    const pid = r.currentPlayerId();
    const b = r.balls[pid];
    const club = CLUB_BY_ID[s.clubId];
    s.phase = 'flying';
    const clubSpeed = clubSpeedFor(club, sw, LEVELS[prefs.settings.level]);
    const played = applyDifficulty(sw, prefs.settings.difficulty);
    const launch = launchFromSwing(club, { clubSpeed, faceAngle: played.faceAngle, path: played.path, strike: played.strike, lieK: played.lieK, shape: s.shape }, b.lie);
    const sim = simulateShot(b.pos, launch, s.aim, s.course, shotEnv(), { hole: { x: r.hole.pin[0], y: r.hole.pin[1] }, seed: Math.floor(rnd() * 1e9) });
    const prevLie = b.lie;
    const out = r.applyShot(pid, sim);
    const message = out.message || describeLanding(pid, out.lie, sim, prevLie);
    emit({
      t: 'shot', player: pid, club: club.name, putting: !!club.putter,
      path: sim.path.map((p) => [Math.round(p[0] * 100) / 100, Math.round(p[1] * 100) / 100, Math.round(p[2] * 100) / 100, Math.round(p[3] * 1000) / 1000]),
      landingT: sim.landingT ?? null, result: sim.result, rest: r.balls[pid].pos, holed: out.holed, penalty: out.penalty, message,
      lie: out.lie, strokes: out.strokes,
      stats: { clubSpeed, ballSpeed: launch.speed, launchDeg: launch.launchDeg, spinRpm: launch.spinRpm, carry: sim.carry, total: sim.total, face: played.faceAngle, path: played.path, faceRead: sw.faceAngle, pathRead: sw.path, tempo: sw.tempo },
      swing: readout(sw),
    });
    // The renderer plays the flight and answers {t:'shotShown'}.
  }

  function shotShown() {
    if (s.phase !== 'flying') return;
    if (s.round.holeComplete()) holeDone(); else beginTurn();
  }

  function practiceShot(sw) {
    const r = s.round;
    const pid = r.currentPlayerId();
    const b = r.balls[pid];
    const club = CLUB_BY_ID[s.clubId];
    let ghost = null, text = `Practice swing · ${Math.round((sw.power ?? 0) * 100)}%${sw.target ? ` (target ${Math.round(sw.target * 100)}%)` : ''}`;
    // Ghost ball on the FIRST practice stroke of EVERY putt (each new ball position).
    const key = `${pid}:${r.hole.number}:${b.strokes}:${b.pos[0].toFixed(2)},${b.pos[1].toFixed(2)}`;
    if (club.putter && !s.ghosts.has(key)) {
      s.ghosts.add(key);
      const clubSpeed = clubSpeedFor(club, sw, LEVELS[prefs.settings.level]);
      const played = applyDifficulty(sw, prefs.settings.difficulty);
      const launch = launchFromSwing(club, { clubSpeed, faceAngle: played.faceAngle, path: played.path, strike: played.strike }, b.lie);
      const sim = simulateShot(b.pos, launch, s.aim, s.course, shotEnv(), { hole: { x: r.hole.pin[0], y: r.hole.pin[1] }, seed: 7 });
      ghost = sim.path.map((p) => [Math.round(p[0] * 100) / 100, Math.round(p[1] * 100) / 100, Math.round(p[2] * 100) / 100, Math.round(p[3] * 1000) / 1000]);
      const left = Math.hypot(sim.end[0] - r.hole.pin[0], sim.end[1] - r.hole.pin[1]);
      text = sim.result === 'holed' ? 'Practice putt · that one drops!' : `Practice putt · would finish ${fmtShort(left)} from the hole`;
    }
    emit({ t: 'practice', text, ghost, swing: readout(sw) });
    sendTurn();
  }

  function describeLanding(pid, lie, sim, prevLie) {
    const names = { fairway: 'Fairway', rough: 'In the rough', deep_rough: 'Deep rough!', bunker: 'Bunker', green: 'On the green', fringe: 'On the fringe', woods: 'In the trees', path: 'Cart path', tee: 'Tee', out: 'Off the course' };
    if (lie === 'green' && (prevLie === 'green' || prevLie === 'fringe')) return `${fmtShort(s.round.distanceToPin(pid))} left`;
    return `${names[lie] ?? lie} · ${fmtDist(sim.total)}`;
  }

  function holeDone() {
    s.phase = 'scorecard';
    const r = s.round;
    emit({ t: 'scorecard', last: r.holeIdx >= r.holeNumbers.length - 1, totals: r.totals(), scores: r.scores, holes: r.holeNumbers.map((n) => ({ number: n, par: r.course.hole(n).par })) });
  }

  function next() {
    if (s.phase !== 'scorecard') return;
    const r = s.round;
    if (r.holeIdx >= r.holeNumbers.length - 1) { s.phase = 'menu'; s.round = null; emit({ t: 'menu', prefs: status() }); return; }
    r.nextHole();
    introHole();
  }

  // ---------------- calibration ----------------
  function calibrate() {
    s.cal = { swings: [], back: s.phase === 'aiming' ? 'aiming' : 'menu' };
    s.phase = 'calibrating';
    detector.setOptions({ putter: false, refOmega: 22, leftHanded: prefs.lefty });
    detector.arm();
    emit({ t: 'cal', state: 'swing', n: 1, text: 'Swing 1 of 3 — hold still at address…', speeds: [] });
  }

  function calSample(smp) {
    const ev = detector.feed(smp);
    if (!ev) return;
    const cal = s.cal;
    const n = cal.swings.length + 1;
    const speeds = cal.swings.map((x) => round1(x.speed));
    if (ev.type === 'address') { deps.vibrate?.(15); emit({ t: 'cal', state: 'swing', n, text: `Swing ${n} of 3 — swing when ready`, speeds }); }
    if (ev.type === 'whiff') { detector.arm(); emit({ t: 'cal', state: 'swing', n, text: `Didn't register — hold still, then take swing ${n} again`, speeds }); }
    if (ev.type === 'timeout') { detector.arm(); emit({ t: 'cal', state: 'swing', n, text: `Swing ${n} of 3 — hold still at address`, speeds }); }
    if (ev.type !== 'swing') return;
    const sw = ev.swing;
    const best = Math.max(0, ...cal.swings.map((x) => x.speed));
    if (sw.peakOmega < 10 || sw.peakOmega < best * 0.6) {
      detector.arm();
      return emit({ t: 'cal', state: 'swing', n, text: `That one was too gentle (${sw.peakOmega.toFixed(1)} rad/s) — take swing ${n} again`, speeds });
    }
    cal.swings.push({ speed: sw.peakOmega, face: sw.faceAngle, path: sw.path });
    const top = Math.max(...cal.swings.map((x) => x.speed));
    cal.swings = cal.swings.filter((x) => x.speed >= top * 0.6);
    deps.vibrate?.(40);
    if (cal.swings.length >= 3) {
      prefs.refOmega = round1(median(cal.swings.map((x) => x.speed)));
      prefs.faceBias = round1(median(cal.swings.map((x) => x.face)));
      prefs.pathBias = round1(median(cal.swings.map((x) => x.path)));
      prefs.calVersion = CAL_VERSION;
      save();
      s.phase = cal.back;
      s.cal = null;
      emit({ t: 'cal', state: 'done', text: 'Calibrated!', speeds: [], prefs: status() });
      if (s.phase === 'aiming') sendTurn();
    } else {
      detector.arm();
      emit({ t: 'cal', state: 'swing', n: cal.swings.length + 1, text: `Swing ${cal.swings.length + 1} of 3 — hold still at address…`, speeds: cal.swings.map((x) => round1(x.speed)) });
    }
  }

  // ---------------- commands ----------------
  async function cmd(c) {
    try {
      switch (c.t) {
        case 'init': return courses();
        case 'start': return await start(c);
        case 'introDone': if (s.phase === 'intro') beginTurn(); return;
        case 'aim': if (s.phase === 'aiming') { s.aim = ((s.aim + Number(c.delta || 0)) % 360 + 360) % 360; sendTurn(); } return;
        case 'aimSet': if (s.phase === 'aiming') { s.aim = Number(c.deg) || 0; sendTurn(); } return;
        case 'aimReset': if (s.phase === 'aiming') { s.aim = defaultAim(); sendTurn(); } return;
        case 'club': if (s.phase === 'aiming') { const i = CLUBS.findIndex((x) => x.id === s.clubId); s.clubId = CLUBS[Math.max(0, Math.min(CLUBS.length - 1, i + Math.sign(c.dir || 0)))].id; sendTurn(); } return;
        case 'clubSet': if (s.phase === 'aiming' && CLUB_BY_ID[c.id]) { s.clubId = c.id; sendTurn(); } return;
        case 'shape': if (s.phase === 'aiming' && c.key in NO_SHAPE) { s.shape = { ...s.shape, [c.key]: Math.max(-1, Math.min(1, Math.round(Number(c.v) || 0))) }; sendTurn(); } return;
        case 'ready': return ready(false);
        case 'practice': return ready(true);
        case 'cancel': return cancel();
        case 'simSwing': if (s.phase === 'swinging') swung({ power: Number(c.power ?? 1), peakOmega: Number(c.power ?? 1) * (s.turn?.putting ? 2.2 : prefs.refOmega), faceAngle: Number(c.face ?? 0), path: Number(c.path ?? 0), tempo: 3, strike: 1 }); return;
        case 'shotShown': return shotShown();
        case 'next': return next();
        case 'calibrate': return calibrate();
        case 'settings': Object.assign(prefs.settings, pick(c, ['holes', 'tee', 'conditions', 'level', 'difficulty', 'units'])); if (c.lefty != null) prefs.lefty = !!c.lefty; if (c.name) prefs.name = String(c.name).slice(0, 16); save(); return emit({ t: 'prefs', prefs: status() });
        case 'quit': detector.reset(); s.phase = 'menu'; s.round = null; return emit({ t: 'menu', prefs: status() });
        case 'state': return emit({ t: 'state', phase: s.phase, prefs: status() });
        default: return emit({ t: 'error', text: `unknown command ${c.t}` });
      }
    } catch (e) {
      emit({ t: 'error', text: String(e?.stack ?? e) });
    }
  }

  function fmtDist(m) { return prefs.settings.units === 'm' ? `${Math.round(m)} m` : `${Math.round(m * 1.0936)} yd`; }
  function fmtShort(m) { return prefs.settings.units === 'm' ? `${m.toFixed(1)} m` : m * 3.281 < 30 ? `${Math.round(m * 3.281)} ft` : `${Math.round(m * 1.0936)} yd`; }

  return { cmd, gyro, state: s, prefs, detector };
}

/** Course geometry for the renderer: same model as the physics (sculpted heights, surfaces, trees). */
export function courseGeometry(c) {
  const tf = new Float32Array(c.trees.length * 5);
  c.trees.forEach((t, i) => tf.set([t.x, t.y, t.h, t.w, t.kind], i * 5));
  return {
    id: c.data.id, name: c.data.name,
    terrain: { cols: c.t.cols, rows: c.t.rows, cellSize: c.t.cellSize, minX: c.t.minX, minY: c.t.minY },
    surface: { cols: c.sCols, rows: c.sRows, res: c.res, minX: c.sMinX, minY: c.sMinY },
    holes: c.holes.map((h) => ({ number: h.number, par: h.par, tees: h.tees, pin: h.pin, line: h.line, lengthM: h.lengthM })),
    heights: b64(new Uint8Array(c.heights.buffer, c.heights.byteOffset, c.heights.byteLength)),
    surfaceCodes: b64(c.surface),
    trees: b64(new Uint8Array(tf.buffer)),
  };
}

function b64(bytes) {
  if (typeof Buffer !== 'undefined') return Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength).toString('base64');
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
  return btoa(s);
}
function pick(o, keys) { const r = {}; for (const k of keys) if (o[k] != null) r[k] = o[k]; return r; }
function safe(f) { try { return f(); } catch { return null; } }
function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }
