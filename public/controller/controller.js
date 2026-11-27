// Phone controller: joins a room, reads the gyroscope, detects swings and sends them to the TV.

import { platform, parseJoinLink } from './platform.js';
import { SwingDetector } from '/shared/swing.js';
import { CLUBS, CLUB_BY_ID } from '/shared/clubs.js';
import { M_TO_YD } from '/shared/geo.js';

const $ = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);
const DEG = Math.PI / 180;

const prefs = loadPrefs();
const state = {
  code: (params.get('room') ?? sessionStorage.getItem('gg-code') ?? '').toUpperCase(),
  playerId: sessionStorage.getItem('gg-pid'),
  name: localStorage.getItem('gg-name') ?? '',
  joined: false,
  lobby: null,
  turn: null,
  phase: 'lobby',
  swinging: false,
  sensor: null, // 'gyroscope' | 'devicemotion' | null
  lastSample: 0,
};

const detector = new SwingDetector({ leftHanded: prefs.lefty, refOmega: prefs.refOmega });

// ---------------- screens ----------------
const SCREENS = ['join', 'lobby', 'wait', 'turn', 'swing', 'cal', 'settings', 'import'];
function show(name) {
  for (const s of SCREENS) $(`screen-${s}`).classList.toggle('hidden', s !== name);
  document.body.classList.toggle('swinging', name === 'swing');
  state.screen = name;
}

$('in-code').value = state.code;
$('in-name').value = state.name;
show('join');

// ---------------- networking ----------------
const net = platform.createNet((n) => {
  if (state.joined || state.autoJoin) n.send({ t: 'join', code: state.code, name: state.name, playerId: state.playerId });
});
net.on('status', (s) => setStatus(s === 'open' ? null : 'Reconnecting…'));
net.on('error', (m) => { $('join-err').textContent = m.error; show('join'); state.joined = false; });
net.on('kicked', (m) => {
  // The TV cleared the players: back to the join screen, as a new player next time.
  state.joined = false;
  state.autoJoin = false;
  state.playerId = null;
  state.turn = null;
  sessionStorage.removeItem('gg-pid');
  stopSwing();
  $('host-menu').classList.add('hidden');
  $('join-err').textContent = m.reason ?? 'Removed by the TV.';
  show('join');
});
net.on('joined', (m) => {
  state.joined = true;
  state.playerId = m.playerId;
  sessionStorage.setItem('gg-pid', m.playerId);
  sessionStorage.setItem('gg-code', m.code);
  if (!m.displayConnected) setStatus('TV not connected — open the display page');
  net.send({ t: 'hello' });
  if (state.screen === 'join') show('lobby');
});
net.on('display-disconnected', () => setStatus('TV disconnected — waiting…'));
net.on('display-connected', () => { setStatus(null); net.send({ t: 'hello' }); });

net.on('lobby', (m) => {
  state.lobby = m;
  if (m.phase === 'lobby' && !['cal', 'settings', 'import'].includes(state.screen)) show('lobby');
  renderLobby();
});

net.on('phase', (m) => {
  state.phase = m.phase;
  if (m.phase === 'loading') { showWait('Loading course…', ''); }
  if (m.phase === 'intro') { showWait(`Hole ${m.hole}`, 'Watch the TV for the flyover'); }
  if (m.phase === 'flying') {
    if (m.active !== state.playerId) showWait('Ball in the air…', '');
  }
  if (m.phase === 'scorecard' || m.phase === 'final') {
    const totals = m.totals.map((t) => `${esc(t.name)}: ${t.strokes} (${fmtToPar(t.toPar)})`).join('<br>');
    showWait(m.phase === 'final' ? 'Round complete' : 'Scorecard', totals, true);
    const isHost = state.lobby?.hostId === state.playerId;
    $('btn-continue').classList.toggle('hidden', m.phase === 'final' && !isHost);
  }
});

net.on('turn', (m) => {
  if (m.active !== state.turn?.active || m.stroke !== state.turn?.stroke || m.hole !== state.turn?.hole) state.shape = null; // new shot
  state.turn = m;
  state.phase = 'aiming';
  if (m.active === state.playerId) {
    if (!['swing', 'cal', 'settings'].includes(state.screen)) show('turn');
    renderTurn();
  } else if (!['cal', 'settings'].includes(state.screen)) {
    showWait(`${esc(m.name)} is up`, `Hole ${m.hole} · shot ${m.stroke} · ${fmtDist(m.dist, m.units)} to the pin`);
  }
});

net.on('shot', (m) => {
  const el = $('last-shot');
  el.innerHTML = `<b>${esc(m.message)}</b><br><span class="muted small">Club ${mph(m.clubSpeed)} · Ball ${mph(m.ballSpeed)} · Carry ${fmtDist(m.carry, m.units)}</span>`;
  el.classList.remove('hidden');
  if (m.player === state.playerId) {
    showWait(m.message, '');
    vibrate(m.holed ? [60, 60, 120] : 30);
  }
});

function showWait(title, sub, canContinue = false) {
  if (['cal', 'settings'].includes(state.screen)) return;
  $('wait-title').innerHTML = title;
  $('wait-sub').innerHTML = sub;
  $('btn-continue').classList.toggle('hidden', !canContinue);
  show('wait');
}

// ---------------- join ----------------
$('btn-join').onclick = async () => {
  if (platform.needsAddress && !$('in-code').value.trim() && state.found?.size) $('in-code').value = [...state.found.values()][0].room ?? '';
  state.code = $('in-code').value.trim().toUpperCase();
  state.name = $('in-name').value.trim() || 'Player';
  localStorage.setItem('gg-name', state.name);
  if (state.code.length !== 4) { $('join-err').textContent = 'Enter the 4-letter code shown on the TV.'; return; }
  // Re-use our player id only when rejoining the same room (e.g. after the app was reloaded).
  state.playerId = sessionStorage.getItem('gg-code') === state.code ? sessionStorage.getItem('gg-pid') : null;
  state.autoJoin = true; // the connection's open handler sends the join
  if (platform.needsAddress) {
    // No address typed? Use the TV we found on the network.
    if (!$('in-host').value.trim() && state.found?.size) {
      const tv = [...state.found.values()][0];
      $('in-host').value = `${tv.host}:${tv.port}`;
      if (!$('in-code').value.trim() && tv.room) { $('in-code').value = tv.room; state.code = tv.room; }
    }
    const addr = parseAddress($('in-host').value);
    if (!addr) { state.autoJoin = false; $('join-err').textContent = 'Enter the TV address shown on screen, e.g. 192.168.1.20:8765 — or scan the QR code.'; return; }
    if (addr.host !== '127.0.0.1') localStorage.setItem('gg-host', `${addr.host}:${addr.port}`);
    platform.stopDiscovery?.();
    net.connectTo(addr.host, addr.port);
  }
  $('join-err').textContent = '';
  // Already connected (web mode, or same TV): join now; otherwise the open handler does it once.
  if (net.connected) net.send({ t: 'join', code: state.code, name: state.name, playerId: state.playerId });
  await enableSensors(); // must happen inside the tap for iOS
  platform.keepAwake();
};

function parseAddress(v) {
  const m = String(v).trim().match(/^([\w.-]+)(?::(\d{2,5}))?$/);
  return m ? { host: m[1], port: Number(m[2] ?? 8765) } : null;
}

/** Fill the join form from a gyrogolf://join link (QR code or deep link) and join if we can. */
function useJoinLink(text) {
  const j = parseJoinLink(text);
  if (!j) { $('join-err').textContent = 'That QR code is not a GyroGolf TV code.'; return; }
  $('in-host').value = `${j.host}:${j.port}`;
  if (j.room) $('in-code').value = j.room;
  if (!$('in-name').value.trim()) { $('join-err').textContent = 'Enter your name, then tap Join.'; $('in-name').focus(); return; }
  $('btn-join').click();
}

if (platform.needsAddress) {
  $('native-join').classList.remove('hidden');
  $('in-host').value = localStorage.getItem('gg-host') ?? '';
  $('btn-scan').onclick = () => platform.scanQr();
  platform.onQr((text) => { if (text) useJoinLink(text); });
  platform.onLink((text) => useJoinLink(text));
  const found = new Map();
  state.found = found;
  platform.startDiscovery((tv) => {
    found.set(`${tv.host}:${tv.port}`, tv);
    // First TV found and nothing typed yet: fill it in so "Join game" just works.
    if (!$('in-host').value.trim()) $('in-host').value = `${tv.host}:${tv.port}`;
    if (!$('in-code').value.trim() && tv.room) $('in-code').value = tv.room;
    $('found-tvs').innerHTML = [...found.values()].map((t) => `<button data-host="${esc(t.host)}:${t.port}" data-room="${esc(t.room ?? '')}">📺 ${esc(t.name)}<span>${esc(t.host)}:${t.port}${t.room ? ' · room ' + esc(t.room) : ''}</span></button>`).join('');
    for (const b of $('found-tvs').querySelectorAll('button')) {
      b.onclick = () => { $('in-host').value = b.dataset.host; if (b.dataset.room) $('in-code').value = b.dataset.room; vibrate(10); };
    }
  });
  const link = platform.initialLink();
  if (link) setTimeout(() => useJoinLink(link), 300);
}

// ---------------- hosting: this phone runs the game, the TV is the screen ----------------
const SCREEN_PORT = 8766;
if (platform.canHost) {
  $('host-box').classList.remove('hidden');
  const screens = new Map();
  $('in-screen').value = localStorage.getItem('gg-screen') ?? '';
  platform.findScreens((tv) => {
    screens.set(tv.host, tv);
    if (!$('in-screen').value.trim()) $('in-screen').value = tv.host;
    $('found-screens').innerHTML = [...screens.values()].map((t) => `<button data-host="${esc(t.host)}:${t.port}">📺 ${esc(t.name)}<span>${esc(t.host)} · tap to use</span></button>`).join('');
    for (const b of $('found-screens').querySelectorAll('button')) b.onclick = () => { $('in-screen').value = b.dataset.host; vibrate(10); };
  });
  $('btn-host').onclick = async () => {
    const m = $('in-screen').value.trim().match(/^([\w.-]+)(?::(\d{2,5}))?$/);
    if (!m) { $('join-err').textContent = 'Enter the TV address (shown in the TV app lobby), or pick a TV above.'; return; }
    state.name = $('in-name').value.trim() || state.name || 'Player 1';
    $('in-name').value = state.name;
    localStorage.setItem('gg-name', state.name);
    localStorage.setItem('gg-screen', m[2] ? `${m[1]}:${m[2]}` : m[1]);
    $('join-err').textContent = '';
    setHostBar('📺 Connecting to the TV…');
    platform.startHost(m[1], Number(m[2] ?? SCREEN_PORT));
    await enableSensors(); // inside the tap
    platform.keepAwake();
  };
  platform.onHostState((st) => {
    state.hosting = ['connecting', 'streaming', 'reconnecting'].includes(st.state) ? st.state : null;
    $('host-controls-phone').classList.toggle('hidden', !state.hosting);
    if (st.state === 'failed') { setHostBar(null); $('join-err').textContent = st.text; show('join'); }
    else if (st.state === 'stopped') {
      setHostBar(null);
      net.disconnect?.();
      state.joined = false; state.autoJoin = false;
      sessionStorage.removeItem('gg-pid');
      $('join-err').textContent = st.text;
      show('join');
    } else setHostBar(`📺 ${st.text}`);
  });
  // The game page is up and has a room: join it over the loopback like any other phone.
  platform.onHostRoom((r) => {
    platform.stopFindScreens();
    $('in-host').value = `${r.host}:${r.port}`;
    $('in-code').value = r.room;
    if (!state.joined || state.code !== r.room) $('btn-join').click();
  });
  platform.onHostStats((st) => {
    const b = st.battery ?? {};
    const tv = st.tvScreen ?? {};
    const parts = [`📺 ${st.state === 'streaming' ? 'On ' + esc(st.tv) : 'Reconnecting to the TV…'}`];
    if (tv.fps >= 0) parts.push(`${tv.fps} fps`);
    if (tv.latencyMs >= 0) parts.push(`${tv.latencyMs} ms`);
    if (b.pct >= 0) parts.push(`🔋 ${b.pct}%${b.charging ? '⚡' : ''}`);
    const hot = st.thermal >= 2;
    const low = b.pct >= 0 && b.pct < 25 && !b.charging;
    if (hot) parts.push(st.thermal >= 3 ? '🔥 hot — graphics eased' : 'warm');
    if (low) parts.push('plug the phone in');
    if (st.slowLink) parts.push('TV Wi-Fi too slow — move the router closer / use 5 GHz, or play on the TV');
    setHostBar(parts.join(' · '), hot || low || st.slowLink);
  });
  $('btn-stop-host').onclick = async () => { if (await askConfirm('Stop hosting? The round on the TV ends for everyone.', 'Stop hosting')) platform.stopHost(); };
  let latencyOn = false, latencyTimer = null;
  $('btn-latency').onclick = () => {
    latencyOn = !latencyOn;
    platform.latencyTest(latencyOn);
    $('btn-latency').textContent = latencyOn ? 'Hide latency clock' : 'Latency test';
    $('latency-clock').classList.toggle('hidden', !latencyOn);
    clearInterval(latencyTimer);
    if (latencyOn) latencyTimer = setInterval(() => { $('latency-clock').textContent = String(Date.now() % 100000).padStart(5, '0'); }, 1);
  };
}
function setHostBar(text, warn = false) {
  const el = $('host-bar');
  el.classList.toggle('hidden', !text);
  el.classList.toggle('warn', !!warn);
  if (text) el.innerHTML = text;
}

// ---------------- lobby ----------------
function renderLobby() {
  const m = state.lobby;
  if (!m) return;
  $('cal-needed').classList.toggle('hidden', !prefs.needsCal || prefs.calVersion === 2);
  updateHostMenu();
  $('lobby-players').innerHTML = m.players.map((p) => `<span class="chip"><i style="background:${p.color}"></i>${esc(p.name)}${p.id === m.hostId ? ' (host)' : ''}</span>`).join('');
  const isHost = m.hostId === state.playerId;
  $('host-controls').classList.toggle('hidden', !isHost);
  $('btn-resume').classList.toggle('hidden', !m.canResume);
  $('lobby-wait').classList.toggle('hidden', isHost);
  if (isHost) {
    const sel = $('sel-course');
    const opts = m.courses.map((c) => `<option value="${esc(c.id)}">${esc(c.name)} — ${c.holes} holes</option>`).join('');
    if (sel.innerHTML !== opts) sel.innerHTML = opts;
    sel.value = m.settings.courseId ?? '';
    const cur = m.courses.find((c) => c.id === m.settings.courseId);
    $('btn-del-course').classList.toggle('hidden', !(m.canDelete && cur && !cur.demo));
    $('sel-holes').value = m.settings.holes;
    $('sel-tee').value = String(m.settings.tee);
    $('sel-cond').value = m.settings.conditions;
    $('sel-level').value = m.settings.level;
    $('sel-stimp').value = m.settings.stimp == null ? '' : String(m.settings.stimp);
    $('sel-units').value = m.settings.units;
    $('sel-quality').value = m.settings.quality ?? 'auto';
    $('sel-difficulty').value = m.settings.difficulty ?? 'normal';
    // The TV caps graphics to what it can sustain; show that here.
    const order = ['low', 'medium', 'high', 'ultra'];
    for (const o of $('sel-quality').options) {
      const over = order.indexOf(o.value) > order.indexOf(m.tierCap ?? 'high');
      o.textContent = o.textContent.replace(/ \((TV|device) max: \w+\)$/, '') + (over ? ` (device max: ${m.tierCap})` : '');
    }
  }
}
// Only real taps change settings; the TV is the source of truth and is never overwritten by
// values the WebView restored or that renderLobby() set programmatically.
const sendSettings = (patch, e) => { if (e?.isTrusted !== false) net.send({ t: 'settings', patch }); };
$('sel-course').onchange = (e) => sendSettings({ courseId: e.target.value }, e);
$('sel-holes').onchange = (e) => sendSettings({ holes: e.target.value }, e);
$('sel-tee').onchange = (e) => sendSettings({ tee: Number(e.target.value) }, e);
$('sel-cond').onchange = (e) => sendSettings({ conditions: e.target.value }, e);
$('sel-level').onchange = (e) => sendSettings({ level: e.target.value }, e);
$('sel-stimp').onchange = (e) => sendSettings({ stimp: e.target.value ? Number(e.target.value) : null }, e);
$('sel-units').onchange = (e) => sendSettings({ units: e.target.value }, e);
$('btn-start').onclick = () => net.send({ t: 'start' });
$('btn-resume').onclick = () => net.send({ t: 'resume' });
$('btn-del-course').onclick = () => {
  const id = $('sel-course').value;
  askConfirm('Delete this course from the TV?', 'Delete').then((ok) => ok && net.send({ t: 'delete-course', courseId: id }));
};
$('sel-quality').onchange = (e) => sendSettings({ quality: e.target.value }, e);
$('sel-difficulty').onchange = (e) => sendSettings({ difficulty: e.target.value }, e);
$('btn-continue').onclick = () => net.send({ t: 'next' });
$('btn-clear').onclick = async () => { if (await askConfirm('Remove all players from the TV (including you)?', 'Clear players')) net.send({ t: 'clear-players' }); };

// Host menu during a round.
for (const id of ['btn-menu-turn', 'btn-menu-wait']) $(id).onclick = () => $('host-menu').classList.remove('hidden');
$('btn-menu-close').onclick = () => $('host-menu').classList.add('hidden');
$('btn-restart').onclick = async () => { $('host-menu').classList.add('hidden'); if (await askConfirm('Restart the round from hole 1?', 'Restart')) net.send({ t: 'restart-round' }); };
$('btn-quit').onclick = async () => { $('host-menu').classList.add('hidden'); if (await askConfirm('Quit the round and go back to the lobby?', 'Quit')) net.send({ t: 'quit-round' }); };
$('btn-remove-dc').onclick = () => { $('host-menu').classList.add('hidden'); net.send({ t: 'remove-disconnected' }); };

function updateHostMenu() {
  const isHost = state.lobby?.hostId === state.playerId;
  const inRound = !!state.lobby?.inRound;
  for (const id of ['btn-menu-turn', 'btn-menu-wait']) $(id).classList.toggle('hidden', !(isHost && inRound));
}

// ---------------- course import ----------------
$('btn-add-course').onclick = () => { show('import'); $('in-search').focus(); };
$('btn-import-back').onclick = () => show('lobby');
$('btn-search').onclick = () => {
  const q = $('in-search').value.trim();
  if (q.length < 3) return;
  $('search-results').innerHTML = '<p class="muted">Searching…</p>';
  net.send({ t: 'search', q });
};
net.on('search-results', (r) => {
  if (!r.results.length) { $('search-results').innerHTML = `<p class="muted">${r.error ? 'Search failed: ' + esc(r.error) : 'No golf courses found. Try adding the town name.'}</p>`; return; }
  $('search-results').innerHTML = '';
  for (const c of r.results) {
    const b = document.createElement('button');
    b.innerHTML = `${esc(c.name)}<span>${esc(c.place)} · ${esc(c.osm)}</span>`;
    b.onclick = () => {
      $('import-log').classList.remove('hidden');
      $('import-log').textContent = `Importing ${c.name} on the TV…`;
      $('search-results').innerHTML = '';
      net.send({ t: 'import', ...c });
    };
    $('search-results').appendChild(b);
  }
});
const importLines = [];
net.on('import-progress', (m) => {
  importLines.push(m.line);
  if (importLines.length > 6) importLines.shift();
  $('import-log').classList.remove('hidden');
  $('import-log').innerHTML = importLines.map(esc).join('<br>');
  if (m.done) { vibrate(30); setTimeout(() => show('lobby'), 1500); }
});

// ---------------- turn ----------------
function renderTurn() {
  const m = state.turn;
  $('t-hole').textContent = m.hole;
  $('t-par').textContent = m.par;
  $('t-stroke').textContent = m.stroke;
  $('t-dist').textContent = fmtDist(m.dist, m.units);
  $('t-lie').textContent = lieName(m.lie);
  $('t-club').textContent = CLUB_BY_ID[m.clubId].name;
  const hint = m.powerHint && m.powerHint < 0.97 ? ` · ~${Math.round(m.powerHint * 100)}% swing` : '';
  $('t-suggest').textContent = (m.clubId === m.suggested ? 'Caddie pick' : `Caddie: ${CLUB_BY_ID[m.suggested]?.name ?? ''}`) + hint;
  const w = m.wind;
  const kind = w.speed < 0.5 ? 'calm' : Math.abs(w.rel) < 45 ? 'helping' : Math.abs(w.rel) > 135 ? 'into you' : w.rel > 0 ? 'left → right' : 'right → left';
  $('t-wind').textContent = `Wind ${m.units === 'yd' ? Math.round(w.speed * 2.237) + ' mph' : Math.round(w.speed * 3.6) + ' km/h'} ${kind} · Elev ${m.elev >= 0 ? '+' : ''}${m.units === 'yd' ? Math.round(m.elev * 3.281) + ' ft' : m.elev.toFixed(1) + ' m'}`;
  $('btn-ready').textContent = m.putting ? 'Ready to putt' : 'Ready to swing';
  $('shaping').classList.toggle('hidden', !!m.putting);
  const shape = m.shape ?? { curve: 0, height: 0, spin: 0 };
  const mirror = prefs.lefty ? -1 : 1;
  for (const seg of document.querySelectorAll('.seg')) {
    let v = shape[seg.dataset.key] ?? 0;
    if (seg.dataset.key === 'curve') v *= mirror;
    for (const b of seg.querySelectorAll('button')) b.classList.toggle('on', Number(b.dataset.v) === Math.round(v));
  }
}

// Shot shaping: "Draw" bends right-to-left for right-handers (left-to-right for lefties).
for (const seg of document.querySelectorAll('.seg')) {
  for (const b of seg.querySelectorAll('button')) {
    b.onclick = () => {
      // Build on our own latest choice (the TV's echo of an earlier tap may still be on its way).
      const shape = { ...(state.shape ?? state.turn?.shape ?? { curve: 0, height: 0, spin: 0 }) };
      let v = Number(b.dataset.v);
      if (seg.dataset.key === 'curve' && prefs.lefty) v = -v;
      shape[seg.dataset.key] = v;
      state.shape = shape;
      net.send({ t: 'shape', shape });
      vibrate(8);
    };
  }
}

/** In-app yes/no sheet (the WebView's confirm() shows an ugly "page says" dialog). */
function askConfirm(text, yes = 'OK') {
  return new Promise((resolve) => {
    $('confirm-text').textContent = text;
    $('confirm-yes').textContent = yes;
    $('confirm').classList.remove('hidden');
    const done = (v) => { $('confirm').classList.add('hidden'); resolve(v); };
    $('confirm-yes').onclick = () => done(true);
    $('confirm-no').onclick = () => done(false);
  });
}

function changeClub(dir) {
  const i = CLUBS.findIndex((c) => c.id === state.turn.clubId);
  const j = Math.max(0, Math.min(CLUBS.length - 1, i + dir));
  net.send({ t: 'club', clubId: CLUBS[j].id });
  vibrate(8);
}
$('club-prev').onclick = () => changeClub(-1);
$('club-next').onclick = () => changeClub(1);
for (const b of document.querySelectorAll('.aim[data-d]')) {
  let timer;
  const fire = () => { net.send({ t: 'aim', delta: Number(b.dataset.d) * (prefs.lefty ? 1 : 1) }); vibrate(5); };
  b.addEventListener('pointerdown', (e) => { e.preventDefault(); fire(); timer = setInterval(fire, 140); });
  for (const ev of ['pointerup', 'pointerleave', 'pointercancel']) b.addEventListener(ev, () => clearInterval(timer));
}
$('aim-reset').onclick = () => net.send({ t: 'aim-reset' });

$('btn-ready').onclick = () => startSwing();
$('btn-practice').onclick = () => startSwing(true);
net.on('practice-result', (m) => {
  $('practice-result').textContent = m.text;
  $('practice-result').classList.remove('hidden');
  if (state.screen === 'swing' && state.practice) setTimeout(() => show('turn'), 1200);
});
$('btn-cancel').onclick = () => { stopSwing(); show('turn'); };

// ---------------- swinging ----------------
let meterPeak = 0;
let lastProgress = 0;

/** The caddie's target as a fraction of this player's calibrated swing (putts: pace for the hole). */
function swingTarget() {
  const t = state.turn;
  if (!t) return null;
  if (t.putting) {
    // Off the scale (e.g. putting from the tee): no target marker rather than "786%".
    const k = t.puttOmega ? t.puttOmega / detector.opts.putterRefOmega : null;
    return k && k <= 2 ? k : null;
  }
  return t.powerHint ?? 1;
}

function meterScale(target) { return Math.max(1.15, (target || 0) * 1.33); }

function setMeter(value, target) {
  const max = meterScale(target);
  $('meter-fill').style.width = `${Math.min(100, (value / max) * 100)}%`;
  $('meter-target').style.left = `${Math.min(100, ((target || 0) / max) * 100)}%`;
  $('meter-target').classList.toggle('hidden', !target);
}

function startSwing(practice = false) {
  const putting = state.turn?.putting;
  state.practice = practice;
  $('practice-result').classList.add('hidden');
  show('swing');
  $('swing-readout').classList.add('hidden');
  meterPeak = 0;
  setMeter(0, swingTarget());
  if (prefs.touch || !state.sensor) {
    $('touch-pad').classList.remove('hidden');
    $('swing-state').textContent = (practice ? 'Practice: ' : '') + (putting ? 'Swipe down, then push up gently' : 'Swipe down, then flick up');
    state.swinging = 'touch';
    return;
  }
  $('touch-pad').classList.add('hidden');
  detector.setOptions({ putter: !!putting, leftHanded: prefs.lefty, refOmega: prefs.refOmega });
  detector.arm();
  state.swinging = 'motion';
  $('swing-state').textContent = practice ? 'Practice swing — hold still at address…' : 'Hold still at address…';
}

function stopSwing() { state.swinging = false; detector.reset(); }

function onSample(s) {
  if (rec.on) recordSample(s);
  if (state.calibrating) return calibrationSample(s);
  if (state.swinging !== 'motion') return;
  const ev = detector.feed(s);
  // Live meter (here and on the TV): backswing length, then club speed, against the caddie's target.
  const pr = detector.progress();
  const target = swingTarget();
  if (pr.phase === 'downswing') meterPeak = Math.max(meterPeak, pr.value);
  setMeter(pr.phase === 'downswing' ? meterPeak : pr.value, target);
  if (s.t - lastProgress > 70 && (pr.phase === 'backswing' || pr.phase === 'downswing' || pr.phase === 'address')) {
    lastProgress = s.t;
    net.send({ t: 'swing-progress', phase: pr.phase, value: pr.phase === 'downswing' ? meterPeak : pr.value, target });
  }
  if (!ev) return;
  if (ev.type === 'address') { $('swing-state').textContent = 'Swing when ready'; vibrate(15); }
  if (ev.type === 'backswing') $('swing-state').textContent = 'Backswing…';
  if (ev.type === 'top') $('swing-state').textContent = '…';
  if (ev.type === 'timeout') $('swing-state').textContent = 'Hold still at address…';
  if (ev.type === 'whiff') { $('swing-state').textContent = 'Too gentle — try again'; detector.arm(); }
  if (ev.type === 'swing') sendSwing(ev.swing);
}

function sendSwing(sw) {
  const mode = state.swinging;
  state.swinging = false;
  // Your calibrated "square" is square (only for real swings; putts and touch swings are left alone).
  if (mode !== 'touch' && !state.turn?.putting && sw.faceAngle != null && prefs.calVersion === 2) {
    sw.faceAngle -= prefs.faceBias ?? 0;
    sw.path -= prefs.pathBias ?? 0;
  }
  sw.target = swingTarget();
  setMeter(sw.power, sw.target);
  if (prefs.flipFace) sw.faceAngle = -sw.faceAngle;
  if (prefs.flipPath) sw.path = -sw.path;
  vibrate(40);
  $('swing-state').textContent = state.practice ? 'Practice swing' : 'Shot!';
  const vs = sw.target ? ` <small>(target ${Math.round(sw.target * 100)}%)</small>` : '';
  $('swing-readout').innerHTML = `Power <b>${Math.round(sw.power * 100)}%</b>${vs} · Face <b>${fmtAngle(sw.faceAngle, 'open', 'closed')}</b><br>Path <b>${fmtAngle(sw.path, 'in-out', 'out-in')}</b> · Tempo <b>${sw.tempo.toFixed(1)}:1</b>`;
  $('swing-readout').classList.remove('hidden');
  net.send({ t: state.practice ? 'practice' : 'swing', swing: sw });
}

// Touch fallback: drag down (backswing), then flick up (downswing). Speed of the flick = power,
// sideways drift of the flick = face angle.
(() => {
  const pad = $('touch-pad');
  let pts = [];
  pad.addEventListener('pointerdown', (e) => { pts = [{ x: e.clientX, y: e.clientY, t: performance.now() }]; pad.setPointerCapture(e.pointerId); });
  pad.addEventListener('pointermove', (e) => { if (pts.length) pts.push({ x: e.clientX, y: e.clientY, t: performance.now() }); });
  pad.addEventListener('pointerup', () => {
    if (pts.length < 4 || state.swinging !== 'touch') { pts = []; return; }
    let lowest = 0;
    for (let i = 0; i < pts.length; i++) if (pts[i].y > pts[lowest].y) lowest = i;
    const up = pts.slice(lowest);
    const back = pts.slice(0, lowest + 1);
    if (up.length < 3) return;
    // Peak upward speed over a short window.
    let peak = 0;
    for (let i = 2; i < up.length; i++) {
      const dt = up[i].t - up[i - 2].t;
      if (dt > 0) peak = Math.max(peak, (up[i - 2].y - up[i].y) / dt);
    }
    const putting = state.turn?.putting;
    const dx = up[up.length - 1].x - up[0].x, dy = up[0].y - up[up.length - 1].y;
    const face = Math.max(-15, Math.min(15, (Math.atan2(dx, Math.max(1, dy)) / DEG) * 0.5));
    const backMs = back[back.length - 1].t - back[0].t;
    const downMs = up[up.length - 1].t - up[0].t;
    const sw = putting
      ? { peakOmega: peak * 2.2, power: peak / 1, faceAngle: face * 0.3, path: 0, tempo: backMs / Math.max(1, downMs), strike: 1 }
      : { peakOmega: peak * 10, power: Math.min(1.2, peak / 3.2), faceAngle: face, path: 0, tempo: backMs / Math.max(1, downMs), strike: 0.95 };
    pts = [];
    sendSwing(sw);
  });
})();

// ---------------- sensors ----------------
async function enableSensors() {
  if (state.sensorPromise) return state.sensorPromise;
  state.sensorPromise = platform.startSensors(onSample).then((name) => {
    state.sensor = name;
    if (!name) setStatus('No motion sensors — using touch swing');
    updateSensorInfo();
    return name;
  });
  return state.sensorPromise;
}

function updateSensorInfo() {
  const secure = window.isSecureContext;
  $('sensor-info').textContent = state.sensor
    ? `Sensor: ${state.sensor}${secure ? '' : ' (insecure page!)'}`
    : secure ? 'No motion sensor detected.' : 'Motion sensors need HTTPS. Open this page via https:// (see README).';
}

// ---------------- calibration ----------------
// 3 accepted full swings. A "swing" slower than 10 rad/s or under 60% of the best so far is
// rejected (that's the club coming back down from the finish, a waggle, or a half effort).
// Results: full-swing speed = median, and your personal "square" = median face and path.
const CAL_VERSION = 2; // bump when swing measurement changes (forces a fresh calibration)
const cal = { swings: [] };
const median = (a) => { const s = [...a].sort((x, y) => x - y); return s[Math.floor(s.length / 2)]; };
$('btn-calibrate').onclick = async () => { if (!state.sensor) await enableSensors(); show('cal'); renderCal(); };
$('btn-cal-start').onclick = () => {
  cal.swings = [];
  state.calibrating = true;
  $('btn-cal-start').classList.add('hidden'); // no accidental restarts mid-calibration
  detector.setOptions({ putter: false, refOmega: 22, leftHanded: prefs.lefty });
  detector.arm();
  $('cal-state').textContent = 'Swing 1 of 3 — hold still at address…';
  renderCal();
};
$('btn-cal-done').onclick = () => {
  state.calibrating = false;
  detector.reset();
  $('btn-cal-start').classList.remove('hidden');
  show(state.turn?.active === state.playerId && state.phase === 'aiming' ? 'turn' : 'lobby');
};
function calibrationSample(s) {
  const ev = detector.feed(s);
  if (!ev) return;
  const n = cal.swings.length + 1;
  if (ev.type === 'address') { $('cal-state').textContent = `Swing ${n} of 3 — swing when ready`; vibrate(15); }
  if (ev.type === 'backswing') $('cal-state').textContent = `Swing ${n} of 3 — swinging…`;
  if (ev.type === 'whiff') { $('cal-state').textContent = `Didn't register — hold still, then take swing ${n} again`; vibrate([30, 60, 30]); detector.arm(); }
  if (ev.type === 'timeout') { $('cal-state').textContent = `Swing ${n} of 3 — hold still at address`; detector.arm(); }
  if (ev.type === 'swing') {
    const sw = ev.swing;
    const best = Math.max(0, ...cal.swings.map((x) => x.speed));
    if (sw.peakOmega < 10 || sw.peakOmega < best * 0.6) {
      $('cal-state').textContent = `That one was too gentle (${sw.peakOmega.toFixed(1)} rad/s) — take swing ${n} again`;
      vibrate([30, 60, 30]);
      detector.arm();
      return;
    }
    cal.swings.push({ speed: sw.peakOmega, face: sw.faceAngle, path: sw.path });
    // A big first swing can make an earlier one an outlier: keep only swings ≥ 60% of the best.
    const top = Math.max(...cal.swings.map((x) => x.speed));
    cal.swings = cal.swings.filter((x) => x.speed >= top * 0.6);
    vibrate(40);
    if (cal.swings.length >= 3) {
      prefs.refOmega = Math.round(median(cal.swings.map((x) => x.speed)) * 10) / 10;
      prefs.faceBias = Math.round(median(cal.swings.map((x) => x.face)) * 10) / 10;
      prefs.pathBias = Math.round(median(cal.swings.map((x) => x.path)) * 10) / 10;
      prefs.calVersion = CAL_VERSION;
      savePrefs();
      state.calibrating = false;
      $('btn-cal-start').classList.remove('hidden');
      $('cal-state').textContent = 'Calibrated!';
      setStatus(null);
    } else {
      $('cal-state').textContent = `Swing ${cal.swings.length + 1} of 3 — hold still at address…`;
      detector.arm();
    }
    renderCal();
  }
}
function renderCal() {
  const list = cal.swings.map((w) => `${w.speed.toFixed(1)} rad/s`).join(' · ');
  $('cal-results').textContent = `${list}${list ? '  —  ' : ''}full swing = ${prefs.refOmega} rad/s · your square: face ${fmtAngle(prefs.faceBias ?? 0, 'open', 'closed')}, path ${fmtAngle(prefs.pathBias ?? 0, 'in-out', 'out-in')}`;
}

// ---------------- swing recording (debug) ----------------
// Records raw gyro samples so testers can send real swings for the replay tests
// (test/fixtures/swings/<kind>-<count>-<device>.json, rows [t_ms, rx, ry, rz]).
const rec = { on: false, rows: [], t0: 0 };
const REC_MAX = 200 * 180; // 3 minutes at 200 Hz
function recordSample(s) {
  if (rec.rows.length >= REC_MAX) { stopRecording(); return; }
  rec.rows.push([Math.round((s.t - rec.t0) * 100) / 100, round4(s.rx), round4(s.ry), round4(s.rz)]);
  if (rec.rows.length % 200 === 0) $('rec-status').textContent = `Recording… ${Math.round(rec.rows.length / 200)} s, ${rec.rows.length} samples`;
}
const round4 = (v) => Math.round(v * 1e4) / 1e4;
async function startRecording() {
  if (!state.sensor) await enableSensors();
  rec.rows = []; rec.t0 = performance.now(); rec.on = true;
  if (state.sensor?.startsWith('native')) rec.t0 = 0; // native timestamps are already ms since the gyro started
  $('rec-status').textContent = 'Recording… swing now (stand still between swings)';
  $('btn-rec').textContent = 'Stop recording';
}
function stopRecording() {
  rec.on = false;
  $('btn-rec').textContent = 'Start recording';
  $('rec-status').textContent = `${rec.rows.length} samples recorded`;
  $('rec-save').classList.toggle('hidden', !rec.rows.length);
}
$('btn-rec').onclick = () => (rec.on ? stopRecording() : startRecording());
$('btn-rec-save').onclick = () => {
  if (!rec.rows.length) return;
  const t0 = rec.rows[0][0];
  const rows = rec.rows.map(([t, a, b, c]) => [Math.round((t - t0) * 100) / 100, a, b, c]);
  const kind = $('rec-kind').value, count = Math.max(0, Number($('rec-count').value) || 0);
  const name = `${kind}-${kind === 'waggle' ? 0 : count}-${(platform.deviceName?.() ?? 'phone').toLowerCase().replace(/[^a-z0-9]+/g, '')}-${Date.now().toString(36)}.json`;
  const json = JSON.stringify(rows);
  if (platform.saveRecording) {
    const where = platform.saveRecording(name, json);
    $('rec-status').textContent = where ? `Saved ${name} — ${where}` : 'Save failed';
  } else {
    // Browser: download it.
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([json], { type: 'application/json' }));
    a.download = name; a.click();
    $('rec-status').textContent = `Downloaded ${name}`;
  }
};

// ---------------- settings ----------------
$('btn-settings').onclick = () => {
  $('opt-lefty').checked = prefs.lefty;
  $('opt-touch').checked = prefs.touch;
  $('opt-flip-face').checked = prefs.flipFace;
  $('opt-flip-path').checked = prefs.flipPath;
  $('opt-ref').value = prefs.refOmega;
  updateSensorInfo();
  show('settings');
};
$('btn-settings-done').onclick = () => {
  prefs.lefty = $('opt-lefty').checked;
  prefs.touch = $('opt-touch').checked;
  prefs.flipFace = $('opt-flip-face').checked;
  prefs.flipPath = $('opt-flip-path').checked;
  prefs.refOmega = Math.max(8, Math.min(45, Number($('opt-ref').value) || 26));
  savePrefs();
  show(state.turn?.active === state.playerId && state.phase === 'aiming' ? 'turn' : 'lobby');
};

function loadPrefs() {
  const d = { lefty: false, touch: false, flipFace: false, flipPath: false, refOmega: 22, faceBias: 0, pathBias: 0, calVersion: 0 };
  let p;
  try { p = { ...d, ...JSON.parse(localStorage.getItem('gg-prefs') ?? '{}') }; } catch { p = { ...d }; }
  // Native copy (Android): use it when the web copy lost a calibration.
  try {
    const n = platform.prefsBackup?.get();
    if (n) { const np = JSON.parse(n); if (np.calVersion === 2 && p.calVersion !== 2) p = { ...d, ...np }; }
  } catch { /* ignore */ }
  // Calibrations from older swing detection measured a different speed (e.g. 12 rad/s): start from a
  // sane default and ask for a fresh calibration.
  if (p.calVersion !== 2 || p.refOmega < 10) { p.refOmega = 22; p.faceBias = 0; p.pathBias = 0; p.needsCal = true; }
  return p;
}
function savePrefs() {
  const j = JSON.stringify(prefs);
  localStorage.setItem('gg-prefs', j);
  platform.prefsBackup?.set(j);
}

// ---------------- misc ----------------
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && state.joined) platform.keepAwake(); });

function vibrate(p) { platform.vibrate(p); }
function setStatus(t) { const el = $('status'); el.textContent = t ?? ''; el.classList.toggle('hidden', !t); }
function fmtDist(m, units) { return units === 'm' ? `${Math.round(m)} m` : `${Math.round(m * M_TO_YD)} yd`; }
function mph(v) { return `${Math.round(v * 2.237)} mph`; }
function fmtToPar(v) { return v === 0 ? 'E' : v > 0 ? `+${v}` : `${v}`; }
function fmtAngle(v, pos, neg) { return Math.abs(v) < 0.5 ? 'square' : `${Math.abs(v).toFixed(1)}° ${v > 0 ? pos : neg}`; }
function lieName(l) { return ({ tee: 'Tee', fairway: 'Fairway', rough: 'Rough', deep_rough: 'Deep rough', bunker: 'Bunker', green: 'Green', fringe: 'Fringe', woods: 'Trees', path: 'Path' })[l] ?? l; }
function esc(s) { return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]); }

// Auto-join if we have a code and a name from a previous session (e.g. page reload mid-round).
if (state.code && state.name && sessionStorage.getItem('gg-pid')) {
  state.autoJoin = true;
  if (platform.needsAddress) {
    const addr = parseAddress(localStorage.getItem('gg-host') ?? '');
    if (addr) { net.connectTo(addr.host, addr.port); show('lobby'); enableSensors(); } else state.autoJoin = false;
  } else show('lobby');
}

// After a reload, sensors must be re-enabled from a tap (iOS rule).
document.addEventListener('click', () => {
  if (!state.sensor && !state.sensorTried) { state.sensorTried = true; enableSensors(); platform.keepAwake(); }
}, { capture: true });
