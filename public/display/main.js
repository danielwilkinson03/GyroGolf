// TV display: hosts the room, renders the course and runs the round.

import { Net } from '/common/net.js';
import { CourseScene } from './scene.js';
import { Course } from '/shared/course.js';
import { Round, headingTo, suggestClub } from '/shared/round.js';
import { CLUBS, CLUB_BY_ID, launchFromSwing } from '/shared/clubs.js';
import { simulateShot, greenDecel } from '/shared/physics.js';
import { clubSpeedFor } from '/shared/swing.js';
import { M_TO_YD } from '/shared/geo.js';

const $ = (id) => document.getElementById(id);
const PLAYER_COLORS = [0xffffff, 0x4fc3ff, 0xff8a3d, 0xd58bff];
const PLAYER_CSS = ['#ffffff', '#4fc3ff', '#ff8a3d', '#d58bff'];
const LEVELS = { pro: 1.0, amateur: 0.86, junior: 0.7 };
const params = new URLSearchParams(location.search);

const state = {
  room: sessionStorage.getItem('gg-room'),
  players: [], // {id, name, connected}
  courses: [],
  settings: { courseId: null, holes: 'all', tee: 0, conditions: 'live', stimp: null, units: 'yd', level: 'amateur' },
  phase: 'lobby',
  course: null,
  round: null,
  conditions: null,
  env: null,
  aim: 0,
  clubId: 'DR',
  busy: false,
};

const scene = new CourseScene($('view'));

// ---------------- networking ----------------
const net = new Net((n) => n.send({ t: 'host', code: state.room }));
net.on('room', async (m) => {
  state.room = m.code;
  sessionStorage.setItem('gg-room', m.code);
  $('room-code').textContent = m.code;
  for (const p of m.players) upsertPlayer(p);
  const info = await fetch(`/api/join-info?room=${m.code}`).then((r) => r.json());
  $('qr').innerHTML = info.svg;
  $('join-url').textContent = info.joinUrl;
  $('insecure-warn').classList.toggle('hidden', info.secure);
  broadcastLobby();
  if (state.round) sendTurn();
});
net.on('player-joined', (m) => {
  upsertPlayer(m.player);
  broadcastLobby();
  if (state.round) {
    // Late joiner or reconnect: re-sync them.
    sendTurn();
  }
});
net.on('player-left', (m) => {
  const p = state.players.find((x) => x.id === m.playerId);
  if (p) p.connected = false;
  renderPlayers();
});

net.on('message', (m) => {
  if (!m.from) return;
  const isHost = m.from === hostId();
  switch (m.t) {
    case 'settings':
      if (isHost && state.phase === 'lobby') { Object.assign(state.settings, sanitizeSettings(m.patch)); broadcastLobby(); }
      break;
    case 'start':
      if (isHost && state.phase === 'lobby') startRound();
      break;
    case 'aim':
      if (isActive(m.from)) { state.aim = (state.aim + clampNum(m.delta, -15, 15) + 360) % 360; updateAim(); sendTurn(); }
      break;
    case 'aim-reset':
      if (isActive(m.from)) { state.aim = defaultAim(); updateAim(); sendTurn(); }
      break;
    case 'club':
      if (isActive(m.from) && CLUB_BY_ID[m.clubId]) { state.clubId = m.clubId; updateAim(); sendTurn(); }
      break;
    case 'swing':
      if (isActive(m.from) && !state.busy) takeShot(m.from, m.swing);
      break;
    case 'next':
      if (state.phase === 'scorecard') continueAfterScorecard();
      else if (state.phase === 'final' && isHost) backToLobby();
      break;
    case 'refresh-courses':
      if (isHost && state.phase === 'lobby') {
        loadCourseList().then(() => {
          if (state.courses.some((c) => c.id === m.select)) state.settings.courseId = m.select;
          broadcastLobby();
        });
      }
      break;
    case 'hello':
      broadcastLobby();
      if (state.round) sendTurn();
      break;
  }
});

function hostId() { return state.players.find((p) => p.connected)?.id ?? state.players[0]?.id; }
function isActive(pid) { return state.round && state.phase === 'aiming' && state.round.currentPlayerId() === pid; }
function clampNum(v, a, b) { v = Number(v) || 0; return Math.max(a, Math.min(b, v)); }

function upsertPlayer(p) {
  const ex = state.players.find((x) => x.id === p.id);
  if (ex) Object.assign(ex, p);
  else state.players.push({ ...p });
  renderPlayers();
}

function sanitizeSettings(p = {}) {
  const out = {};
  if (typeof p.courseId === 'string' && state.courses.some((c) => c.id === p.courseId)) out.courseId = p.courseId;
  if (['all', 'front', 'back'].includes(p.holes)) out.holes = p.holes;
  if ([0, 1].includes(p.tee)) out.tee = p.tee;
  if (['live', 'calm', 'windy', 'wet'].includes(p.conditions)) out.conditions = p.conditions;
  if (p.stimp === null || (p.stimp >= 7 && p.stimp <= 14)) out.stimp = p.stimp;
  if (['yd', 'm'].includes(p.units)) out.units = p.units;
  if (LEVELS[p.level]) out.level = p.level;
  return out;
}

// ---------------- lobby ----------------
async function loadCourseList() {
  state.courses = await fetch('/api/courses').then((r) => r.json());
  if (!state.settings.courseId && state.courses.length) state.settings.courseId = state.courses[0].id;
  renderCourseSummary();
}

function renderPlayers() {
  const ul = $('player-list');
  if (!state.players.length) { ul.innerHTML = '<li class="empty">Waiting for phones…</li>'; return; }
  ul.innerHTML = state.players
    .map((p, i) => `<li class="${p.connected ? '' : 'off'}"><span class="dot" style="background:${PLAYER_CSS[i % 4]}"></span>${esc(p.name)}${p.id === hostId() ? '<span class="badge">HOST</span>' : ''}</li>`)
    .join('');
}

function renderCourseSummary() {
  const c = state.courses.find((x) => x.id === state.settings.courseId);
  if (!c) { $('course-summary').textContent = 'No courses installed — see README to import one.'; return; }
  const s = state.settings;
  $('course-summary').innerHTML = `<b>${esc(c.name)}</b>${c.demo ? '<span class="badge">DEMO</span>' : ''}
    <div class="sub">${esc([c.location, c.country].filter(Boolean).join(', '))}</div>
    <div class="sub">${c.holes} holes · par ${c.par} · ${fmtDist(c.lengthM)}</div>
    <div class="sub">Holes: ${s.holes} · Tees: ${s.tee ? 'forward' : 'back'} · Conditions: ${s.conditions} · Level: ${s.level}</div>`;
}

function broadcastLobby() {
  renderPlayers();
  renderCourseSummary();
  net.send({
    t: 'lobby',
    phase: state.phase,
    hostId: hostId(),
    courses: state.courses,
    settings: state.settings,
    players: state.players.map((p, i) => ({ id: p.id, name: p.name, connected: p.connected, color: PLAYER_CSS[i % 4] })),
  });
}

// ---------------- round ----------------
async function startRound() {
  const meta = state.courses.find((c) => c.id === state.settings.courseId);
  if (!meta || !state.players.length) return;
  state.phase = 'loading';
  net.send({ t: 'phase', phase: 'loading' });
  $('lobby').classList.add('hidden');
  $('loading').classList.remove('hidden');
  $('loading-text').textContent = `Loading ${meta.name}…`;
  await nextFrame();

  const data = await fetch(`/api/courses/${meta.id}`).then((r) => r.json());
  $('loading-text').textContent = 'Building terrain…';
  await nextFrame();
  const course = new Course(data, { greenSpeed: state.settings.stimp ?? undefined });
  state.course = course;
  scene.loadCourse(course);

  $('loading-text').textContent = 'Checking conditions on the course…';
  state.conditions = await getConditions(data.origin);
  state.env = envFromConditions(state.conditions, course);
  scene.setWind(state.env.wind);
  scene.setWeather(state.conditions);

  const nums = course.holes.map((h) => h.number);
  const holes = state.settings.holes === 'front' ? nums.filter((n) => n <= 9) : state.settings.holes === 'back' ? nums.filter((n) => n > 9) : nums;
  state.round = new Round(course, state.players.map((p) => ({ id: p.id, name: p.name })), { holes: holes.length ? holes : nums, teeIndex: state.settings.tee });
  scene.removeBalls();
  state.players.forEach((p, i) => scene.ball(p.id, PLAYER_COLORS[i % 4]));
  $('loading').classList.add('hidden');
  $('hud').classList.remove('hidden');
  $('hud-course').textContent = data.name + (data.attribution ? '' : '');
  await introHole();
}

async function getConditions(origin) {
  const mode = state.settings.conditions;
  if (mode === 'calm') return { live: false, source: 'calm', tempC: 20, humidity: 50, windSpeed: 0, windFromDeg: 0, weatherCode: 0, firmness: 0.6 };
  if (mode === 'windy') return { live: false, source: 'windy', tempC: 12, humidity: 70, windSpeed: 11, windGust: 16, windFromDeg: 250, weatherCode: 2, firmness: 0.7 };
  if (mode === 'wet') return { live: false, source: 'wet', tempC: 10, humidity: 95, windSpeed: 5, windFromDeg: 200, weatherCode: 63, firmness: 0.15 };
  try {
    return await fetch(`/api/conditions?lat=${origin.lat}&lon=${origin.lon}`).then((r) => r.json());
  } catch {
    return { live: false, source: 'default', tempC: 16, humidity: 60, windSpeed: 3, windFromDeg: 240, weatherCode: 1, firmness: 0.6 };
  }
}

function envFromConditions(c, course) {
  const r = (c.windFromDeg * Math.PI) / 180;
  return {
    wind: { x: -c.windSpeed * Math.sin(r), y: -c.windSpeed * Math.cos(r) },
    tempC: c.tempC, humidity: c.humidity, pressureHpa: c.pressureHpa ?? null,
    altitudeM: course.baseAltitude, firmness: c.firmness ?? 0.6, gust: c.windGust ?? c.windSpeed,
  };
}

/** Wind for this shot: the reported mean plus a random gust component. */
function shotEnv() {
  const e = state.env;
  const sp = Math.hypot(e.wind.x, e.wind.y);
  if (sp < 0.1) return e;
  const gust = Math.max(0, (e.gust - sp)) * Math.random() * 0.6;
  const k = (sp + gust * (Math.random() < 0.5 ? 1 : 0.3)) / sp;
  return { ...e, wind: { x: e.wind.x * k, y: e.wind.y * k } };
}

async function introHole() {
  const r = state.round;
  const hole = r.hole;
  state.phase = 'intro';
  scene.setPin(hole.pin[0], hole.pin[1]);
  scene.showGreenGrid(null, 0, false);
  state.gridShown = false;
  for (const p of state.players) scene.setBall(p.id, r.balls[p.id].pos, false);
  for (const p of state.players) scene.clearTrail(p.id);
  updateHudHole();
  const tee = r.teePosition();
  scene.cameraOverview(tee, hole.pin);
  scene.snapCamera();
  const len = Math.hypot(hole.pin[0] - tee[0], hole.pin[1] - tee[1]);
  banner(`Hole ${hole.number}<small>Par ${hole.par} · ${fmtDist(hole.lengthM ?? len)}${hole.handicap ? ` · SI ${hole.handicap}` : ''}</small>`, 3200);
  net.send({ t: 'phase', phase: 'intro', hole: hole.number });
  // Slow flyover along the hole line toward the green.
  const pts = [tee, ...(hole.line ?? []).slice(1, -1), hole.pin];
  for (let i = 1; i < pts.length; i++) {
    scene.cameraOverview(pts[i - 1], pts[i]);
    await sleep(params.has('fast') ? 100 : 1400);
  }
  beginTurn();
}

function defaultAim() {
  const r = state.round;
  const pid = r.currentPlayerId();
  const ball = r.balls[pid];
  const hole = r.hole;
  const d = r.distanceToPin(pid);
  // On tee shots of doglegs, aim at the next corner of the hole line if the pin is out of reach.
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
  const r = state.round;
  const pid = r.currentPlayerId();
  if (!pid) return holeDone();
  state.phase = 'aiming';
  const b = r.balls[pid];
  for (const p of state.players) scene.setBall(p.id, r.balls[p.id].pos, !r.balls[p.id].holed && (!r.balls[p.id].teed || p.id === pid));
  scene.clearTrail(pid);
  state.aim = defaultAim();
  // Caddie suggestion with actual conditions from the actual lie.
  const target = aimTarget();
  const sug = suggestClub(state.course, b.pos, target, state.env, b.lie, LEVELS[state.settings.level]);
  state.clubId = sug.clubId;
  state.suggested = sug.clubId;
  updateAim();
  updateHudPlayer();
  prompt(`${playerName(pid)} — take your stance`);
  sendTurn();
}

function aimTarget() {
  const r = state.round;
  const pid = r.currentPlayerId();
  const b = r.balls[pid];
  const d = r.distanceToPin(pid);
  const h = (state.aim * Math.PI) / 180;
  const reach = Math.min(d, 300);
  return [b.pos[0] + Math.sin(h) * reach, b.pos[1] + Math.cos(h) * reach];
}

function updateAim() {
  const r = state.round;
  const pid = r.currentPlayerId();
  if (!pid) return;
  const b = r.balls[pid];
  const club = CLUB_BY_ID[state.clubId];
  const putting = club.putter;
  // Preview: stock swing with this club (no wind) to show where it carries.
  let previewDist;
  if (putting) previewDist = Math.min(r.distanceToPin(pid), 30);
  else {
    const L = launchFromSwing(club, { clubSpeed: club.clubSpeed * LEVELS[state.settings.level] }, b.lie);
    const sim = simulateShot(b.pos, L, state.aim, state.course, { ...state.env, wind: { x: 0, y: 0 } }, { dt: 0.01 });
    previewDist = sim.carry;
  }
  // Rough swing-length hint: carry scales ~linearly with swing speed for a given club.
  const dist = r.distanceToPin(pid);
  state.powerHint = putting ? null : Math.max(0.3, Math.min(1, dist / Math.max(1, previewDist)));
  scene.showAim(b.pos, state.aim, previewDist, true);
  if (putting !== state.gridShown) {
    scene.showGreenGrid(r.hole.pin, Math.max(12, Math.min(25, r.distanceToPin(pid) + 4)), putting);
    state.gridShown = putting;
  }
  scene.cameraAddress(b.pos, state.aim, putting, r.hole.pin);
  $('hud-club').textContent = club.name + (state.powerHint && state.powerHint < 0.97 ? ` · ${Math.round(state.powerHint * 100)}%` : '');
  updateHudInfo();
}

function sendTurn() {
  const r = state.round;
  if (!r || state.phase !== 'aiming') return;
  const pid = r.currentPlayerId();
  const b = r.balls[pid];
  const pin = r.pinPosition();
  net.send({
    t: 'turn',
    active: pid,
    name: playerName(pid),
    hole: r.hole.number,
    par: r.hole.par,
    stroke: b.strokes + 1,
    lie: b.lie,
    dist: r.distanceToPin(pid),
    elev: pin[2] - b.pos[2],
    clubId: state.clubId,
    suggested: state.suggested,
    units: state.settings.units,
    wind: windRelative(),
    putting: CLUB_BY_ID[state.clubId].putter,
    powerHint: state.powerHint,
  });
}

function windRelative() {
  const e = state.env;
  const sp = Math.hypot(e.wind.x, e.wind.y);
  const towards = (Math.atan2(e.wind.x, e.wind.y) * 180) / Math.PI;
  // Angle relative to the aim line: 0 = helping (behind you), 180 = into your face.
  const rel = ((towards - state.aim) % 360 + 540) % 360 - 180;
  return { speed: sp, rel };
}

async function takeShot(pid, swing) {
  const r = state.round;
  const b = r.balls[pid];
  const club = CLUB_BY_ID[state.clubId];
  state.busy = true;
  state.phase = 'flying';
  prompt(null);
  net.send({ t: 'phase', phase: 'flying', active: pid });
  const clubSpeed = clubSpeedFor(club, swing, LEVELS[state.settings.level]);
  const launch = launchFromSwing(club, { clubSpeed, faceAngle: swing.faceAngle, path: swing.path, strike: swing.strike }, b.lie);
  const hole = r.hole;
  const sim = simulateShot(b.pos, launch, state.aim, state.course, shotEnv(), { hole: { x: hole.pin[0], y: hole.pin[1] }, seed: Math.floor(Math.random() * 1e9) });
  scene.showAim(null, 0, 0, false);
  scene.showGreenGrid(null, 0, false);
  state.gridShown = false;
  scene.clearTrail(pid);
  showShotStats(clubSpeed, launch, null);
  const speed = club.putter ? 1 : 1.0;
  await scene.playShot(pid, sim.path, { speed });
  const prevLie = b.lie;
  const out = r.applyShot(pid, sim);
  showShotStats(clubSpeed, launch, sim);
  const msg = out.message || describeLanding(pid, out.lie, sim, prevLie);
  banner(msg, 2600);
  net.send({ t: 'shot', player: pid, message: msg, carry: sim.carry, total: sim.total, ballSpeed: launch.speed, clubSpeed, units: state.settings.units, holed: out.holed });
  if (sim.result === 'water' || sim.result === 'out') scene.setBall(pid, r.balls[pid].pos);
  if (out.holed) scene.setBall(pid, r.balls[pid].pos, false);
  await sleep(params.has('fast') ? 200 : 2800);
  state.busy = false;
  $('shot-stats').classList.add('hidden');
  if (r.holeComplete()) holeDone();
  else beginTurn();
}

function describeLanding(pid, lie, sim, prevLie) {
  const names = { fairway: 'Fairway', rough: 'In the rough', deep_rough: 'Deep rough!', bunker: 'Bunker', green: 'On the green', fringe: 'On the fringe', woods: 'In the trees', path: 'Cart path', tee: 'Tee', out: 'Off the course' };
  if (lie === 'green' && (prevLie === 'green' || prevLie === 'fringe')) return `${fmtShort(state.round.distanceToPin(pid))} left`;
  return `${names[lie] ?? lie} · ${fmtDist(sim.total)}`;
}

function holeDone() {
  state.phase = 'scorecard';
  renderScorecard();
  $('scorecard').classList.remove('hidden');
  const last = state.round.holeIdx >= state.round.holeNumbers.length - 1;
  $('sc-hint').textContent = last ? 'Round complete! Host: tap Continue on your phone.' : 'Tap Continue on any phone for the next hole.';
  net.send({ t: 'phase', phase: 'scorecard', totals: state.round.totals(), last });
}

function continueAfterScorecard() {
  const r = state.round;
  r.nextHole();
  if (r.finished) {
    state.phase = 'final';
    $('sc-title').textContent = 'Final scores';
    renderScorecard();
    const best = [...r.totals()].sort((a, b) => a.strokes - b.strokes)[0];
    $('sc-hint').textContent = `${best.name} wins! Host: Continue to return to the lobby.`;
    net.send({ t: 'phase', phase: 'final', totals: r.totals() });
    return;
  }
  $('scorecard').classList.add('hidden');
  introHole();
}

function backToLobby() {
  state.round = null;
  state.phase = 'lobby';
  $('scorecard').classList.add('hidden');
  $('hud').classList.add('hidden');
  $('lobby').classList.remove('hidden');
  $('sc-title').textContent = 'Scorecard';
  broadcastLobby();
}

function renderScorecard() {
  const r = state.round;
  const nums = r.holeNumbers;
  const holes = nums.map((n) => r.course.hole(n));
  let html = '<tr><th>Hole</th>' + nums.map((n) => `<th>${n}</th>`).join('') + '<th>Tot</th><th>±</th></tr>';
  html += '<tr class="par"><td class="name">Par</td>' + holes.map((h) => `<td>${h.par}</td>`).join('') + `<td>${holes.reduce((s, h) => s + h.par, 0)}</td><td></td></tr>`;
  const totals = r.totals();
  for (const p of r.players) {
    const s = r.scores[p.id];
    const t = totals.find((x) => x.id === p.id);
    html += `<tr><td class="name">${esc(p.name)}</td>` + holes.map((h) => {
      const v = s[h.number];
      if (v == null) return '<td></td>';
      const d = v - h.par;
      return `<td class="${d <= -2 ? 'eagle' : d === -1 ? 'birdie' : d >= 1 ? 'bogey' : ''}">${v}</td>`;
    }).join('') + `<td><b>${t.strokes}</b></td><td>${fmtToPar(t.toPar)}</td></tr>`;
  }
  $('sc-table').innerHTML = html;
}

// ---------------- HUD ----------------
function updateHudHole() {
  const h = state.round.hole;
  $('hud-hole').textContent = h.number;
  $('hud-par').textContent = `Par ${h.par}`;
  $('hud-length').textContent = fmtDist(h.lengthM);
  const c = state.conditions;
  const sp = c.windSpeed;
  $('hud-wind').textContent = state.settings.units === 'yd' ? `${Math.round(sp * 2.237)} mph` : `${Math.round(sp * 3.6)} km/h`;
  $('hud-weather').textContent = `${Math.round(c.tempC)}°C · ${firmLabel(c.firmness)} · ${c.live ? 'live' : c.source}`;
}

function updateHudPlayer() {
  const r = state.round;
  const pid = r.currentPlayerId();
  const i = state.players.findIndex((p) => p.id === pid);
  $('hud-player').textContent = playerName(pid);
  $('hud-dot').style.background = PLAYER_CSS[i % 4];
  $('hud-stroke').textContent = r.balls[pid].strokes + 1;
  const t = r.totals().find((x) => x.id === pid);
  $('hud-topar').textContent = fmtToPar(t.toPar);
}

function updateHudInfo() {
  const r = state.round;
  const pid = r.currentPlayerId();
  const b = r.balls[pid];
  const pin = r.pinPosition();
  $('hud-dist').textContent = fmtDist(r.distanceToPin(pid));
  $('hud-lie').textContent = lieName(b.lie);
  const elev = pin[2] - b.pos[2];
  $('hud-elev').textContent = `${elev >= 0 ? '+' : ''}${state.settings.units === 'yd' ? Math.round(elev * 3.281) + ' ft' : elev.toFixed(1) + ' m'}`;
  const w = windRelative();
  // Arrow points the way the wind blows relative to the view (up = away from camera = helping).
  $('hud-wind-arrow').setAttribute('transform', `rotate(${w.rel})`);
}

function showShotStats(clubSpeed, launch, sim) {
  const el = $('shot-stats');
  const mph = (v) => `${Math.round(v * 2.237)} mph`;
  const cells = [
    ['Club speed', mph(clubSpeed)],
    ['Ball speed', mph(launch.speed)],
    ['Launch', `${launch.launchDeg.toFixed(1)}°`],
    ['Spin', `${Math.round(launch.spinRpm)} rpm`],
    ['Carry', sim ? fmtDist(sim.carry) : '…'],
    ['Total', sim ? fmtDist(sim.total) : '…'],
  ];
  el.innerHTML = cells.map(([k, v]) => `<div><span>${k}</span><b>${v}</b></div>`).join('');
  el.classList.remove('hidden');
}

let bannerTimer;
function banner(html, ms) {
  const el = $('banner');
  el.innerHTML = html;
  el.classList.remove('hidden');
  el.style.animation = 'none'; void el.offsetWidth; el.style.animation = '';
  clearTimeout(bannerTimer);
  bannerTimer = setTimeout(() => el.classList.add('hidden'), ms);
}

function prompt(text) {
  const el = $('prompt');
  if (!text) return el.classList.add('hidden');
  el.textContent = text;
  el.classList.remove('hidden');
}

// ---------------- formatting ----------------
function fmtDist(m) {
  if (m == null) return '–';
  return state.settings.units === 'yd' ? `${Math.round(m * M_TO_YD)} yd` : `${Math.round(m)} m`;
}
function fmtShort(m) {
  return state.settings.units === 'yd' ? `${Math.round(m * 3.281)} ft` : `${m.toFixed(1)} m`;
}
function fmtToPar(v) { return v === 0 ? 'E' : v > 0 ? `+${v}` : `${v}`; }
function lieName(l) { return ({ tee: 'Tee', fairway: 'Fairway', rough: 'Rough', deep_rough: 'Deep rough', bunker: 'Bunker', green: 'Green', fringe: 'Fringe', woods: 'Trees', path: 'Path', out: 'Out' })[l] ?? l; }
function firmLabel(f) { return f > 0.7 ? 'firm & fast' : f > 0.45 ? 'medium' : f > 0.25 ? 'soft' : 'soggy'; }
function playerName(pid) { return state.players.find((p) => p.id === pid)?.name ?? 'Player'; }
function esc(s) { return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]); }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const nextFrame = () => new Promise((r) => requestAnimationFrame(() => setTimeout(r, 0)));

// ---------------- local test mode ----------------
// /display/?local — play on the TV/laptop alone with the keyboard (handy for testing without a phone):
//   ←/→ aim, ↑/↓ change club, hold Space for power and release to swing, Enter to continue.
if (params.has('local')) {
  const me = { id: 'local', name: 'You', connected: true };
  upsertPlayer(me);
  let powerStart = null;
  window.addEventListener('keydown', (e) => {
    if (state.phase === 'lobby' && e.key === 'Enter') return startRound();
    if (state.phase === 'scorecard' && e.key === 'Enter') return continueAfterScorecard();
    if (state.phase === 'final' && e.key === 'Enter') return backToLobby();
    if (!isActive('local')) return;
    if (e.key === 'ArrowLeft') { state.aim -= e.shiftKey ? 0.25 : 1; updateAim(); }
    if (e.key === 'ArrowRight') { state.aim += e.shiftKey ? 0.25 : 1; updateAim(); }
    if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
      const i = CLUBS.findIndex((c) => c.id === state.clubId);
      const j = Math.max(0, Math.min(CLUBS.length - 1, i + (e.key === 'ArrowDown' ? 1 : -1)));
      state.clubId = CLUBS[j].id; updateAim();
    }
    if (e.key === ' ' && powerStart == null) { powerStart = performance.now(); prompt('Release Space to swing…'); }
  });
  window.addEventListener('keyup', (e) => {
    if (e.key !== ' ' || powerStart == null || !isActive('local')) return;
    const held = (performance.now() - powerStart) / 1000;
    powerStart = null;
    // Hold ~1 s for a full swing; a little random face/path like a real swing.
    const power = Math.min(1.1, held / 1.0);
    const putter = CLUB_BY_ID[state.clubId].putter;
    const dist = state.round.distanceToPin('local');
    const swing = putter
      ? { peakOmega: Math.sqrt(2 * greenDecel(state.course.greenSpeed) * dist * held) / 1.5 / 0.9, power: held, faceAngle: (Math.random() - 0.5) * 1.5, path: 0, strike: 1 }
      : { power, faceAngle: (Math.random() - 0.5) * 6, path: (Math.random() - 0.5) * 6, strike: 0.85 + Math.random() * 0.15 };
    takeShot('local', swing);
  });
  window.__gg = state; // for automated tests
}

loadCourseList().then(() => {
  broadcastLobby();
  if (params.has('autostart')) startRound();
});
