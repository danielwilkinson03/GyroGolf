// TV display: hosts the room, renders the course and runs the round.

import { platform } from './platform.js';
import { CourseScene, QUALITY } from './scene.js';
import { Minimap } from './minimap.js';
import { PowerMeter } from './meter.js';
import { Course } from '/shared/course.js';
import { Round, headingTo, suggestClub } from '/shared/round.js';
import { CLUBS, CLUB_BY_ID, launchFromSwing } from '/shared/clubs.js';
import { simulateShot } from '/shared/physics.js';
import { clubSpeedFor } from '/shared/swing.js';
import { M_TO_YD } from '/shared/geo.js';
import { importCourse, searchCourses, slugify } from '/shared/importer.js';
import { initRemoteNav } from './remote.js';
import { applyDifficulty, difficulty, DIFFICULTY } from '/shared/difficulty.js';

const $ = (id) => document.getElementById(id);
const PLAYER_COLORS = [0xffffff, 0x4fc3ff, 0xff8a3d, 0xd58bff];
const PLAYER_CSS = ['#ffffff', '#4fc3ff', '#ff8a3d', '#d58bff'];
const LEVELS = { pro: 1.0, amateur: 0.86, junior: 0.7 };
const params = new URLSearchParams(location.search);

const store = {
  get(k) { try { return localStorage.getItem(k); } catch { return null; } },
  set(k, v) { try { localStorage.setItem(k, v); } catch { /* storage unavailable */ } },
};

const state = {
  // Kept across restarts so phones reconnect to the same room code.
  room: store.get('gg-room'),
  players: [], // {id, name, connected}
  courses: [],
  settings: { courseId: null, holes: 'all', tee: 0, conditions: 'live', stimp: null, units: 'yd', level: 'amateur', quality: store.get('gg-quality') || 'auto', difficulty: store.get('gg-difficulty') || 'normal' },
  phase: 'lobby',
  course: null,
  round: null,
  conditions: null,
  env: null,
  aim: 0,
  clubId: 'DR',
  busy: false,
};

// ---- graphics tier: the TV decides the most it can sustain; settings are a preference within that.
const TIERS = ['low', 'medium', 'high', 'ultra'];
function deviceTierCap() {
  const learned = store.get('gg-tier-cap');
  if (TIERS.includes(learned)) return learned;
  if (platform.tierCap) return platform.tierCap; // phone host: flagship GPU, streamed to the TV
  const ramMb = platform.deviceInfo?.().totalRamMb ?? (navigator.deviceMemory ? navigator.deviceMemory * 1024 : 8192);
  if (!platform.lowPower) return 'high';
  return ramMb < 3000 ? 'low' : ramMb < 5000 ? 'medium' : 'high';
}
state.tierCap = deviceTierCap();
/** Preference ('auto' | tier) -> tier actually used on this device. */
function effectiveTier(pref) {
  const cap = TIERS.indexOf(state.tierCap);
  if (pref === 'auto' || !TIERS.includes(pref)) return state.tierCap;
  return TIERS[Math.min(cap, TIERS.indexOf(pref))];
}
const scene = new CourseScene($('view'), { tv: platform.lowPower || params.has('lowpower'), antialias: platform.antialias, quality: params.get('quality') || effectiveTier(state.settings.quality) });

// Phone host: the phone renders for 1–2 hours, so follow its thermal state (Android thermal API):
// moderate -> 30 fps; severe or worse -> 30 fps at a lower resolution. Back up when it cools.
// A phone host streams at 30 fps, so it renders at 30 (half the heat, and the encoder never sees
// more frames than the Wi-Fi link carries).
const baseFps = platform.phoneHost ? 30 : 60;
if (platform.phoneHost) scene.setBudget({ fpsCap: 30 });
platform.onThermal?.((status) => {
  state.thermal = status;
  if (status >= 3) scene.setBudget({ fpsCap: 30, maxScale: 0.75 });
  else if (status >= 2) scene.setBudget({ fpsCap: 30, maxScale: 1 });
  else scene.setBudget({ fpsCap: baseFps, maxScale: 1 });
  if (status >= 2) banner(`<small>Phone is ${status >= 3 ? 'hot' : 'warm'} — graphics eased to keep it cool</small>`, 3000);
});
{ const t = platform.deviceInfo?.().thermal; if (t >= 2) window.__ggNative?.onThermal?.(t); }

// Latency test: a big millisecond clock on the TV picture (the host phone shows the same clock);
// a photo of both screens together gives the glass-to-glass delay.
let latencyTimer = null;
platform.onLatencyTest?.((on) => {
  let el = $('latency-clock');
  if (!el) { el = document.createElement('div'); el.id = 'latency-clock'; el.className = 'latency-clock'; document.body.appendChild(el); }
  clearInterval(latencyTimer);
  el.classList.toggle('hidden', !on);
  scene.wake?.();
  if (on) latencyTimer = setInterval(() => { el.textContent = String(Date.now() % 100000).padStart(5, '0'); scene.wake?.(); }, 1);
});

// TV app: tell players they can also run the game on their phone, with this TV as the screen.
{
  const info = platform.deviceInfo?.() ?? {};
  if (info.role === 'tv' && info.screenIp && info.screenIp !== '0.0.0.0') {
    $('lobby-hint').innerHTML = `<b>Best graphics:</b> in the phone app tap <b>Play on TV — phone renders</b> and pick this TV (${info.screenIp}). Or play here: the first phone to join is the host. Back exits.`;
  }
}
// If a tier can't hold its frame rate even at the lowest resolution, lower the cap for next time.
scene.onStruggle = () => {
  const i = TIERS.indexOf(scene.effectiveQuality);
  if (i <= 0 || params.get('quality')) return;
  state.tierCap = TIERS[i - 1];
  store.set('gg-tier-cap', state.tierCap);
  banner(`<small>Graphics will use ${state.tierCap} from the next hole load for smoother play</small>`, 3500);
};
// On a phone host nobody can press the TV-picture lobby buttons: settings live on the host phone.
if (platform.phoneHost) document.body.classList.add('phone-host');
const minimap = new Minimap($('minimap'));
const meter = new PowerMeter($('meter'));
window.__ggPerf = scene.perf; // frame stats for debugging (read via chrome://inspect)
window.__ggState = state;
if (params.has('perf')) $('perf').classList.remove('hidden');
// Perf stats to logcat (tag GyroGolfPerf) every 5 s during a round: adb logcat -s GyroGolfPerf
setInterval(() => {
  if (!state.round || !platform.logPerf) return;
  const p = scene.perf;
  platform.logPerf({ fps: p.fps, p50: p.p50, p95: p.p95, cpuMs: p.cpuMs, tier: p.quality, cap: state.tierCap, scale: p.scale, missedPct: p.missed, fpsCap: scene.fpsCap, thermal: state.thermal, calls: p.drawCalls, tris: p.triangles, jsHeapMb: performance.memory ? Math.round(performance.memory.usedJSHeapSize / 1048576) : null, hole: state.round.hole.number });
}, 5000);
{
  setInterval(() => { const p = scene.perf; $('perf').textContent = `${p.fps} fps · p50 ${p.p50} · p95 ${p.p95} ms · cpu ${p.cpuMs} ms · ${p.quality} · scale ${p.scale} · ${p.drawCalls} calls`; }, 1000);
}

// ---------------- networking ----------------
const net = platform.createNet((n) => n.send({ t: 'host', code: state.room }));
net.on('room', async (m) => {
  state.room = m.code;
  store.set('gg-room', m.code);
  $('room-code').textContent = m.code;
  for (const p of m.players) upsertPlayer(p);
  const info = await platform.joinInfo(m.code);
  $('qr').innerHTML = info.svg;
  $('join-lines').innerHTML = info.lines.map(([a, b]) => `<div>${esc(a)}</div>${b ? `<div class="join-url">${esc(b)}</div>` : ''}`).join('');
  $('insecure-warn').textContent = info.warn ?? '';
  $('insecure-warn').classList.toggle('hidden', !info.warn);
  broadcastLobby();
  if (state.round) sendTurn();
});
net.on('player-joined', (m) => {
  upsertPlayer(m.player);
  const r = state.round;
  if (r && r.addPlayer({ id: m.player.id, name: m.player.name })) {
    // Late joiner: plays from the tee of the current hole.
    const i = state.players.findIndex((p) => p.id === m.player.id);
    scene.ball(m.player.id, PLAYER_COLORS[i % 4]);
    scene.setBall(m.player.id, r.balls[m.player.id].pos, false);
    banner(`${esc(m.player.name)} joins from the tee`, 2000);
    saveRound();
  }
  broadcastLobby();
  if (state.round) {
    // Late joiner or reconnect: re-sync them.
    sendTurn();
  }
});
net.on('player-left', (m) => {
  const p = state.players.find((x) => x.id === m.playerId);
  if (!p) return;
  // In the lobby a phone that leaves is simply gone (it can rejoin); mid-round we keep its ball.
  if (state.phase === 'lobby') state.players = state.players.filter((x) => x.id !== m.playerId);
  else p.connected = false;
  broadcastLobby();
  if (state.round && isActiveId(m.playerId)) prompt(`${p.name}'s phone disconnected — waiting (Back → Remove disconnected players)`);
});

net.on('message', (m) => {
  if (!m.from) return;
  const isHost = m.from === hostId();
  switch (m.t) {
    case 'settings':
      if (isHost && state.phase === 'lobby') applySettings(sanitizeSettings(m.patch));
      break;
    case 'start':
      if (isHost && state.phase === 'lobby') startRound();
      break;
    case 'resume':
      if (isHost && state.phase === 'lobby') resumeRound();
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
    case 'practice':
      if (isActive(m.from) && !state.busy) practiceShot(m.from, m.swing);
      break;
    case 'shape':
      if (isActive(m.from)) { state.shape = sanitizeShape(m.shape); updateAim(); sendTurn(); }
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
    case 'search':
      if (isHost && state.phase === 'lobby') runSearch(m.q, m.from);
      break;
    case 'import':
      if (isHost && state.phase === 'lobby') runImport(m, m.from);
      break;
    case 'delete-course':
      if (isHost && state.phase === 'lobby') deleteCourse(m.courseId);
      break;
    case 'swing-progress':
      if (isActive(m.from)) meter.show(m.phase, clampNum(m.value, 0, 3), clampNum(m.target, 0, 3), CLUB_BY_ID[state.clubId].putter);
      break;
    case 'quit-round':
      if (isHost && (state.round || state.phase === 'loading')) { closeOverlay(); backToLobby(); }
      break;
    case 'restart-round':
      if (isHost && state.round && !state.busy) restartRound();
      break;
    case 'clear-players':
      if (isHost) clearPlayers();
      break;
    case 'remove-disconnected':
      if (isHost) removeDisconnected();
      break;
    case 'hello':
      broadcastLobby();
      if (state.round) sendTurn();
      break;
  }
});

// The host is the first connected phone; with none connected there is no host.
function hostId() { return state.players.find((p) => p.connected && p.id !== 'local')?.id ?? null; }
function isActive(pid) { return state.round && state.phase === 'aiming' && state.round.currentPlayerId() === pid; }
function isActiveId(pid) { return state.round && state.round.currentPlayerId() === pid; }
function clampNum(v, a, b) { v = Number(v) || 0; return Math.max(a, Math.min(b, v)); }
const NO_SHAPE = { curve: 0, height: 0, spin: 0 };
function sanitizeShape(sh = {}) {
  return { curve: clampNum(sh.curve, -1, 1), height: clampNum(sh.height, -1, 1), spin: clampNum(sh.spin, -1, 1) };
}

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
  if (p.quality === 'auto' || QUALITY[p.quality]) out.quality = p.quality;
  if (DIFFICULTY[p.difficulty]) out.difficulty = p.difficulty;
  return out;
}

function applySettings(patch) {
  Object.assign(state.settings, patch);
  if (patch.quality) { store.set('gg-quality', patch.quality); scene.applyQuality(effectiveTier(patch.quality)); }
  if (patch.difficulty) store.set('gg-difficulty', patch.difficulty);
  broadcastLobby();
}

// ---------------- players ----------------
function clearPlayers() {
  if (state.round) backToLobby();
  net.send({ t: 'remove-players', reason: 'The TV cleared the players. Scan the QR code to join again.' });
  disableLocalPlay();
  state.players = [];
  broadcastLobby();
}

function removeDisconnected() {
  const gone = state.players.filter((p) => !p.connected && p.id !== 'local');
  for (const p of gone) {
    if (state.round && !state.round.removePlayer(p.id)) continue;
    state.players = state.players.filter((x) => x.id !== p.id);
    scene.setBall(p.id, [0, 0, 0], false);
  }
  net.send({ t: 'remove-players', ids: gone.map((p) => p.id) });
  saveRound();
  broadcastLobby();
  if (state.round && state.phase === 'aiming' && !state.busy) beginTurn();
}

// ---------------- lobby ----------------
// Phone host: courses copied over from the TV's library appear in the lobby.
platform.onCoursesChanged?.(async () => { await loadCourseList(); if (state.phase === 'lobby') broadcastLobby(); });

async function loadCourseList() {
  state.courses = await platform.listCourses();
  if (state.settings.courseId && !state.courses.some((c) => c.id === state.settings.courseId)) state.settings.courseId = null;
  if (!state.settings.courseId && state.courses.length) state.settings.courseId = state.courses[0].id;
  renderCourseSummary();
}

function renderPlayers() {
  const ul = $('player-list');
  if (!state.players.length) { ul.innerHTML = '<li class="empty">Waiting for phones…</li>'; return; }
  const host = hostId();
  ul.innerHTML = state.players
    .map((p, i) => `<li class="${p.connected ? '' : 'off'}"><span class="dot" style="background:${PLAYER_CSS[i % 4]}"></span>${esc(p.name)}${p.id === host ? '<span class="badge">HOST</span>' : ''}${p.connected ? '' : ' <small>(disconnected)</small>'}</li>`)
    .join('');
}

function renderCourseSummary() {
  const c = state.courses.find((x) => x.id === state.settings.courseId);
  renderCourseList();
  if (!c) { $('course-summary').textContent = 'No courses installed — use Add course to import one.'; return; }
  const s = state.settings;
  $('course-summary').innerHTML = `<b>${esc(c.name)}</b>${c.demo ? '<span class="badge">DEMO</span>' : ''}
    <div class="sub">${esc([c.location, c.country].filter(Boolean).join(', '))}</div>
    <div class="sub">${c.holes} holes · par ${c.par} · ${fmtDist(c.lengthM)}</div>
    <div class="sub">Holes: ${s.holes} · Tees: ${s.tee ? 'forward' : 'back'} · Conditions: ${s.conditions} · Level: ${s.level} · Difficulty: ${difficulty(s.difficulty).label}</div>`;
  $('btn-difficulty').textContent = `Difficulty: ${difficulty(s.difficulty).label}`;
  const sv = state.phase === 'lobby' ? savedRound() : null;
  $('btn-resume-round').classList.toggle('hidden', !sv);
  if (sv) $('btn-resume-round').textContent = `Resume round · hole ${sv.round.holeNumbers[sv.round.holeIdx]}`;
  const used = effectiveTier(s.quality);
  const capped = s.quality !== 'auto' && used !== s.quality;
  $('btn-quality').textContent = `Graphics: ${s.quality === 'auto' ? `Auto (${used})` : s.quality[0].toUpperCase() + s.quality.slice(1)}${capped ? ` → ${used} (TV max)` : ''}`;
}

function broadcastLobby() {
  renderPlayers();
  renderCourseSummary();
  net.send({
    t: 'lobby',
    phase: state.phase,
    hostId: hostId(),
    courses: state.courses,
    canDelete: platform.canDelete,
    settings: state.settings,
    players: state.players.map((p, i) => ({ id: p.id, name: p.name, connected: p.connected, color: PLAYER_CSS[i % 4] })),
    inRound: !!state.round,
    canResume: state.phase === 'lobby' && !!savedRound(),
    tierCap: state.tierCap,
  });
}

// ---------------- round ----------------
let startToken = 0;

/** Load + build the course and fetch conditions. Returns false if cancelled (Back / quit). */
const DEFAULT_CONDITIONS = { live: false, source: 'default', tempC: 16, humidity: 60, windSpeed: 3, windFromDeg: 240, weatherCode: 1, firmness: 0.6 };
async function prepareCourse(meta) {
  const token = ++startToken; // a quit while loading cancels this start
  const T0 = performance.now(), times = {};
  let lap = T0;
  const mark = (k) => { const n = performance.now(); times[k] = Math.round(n - lap); lap = n; };
  state.phase = 'loading';
  net.send({ t: 'phase', phase: 'loading' });
  scene.paused = false;
  $('lobby').classList.add('hidden');
  $('loading').classList.remove('hidden');
  $('loading-text').textContent = `Loading ${meta.name}…`;
  await nextFrame();
  // Weather in parallel with building the course (it used to wait until the end).
  const weatherP = Promise.race([getConditions(meta.origin ?? { lat: 0, lon: 0 }), new Promise((r) => setTimeout(() => r(null), 5000))]);
  const reuse = state.course?.data?.id === meta.id && state.courseStimp === state.settings.stimp && state.builtQuality === scene.effectiveQuality;
  const data = reuse ? null : await platform.loadCourse(meta.id);
  mark('fetchParse');
  if (token !== startToken) return false;
  if (data) {
    // Building the course is the slow part on a TV; reuse it when replaying the same course.
    $('loading-text').textContent = 'Shaping the terrain…';
    await nextFrame();
    state.course = new Course(data, { greenSpeed: state.settings.stimp ?? undefined });
    state.courseStimp = state.settings.stimp;
    mark('courseModel');
    if (token !== startToken) return false;
    const cached = await scene.prefetchSurface(state.course); // painted ground from an earlier load
    mark('textureCache');
    $('loading-text').textContent = cached ? 'Building the course…' : 'Painting the course (first time only)…';
    await nextFrame();
    scene.loadCourse(state.course);
    Object.assign(times, scene.loadTimes ?? {});
    mark('scene');
    state.builtQuality = scene.effectiveQuality;
    if (token !== startToken) return false;
    // Compile shaders and upload textures now, behind the loading screen. Before, this happened on
    // the first frame of the hole: 9–11 s on the TV that the load log didn't count.
    $('loading-text').textContent = 'Preparing graphics…';
    await nextFrame();
    await scene.warmup();
    mark('gpuWarmup');
  }
  $('loading-text').textContent = 'Checking conditions on the course…';
  // Never block on the weather: wait at most a moment past the build, then play with typical
  // conditions and swap the live ones in when they arrive (before the first shot is taken).
  const late = await Promise.race([weatherP, new Promise((r) => setTimeout(() => r(null), 800))]);
  state.conditions = late ?? DEFAULT_CONDITIONS;
  mark('weather');
  if (!late) {
    const courseId = meta.id;
    getConditions(meta.origin ?? state.course.data.origin).then((c) => {
      if (!c || state.course?.data?.id !== courseId || state.busy || startToken !== token) return;
      if (state.round && Object.values(state.round.balls).some((b) => b.strokes > 0)) return; // keep a hole consistent
      state.conditions = c;
      state.env = envFromConditions(c, state.course);
      scene.setWind(state.env.wind);
      scene.setWeather(c);
      if (state.round && !state.round.finished) { updateHudHole(); updateHudInfo(); }
      platform.logPerf?.({ lateWeather: true, course: courseId });
    }).catch(() => {});
  }
  times.total = Math.round(performance.now() - T0);
  console.log('[load]', JSON.stringify(times));
  platform.logPerf?.({ load: times, course: meta.id, tier: scene.effectiveQuality });
  if (token !== startToken) return false;
  state.env = envFromConditions(state.conditions, state.course);
  scene.setWind(state.env.wind);
  scene.setWeather(state.conditions);
  return true;
}

function enterRound() {
  state.practiceGhosts = new Set();
  scene.removeBalls();
  state.players.forEach((p, i) => scene.ball(p.id, PLAYER_COLORS[i % 4]));
  broadcastLobby(); // phones learn a round is on (host menu)
  $('loading').classList.add('hidden');
  $('hud').classList.remove('hidden');
  $('hud-course').textContent = state.course.data.name;
  saveRound();
}

async function startRound() {
  const meta = state.courses.find((c) => c.id === state.settings.courseId);
  if (!meta || !state.players.length) return;
  if (!(await prepareCourse(meta))) return;
  const course = state.course;
  const nums = course.holes.map((h) => h.number);
  const holes = state.settings.holes === 'front' ? nums.filter((n) => n <= 9) : state.settings.holes === 'back' ? nums.filter((n) => n > 9) : nums;
  state.round = new Round(course, state.players.map((p) => ({ id: p.id, name: p.name })), { holes: holes.length ? holes : nums, teeIndex: state.settings.tee });
  enterRound();
  await introHole();
}

// ---------------- saving / resuming a round ----------------
function saveRound() {
  if (!state.round) return;
  store.set('gg-round', JSON.stringify({
    savedAt: Date.now(), courseId: state.course.data.id, settings: state.settings, local: localPlay,
    players: state.round.players.map((p) => ({ id: p.id, name: p.name })), round: state.round.toJSON(),
  }));
}
function clearSavedRound() { store.set('gg-round', ''); }
function savedRound() {
  try {
    const sv = JSON.parse(store.get('gg-round') || 'null');
    if (!sv || Date.now() - sv.savedAt > 24 * 3600e3 || !state.courses.some((c) => c.id === sv.courseId)) return null;
    return sv;
  } catch { return null; }
}

async function resumeRound() {
  const sv = savedRound();
  if (!sv || state.phase !== 'lobby') return;
  Object.assign(state.settings, sv.settings, { courseId: sv.courseId, quality: state.settings.quality });
  if (sv.local) enableLocalPlay();
  // Saved players who haven't reconnected yet stay in the round (shown as disconnected).
  for (const p of sv.players) if (!state.players.some((x) => x.id === p.id)) state.players.push({ ...p, connected: p.id === 'local' });
  const meta = state.courses.find((c) => c.id === sv.courseId);
  if (!(await prepareCourse(meta))) return;
  state.round = Round.fromJSON(state.course, sv.round);
  // Anyone connected now who wasn't in it joins from the tee.
  for (const p of state.players) if (!state.round.players.some((x) => x.id === p.id)) state.round.addPlayer({ id: p.id, name: p.name });
  enterRound();
  await introHole();
}

async function getConditions(origin) {
  const mode = state.settings.conditions;
  if (mode === 'calm') return { live: false, source: 'calm', tempC: 20, humidity: 50, windSpeed: 0, windFromDeg: 0, weatherCode: 0, firmness: 0.6 };
  if (mode === 'windy') return { live: false, source: 'windy', tempC: 12, humidity: 70, windSpeed: 11, windGust: 16, windFromDeg: 250, weatherCode: 2, firmness: 0.7 };
  if (mode === 'wet') return { live: false, source: 'wet', tempC: 10, humidity: 95, windSpeed: 5, windFromDeg: 200, weatherCode: 63, firmness: 0.15 };
  try {
    return await platform.getConditions(origin.lat, origin.lon);
  } catch {
    return { live: false, source: 'default', tempC: 16, humidity: 60, windSpeed: 3, windFromDeg: 240, weatherCode: 1, firmness: 0.6 };
  }
}

function envFromConditions(c, course) {
  const r = (c.windFromDeg * Math.PI) / 180;
  const k = difficulty(state.settings.difficulty).wind; // Easy plays in a softer version of today's wind
  return {
    wind: { x: -c.windSpeed * k * Math.sin(r), y: -c.windSpeed * k * Math.cos(r) },
    tempC: c.tempC, humidity: c.humidity, pressureHpa: c.pressureHpa ?? null,
    altitudeM: course.baseAltitude, firmness: c.firmness ?? 0.6, gust: (c.windGust ?? c.windSpeed) * k,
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
  minimap.setHole(state.course, hole, r.teePosition());
  scene.focus(r.teePosition()[0], r.teePosition()[1]);
  updateMinimap();
  meter.hide();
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
  scene.showGhost(null);
  scene.focus(b.pos[0], b.pos[1]); // 3D trees, grass clumps and shadows around this ball
  state.shape = { ...NO_SHAPE };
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
  let previewPath = null;
  if (putting) previewDist = Math.min(r.distanceToPin(pid), 30);
  else {
    // Predicted flight of a stock swing with this club and shape (no wind), drawn as the aim line.
    const L = launchFromSwing(club, { clubSpeed: club.clubSpeed * LEVELS[state.settings.level], shape: state.shape }, b.lie);
    const sim = simulateShot(b.pos, L, state.aim, state.course, { ...state.env, wind: { x: 0, y: 0 } }, { dt: 0.01, noTrees: true });
    previewDist = sim.carry;
    // The flight only (to the first touchdown) — a physical prediction, not a path that follows the
    // ground or the fairway after landing.
    const landT = sim.landingT ?? Infinity;
    previewPath = sim.path.filter((p) => p[3] <= landT).map((p) => [p[0], p[1]]);
    if (sim.landing) previewPath.push([sim.landing[0], sim.landing[1]]);
  }
  // Rough swing-length hint: carry scales ~linearly with swing speed for a given club.
  const dist = r.distanceToPin(pid);
  state.powerHint = putting ? null : Math.max(0.3, Math.min(1, dist / Math.max(1, previewDist)));
  const diff = difficulty(state.settings.difficulty);
  state.puttOmega = putting && diff.puttTarget ? puttTargetOmega(b.pos) : null;
  if (putting && diff.puttLine) {
    // Easy: the aim line shows how a putt at the caddie's pace would roll on this green.
    const v = puttTargetOmega(b.pos) * 0.9 * 1.5;
    const sim = simulateShot(b.pos, { speed: v, launchDeg: 0, azimuthDeg: 0, spinRpm: 0, spinAxisDeg: 0 }, state.aim, state.course, { ...state.env, wind: { x: 0, y: 0 } }, { dt: 0.01, maxTime: 30, hole: { x: r.hole.pin[0], y: r.hole.pin[1] } });
    previewPath = sim.path.map((p) => [p[0], p[1]]);
    previewDist = sim.total;
  }
  state.previewPath = previewPath;
  scene.showAim(b.pos, state.aim, previewDist, true, putting, previewPath);
  const arrows = putting && diff.slopeArrows;
  if (arrows !== state.gridShown) {
    scene.showGreenGrid(r.hole.pin, Math.max(12, Math.min(25, r.distanceToPin(pid) + 4)), arrows);
    state.gridShown = arrows;
  }
  scene.cameraAddress(b.pos, state.aim, putting, r.hole.pin);
  $('hud-club').textContent = club.name + (state.powerHint && state.powerHint < 0.97 ? ` · ${Math.round(state.powerHint * 100)}%` : '');
  updateHudInfo();
  state.aimPreview = previewDist;
  updateMinimap();
}

/**
 * Putter head speed (as the phone's peak rad/s) that rolls the ball about 40 cm past the hole along
 * the current aim line, on this green's real slope and speed. Drives the putting meter's target.
 */
function puttTargetOmega(pos) {
  const r = state.round;
  const pin = r.hole.pin;
  const dist = Math.hypot(pin[0] - pos[0], pin[1] - pos[1]);
  const h = (state.aim * Math.PI) / 180;
  const along = (end) => (end[0] - pos[0]) * Math.sin(h) + (end[1] - pos[1]) * Math.cos(h);
  let lo = 0.2, hi = 14;
  for (let i = 0; i < 14; i++) {
    const v = (lo + hi) / 2;
    const sim = simulateShot(pos, { speed: v, launchDeg: 0, azimuthDeg: 0, spinRpm: 0, spinAxisDeg: 0 }, state.aim, state.course, { ...state.env, wind: { x: 0, y: 0 } }, { dt: 0.01, maxTime: 30 });
    if (along(sim.end) < dist + 0.4) lo = v; else hi = v;
  }
  const ballSpeed = (lo + hi) / 2;
  const lieK = { green: 1, fringe: 1, fairway: 0.85 }[r.balls[r.currentPlayerId()].lie] ?? 0.6;
  return ballSpeed / lieK / 1.5 / 0.9; // ball = 1.5 × putter head speed; head = 0.9 m × ω
}

function updateMinimap() {
  const r = state.round;
  if (!r) return;
  const pid = r.currentPlayerId();
  minimap.draw({
    balls: state.players.filter((p) => r.balls[p.id] && !r.balls[p.id].holed).map((p) => ({ pos: r.balls[p.id].pos, color: PLAYER_CSS[state.players.indexOf(p) % 4], active: p.id === pid })),
    pin: r.hole.pin,
    aim: pid && state.phase === 'aiming' ? { from: r.balls[pid].pos, heading: state.aim, dist: state.aimPreview ?? 0, path: state.previewPath } : null,
  });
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
    puttOmega: state.puttOmega,
    shape: state.shape ?? NO_SHAPE,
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
  meter.result(swing, club.putter);
  const played = applyDifficulty(swing, state.settings.difficulty);
  state.lastSwing = swing;
  state.lastPlayed = played;
  const launch = launchFromSwing(club, { clubSpeed, faceAngle: played.faceAngle, path: played.path, strike: played.strike, lieK: played.lieK, shape: state.shape }, b.lie);
  const hole = r.hole;
  const sim = simulateShot(b.pos, launch, state.aim, state.course, shotEnv(), { hole: { x: hole.pin[0], y: hole.pin[1] }, seed: Math.floor(Math.random() * 1e9) });
  scene.showAim(null, 0, 0, false);
  scene.showGhost(null);
  scene.showGreenGrid(null, 0, false);
  state.gridShown = false;
  scene.clearTrail(pid);
  showShotStats(clubSpeed, launch, null);
  const speed = club.putter ? 1 : 1.0;
  await scene.playShot(pid, sim.path, { speed });
  const prevLie = b.lie;
  const out = r.applyShot(pid, sim);
  saveRound();
  showShotStats(clubSpeed, launch, sim);
  const msg = out.message || describeLanding(pid, out.lie, sim, prevLie);
  banner(msg, 2600);
  net.send({ t: 'shot', player: pid, message: msg, carry: sim.carry, total: sim.total, ballSpeed: launch.speed, clubSpeed, units: state.settings.units, holed: out.holed });
  if (sim.result === 'water' || sim.result === 'out') scene.setBall(pid, r.balls[pid].pos);
  if (out.holed) scene.setBall(pid, r.balls[pid].pos, false);
  updateMinimap();
  await sleep(params.has('fast') ? 200 : 2800);
  meter.hide();
  state.busy = false;
  $('shot-stats').classList.add('hidden');
  if (r.holeComplete()) holeDone();
  else beginTurn();
}

/**
 * Practice swing. Full shots and chips: meter only (power vs the caddie's target), so the player
 * can feel the swing length without a preview of the result. Putts: the first practice stroke of each
 * putt (each new ball position) also shows the ghost roll; more practice strokes for it are meter only.
 */
function practiceShot(pid, swing) {
  const r = state.round;
  const b = r.balls[pid];
  const club = CLUB_BY_ID[state.clubId];
  meter.result(swing, club.putter);
  const pct = Math.round((swing.power ?? 0) * 100);
  const target = swing.target ? Math.round(swing.target * 100) : null;
  let txt = `Practice swing · ${pct}%${target ? ` (target ${target}%)` : ''}`;
  state.practiceGhosts = state.practiceGhosts ?? new Set();
  // One ghost per putt: keyed by the ball's position, so every new putt gets its first-stroke preview.
  const key = `${pid}:${r.hole.number}:${b.strokes}:${b.pos[0].toFixed(2)},${b.pos[1].toFixed(2)}`;
  if (club.putter && !state.practiceGhosts.has(key)) {
    state.practiceGhosts.add(key);
    const clubSpeed = clubSpeedFor(club, swing, LEVELS[state.settings.level]);
    const played = applyDifficulty(swing, state.settings.difficulty);
    const launch = launchFromSwing(club, { clubSpeed, faceAngle: played.faceAngle, path: played.path, strike: played.strike }, b.lie);
    const sim = simulateShot(b.pos, launch, state.aim, state.course, shotEnv(), { hole: { x: r.hole.pin[0], y: r.hole.pin[1] }, seed: 7 });
    scene.playGhostBall(sim.path); // a ghost ball actually rolls the putt, once per putt
    txt = `Practice putt · would finish ${fmtShort(Math.hypot(sim.end[0] - r.hole.pin[0], sim.end[1] - r.hole.pin[1]))} from the hole (ghost shown on the first practice stroke of each putt)`;
  }
  banner(`<small>${txt}</small>`, 3000);
  net.send({ t: 'practice-result', to: pid, text: txt, units: state.settings.units });
  setTimeout(() => meter.hide(), 3500);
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
  refocus('#btn-continue');
  const last = state.round.holeIdx >= state.round.holeNumbers.length - 1;
  $('sc-hint').textContent = last ? 'Round complete!' : 'Continue on any phone or the remote for the next hole.';
  net.send({ t: 'phase', phase: 'scorecard', totals: state.round.totals(), last });
}

function continueAfterScorecard() {
  const r = state.round;
  r.nextHole();
  saveRound();
  if (r.finished) {
    state.phase = 'final';
    $('sc-title').textContent = 'Final scores';
    renderScorecard();
    const best = [...r.totals()].sort((a, b) => a.strokes - b.strokes)[0];
    $('sc-hint').textContent = `${best.name} wins! Continue returns to the lobby.`;
    net.send({ t: 'phase', phase: 'final', totals: r.totals() });
    clearSavedRound();
    return;
  }
  $('scorecard').classList.add('hidden');
  introHole();
}

function backToLobby() {
  startToken++;
  clearSavedRound(); // quitting on purpose; a crash or restart keeps the saved round
  $('loading').classList.add('hidden');
  state.round = null;
  state.phase = 'lobby';
  state.busy = false;
  scene.paused = true;
  meter.hide();
  prompt(null);
  disableLocalPlay();
  // Phones that dropped out during the round leave the lobby list (they can rejoin any time).
  state.players = state.players.filter((p) => p.connected && p.id !== 'local');
  $('scorecard').classList.add('hidden');
  $('hud').classList.add('hidden');
  $('lobby').classList.remove('hidden');
  $('sc-title').textContent = 'Scorecard';
  refocus('#btn-start');
  broadcastLobby();
}

async function restartRound() {
  closeOverlay();
  const local = localPlay;
  backToLobby();
  if (local) enableLocalPlay();
  await startRound();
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
  const sp = c.windSpeed * difficulty(state.settings.difficulty).wind; // the wind the ball actually feels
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
    // What the ball flew with at this difficulty; the phone's raw reading in brackets when different.
    ['Face', fmtPlayed(state.lastPlayed?.faceAngle, state.lastSwing?.faceAngle, 'open', 'closed')],
    ['Path', fmtPlayed(state.lastPlayed?.path, state.lastSwing?.path, 'in-out', 'out-in')],
    ['Tempo', state.lastSwing?.tempo ? `${state.lastSwing.tempo.toFixed(1)}:1` : '–'],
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
function fmtPlayed(v, raw, pos, neg) {
  const a = fmtAngle(v, pos, neg);
  return raw != null && Number.isFinite(raw) && Math.abs(raw - (v ?? 0)) >= 1 ? `${a} <small>(${Math.abs(raw).toFixed(0)}° read)</small>` : a;
}
function fmtAngle(v, pos, neg) { if (v == null || !Number.isFinite(v)) return '–'; return Math.abs(v) < 0.5 ? 'square' : `${Math.abs(v).toFixed(1)}° ${v > 0 ? pos : neg}`; }
function fmtToPar(v) { return v === 0 ? 'E' : v > 0 ? `+${v}` : `${v}`; }
function lieName(l) { return ({ tee: 'Tee', fairway: 'Fairway', rough: 'Rough', deep_rough: 'Deep rough', bunker: 'Bunker', green: 'Green', fringe: 'Fringe', woods: 'Trees', path: 'Path', out: 'Out' })[l] ?? l; }
function firmLabel(f) { return f > 0.7 ? 'firm & fast' : f > 0.45 ? 'medium' : f > 0.25 ? 'soft' : 'soggy'; }
function playerName(pid) { return state.players.find((p) => p.id === pid)?.name ?? 'Player'; }
function esc(s) { return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]); }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const nextFrame = () => new Promise((r) => requestAnimationFrame(() => setTimeout(r, 0)));

// ---------------- local / remote-control play ----------------
// /display/?local, or "Play with remote" on the TV: one player, no phone needed.
//   ←/→ aim (Shift for fine), ↑/↓ change club, hold Space or OK for power and release to swing,
//   Enter / OK to start or continue.
let localPlay = false;
let localHandlers = false;
let powerStart = null;
function enableLocalPlay() {
  localPlay = true;
  if (!state.players.some((p) => p.id === 'local')) upsertPlayer({ id: 'local', name: 'You', connected: true });
  window.__gg = state; // for automated tests
  if (localHandlers) return;
  localHandlers = true;
  const isSwingKey = (e) => e.key === ' ' || e.key === 'Enter';
  const powerNow = () => (performance.now() - powerStart) / 1000;
  const tick = () => {
    if (powerStart == null) return;
    const putter = CLUB_BY_ID[state.clubId].putter;
    meter.show('downswing', powerNow(), putter ? 1 : state.powerHint ?? 1, putter);
    requestAnimationFrame(tick);
  };
  window.addEventListener('keydown', (e) => {
    if (!localPlay || overlayOpen()) return;
    if (!isActive('local')) {
      if (e.key === 'Enter' && state.phase === 'scorecard') continueAfterScorecard();
      else if (e.key === 'Enter' && state.phase === 'final') backToLobby();
      return;
    }
    e.preventDefault();
    if (e.key === 'ArrowLeft') { state.aim -= e.shiftKey ? 0.25 : 1; updateAim(); }
    if (e.key === 'ArrowRight') { state.aim += e.shiftKey ? 0.25 : 1; updateAim(); }
    if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
      const i = CLUBS.findIndex((c) => c.id === state.clubId);
      const j = Math.max(0, Math.min(CLUBS.length - 1, i + (e.key === 'ArrowDown' ? 1 : -1)));
      state.clubId = CLUBS[j].id; updateAim();
    }
    if (isSwingKey(e) && powerStart == null && !e.repeat) { powerStart = performance.now(); prompt('Release to swing…'); tick(); }
  });
  window.addEventListener('keyup', (e) => {
    if (!localPlay || !isSwingKey(e) || powerStart == null || !isActive('local')) return;
    const held = powerNow();
    powerStart = null;
    // Hold ~1 s for a full swing (or, putting, for the caddie's pace); a little random face/path.
    const power = Math.min(1.1, held / 1.0);
    const putter = CLUB_BY_ID[state.clubId].putter;
    const target = putter ? state.puttOmega ?? 1 : null;
    const swing = putter
      ? { peakOmega: target * held, power: held, faceAngle: (Math.random() - 0.5) * 1.5, path: 0, strike: 1, target: 1 }
      : { power, faceAngle: (Math.random() - 0.5) * 6, path: (Math.random() - 0.5) * 6, strike: 0.85 + Math.random() * 0.15, target: state.powerHint };
    takeShot('local', swing);
  });
}
function disableLocalPlay() {
  localPlay = false;
  powerStart = null;
  state.players = state.players.filter((p) => p.id !== 'local');
}
if (params.has('local')) enableLocalPlay();

// ---------------- course search & import (runs on the display) ----------------
let importing = false;
async function runSearch(q, replyTo) {
  const reply = (msg) => (replyTo ? net.send({ ...msg, to: replyTo }) : showImportResults(msg));
  try {
    const results = await searchCourses(q, platform.importerDeps(() => {}));
    reply({ t: 'search-results', q, results });
  } catch (e) {
    reply({ t: 'search-results', q, results: [], error: e.message });
  }
}

async function runImport(c, replyTo) {
  const tell = (line, extra = {}) => {
    if (replyTo) net.send({ t: 'import-progress', to: replyTo, line, ...extra });
    importLog(line);
  };
  if (importing) return tell('Another import is already running.', { error: true });
  if (!/^(way|relation)\/\d+$/.test(String(c.osm))) return tell('Bad OpenStreetMap id.', { error: true });
  importing = true;
  try {
    const [town, country] = String(c.place ?? '').split(', ');
    const course = await importCourse(
      { id: slugify(c.name || c.osm), osm: c.osm, title: c.name, location: town || undefined, country: country || undefined },
      platform.importerDeps((line) => tell(line)),
    );
    tell('Saving…');
    await platform.saveCourse(course);
    await loadCourseList();
    state.settings.courseId = course.id;
    broadcastLobby();
    tell(`Added ${course.name}.`, { done: true, courseId: course.id });
  } catch (e) {
    tell(`Import failed: ${e.message}`, { error: true });
  } finally {
    importing = false;
  }
}

async function deleteCourse(id) {
  const meta = state.courses.find((c) => c.id === id);
  if (!meta || meta.demo) return;
  try {
    await platform.deleteCourse(id);
  } catch (e) {
    banner(esc(e.message), 2500);
  }
  await loadCourseList();
  if (!state.settings.courseId && state.courses.length) state.settings.courseId = state.courses[0].id;
  broadcastLobby();
}

// ---------------- TV lobby controls (remote-friendly) ----------------
function renderCourseList() {
  const ul = $('course-list');
  ul.innerHTML = state.courses.map((c) => `<li><button class="focusable course-btn${c.id === state.settings.courseId ? ' selected' : ''}" data-course="${esc(c.id)}">${esc(c.name)}${c.demo ? ' <span class="badge">DEMO</span>' : ''}<small>${c.holes} holes · par ${c.par}</small></button>${platform.canDelete && !c.demo ? `<button class="focusable del-btn" data-del="${esc(c.id)}" title="Delete">✕</button>` : ''}</li>`).join('');
}

document.addEventListener('click', (e) => {
  const t = e.target.closest('button');
  if (!t) return;
  if (t.dataset.course && state.phase === 'lobby') { state.settings.courseId = t.dataset.course; broadcastLobby(); refocus(`[data-course="${t.dataset.course}"]`); }
  if (t.dataset.del && state.phase === 'lobby') { if (confirmDelete(t.dataset.del)) deleteCourse(t.dataset.del); }
  if (t.dataset.osm) runImport(JSON.parse(t.dataset.osm));
  if (t.id === 'btn-start' && state.phase === 'lobby') { if (state.players.length) startRound(); else banner('Join with a phone, or choose Play with remote', 2500); }
  if (t.id === 'btn-remote' && state.phase === 'lobby') { enableLocalPlay(); startRound(); }
  if (t.id === 'btn-resume-round' && state.phase === 'lobby') resumeRound();
  if (t.id === 'btn-perf') {
    const show = $('perf').classList.toggle('hidden') === false;
    t.textContent = show ? 'Hide FPS' : 'Show FPS';
  }
  if (t.id === 'btn-add') openOverlay('import-panel', '#in-search');
  if (t.id === 'btn-search') { const q = $('in-search').value.trim(); if (q.length >= 3) { $('search-results').innerHTML = '<p class="sub">Searching…</p>'; runSearch(q); } }
  if (t.id === 'btn-close-import') closeOverlay();
  if (t.id === 'btn-resume') closeOverlay();
  if (t.id === 'btn-quit') { closeOverlay(); backToLobby(); }
  if (t.id === 'btn-restart') restartRound();
  if (t.id === 'btn-remove-dc') { closeOverlay(); removeDisconnected(); }
  if (t.id === 'btn-clear' && state.phase === 'lobby') clearPlayers();
  if (t.id === 'btn-difficulty' && state.phase === 'lobby') {
    const order = ['easy', 'normal', 'pro'];
    applySettings({ difficulty: order[(order.indexOf(state.settings.difficulty) + 1) % order.length] });
    refocus('#btn-difficulty');
  }
  if (t.id === 'btn-quality' && state.phase === 'lobby') {
    const order = ['auto', 'low', 'medium', 'high'];
    applySettings({ quality: order[(order.indexOf(state.settings.quality) + 1) % order.length] });
    refocus('#btn-quality');
  }
  if (t.id === 'btn-continue' && (state.phase === 'scorecard' || state.phase === 'final')) {
    if (state.phase === 'scorecard') continueAfterScorecard(); else backToLobby();
  }
});
$('in-search').addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); $('btn-search').click(); } });

let pendingDelete = null;
function confirmDelete(id) {
  if (pendingDelete === id) { pendingDelete = null; return true; }
  pendingDelete = id;
  banner('Press ✕ again to delete this course', 2000);
  setTimeout(() => { if (pendingDelete === id) pendingDelete = null; }, 3000);
  return false;
}

function showImportResults(msg) {
  const el = $('search-results');
  if (!msg.results.length) { el.innerHTML = `<p class="sub">${msg.error ? 'Search failed: ' + esc(msg.error) : 'No golf courses found. Try adding the town name.'}</p>`; return; }
  el.innerHTML = msg.results.map((c) => `<button class="focusable result" data-osm="${esc(JSON.stringify(c))}">${esc(c.name)}<small>${esc(c.place)}</small></button>`).join('');
  refocus('.result');
}

function importLog(line) {
  const el = $('import-log');
  el.classList.remove('hidden');
  el.textContent = line;
}

let currentOverlay = null;
function openOverlay(id, focusSel) {
  currentOverlay = id;
  $(id).classList.remove('hidden');
  refocus(focusSel);
}
function closeOverlay() {
  if (currentOverlay) $(currentOverlay).classList.add('hidden');
  currentOverlay = null;
  refocus();
}
function overlayOpen() { return !!currentOverlay; }
function refocus(sel) { setTimeout(() => nav.focusFirst(sel), 30); }

const nav = initRemoteNav({
  // The remote's arrows move focus except while a local player is aiming.
  enabled: () => !(isActive('local') && !overlayOpen()),
  scope: () => (currentOverlay ? $(currentOverlay) : state.phase === 'lobby' ? $('lobby') : ['scorecard', 'final'].includes(state.phase) ? $('scorecard') : null),
});

// Back button (TV remote) / Escape.
function onBack() {
  if (currentOverlay) { closeOverlay(); return true; }
  if (state.phase === 'lobby') { platform.exit(); return true; }
  if (state.phase === 'loading') { backToLobby(); return true; }
  if (state.round && !state.busy) { openOverlay('pause', '#btn-resume'); return true; }
  return true;
}
(window.__ggNative = window.__ggNative ?? {}).onBack = onBack;
window.addEventListener('keydown', (e) => { if (e.key === 'Escape' || e.key === 'GoBack' || e.key === 'BrowserBack') { e.preventDefault(); onBack(); } });

loadCourseList().then(() => {
  broadcastLobby();
  refocus('#btn-start');
  if (params.has('autostart')) startRound();
});
