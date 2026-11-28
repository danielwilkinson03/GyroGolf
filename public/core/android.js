// Entry point of the game core inside the phone app (hidden WebView owned by the Godot plugin).
// Native -> core: window.GG.cmd(json), window.GG.gyro([t, rx, ry, rz, ...]).
// Core -> native: GyroNative.emit(json); course list/files via the same-origin /api/courses (LocalApi).
import { createCore } from './core.js';
import { fetchConditions } from '../../shared/conditions.js';

const N = window.GyroNative;
const core = createCore({
  emit: (e) => N.emit(JSON.stringify(e)),
  listCourses: () => fetch('/api/courses').then((r) => r.json()),
  loadCourse: (id) => fetch(`/api/courses/${encodeURIComponent(id)}`).then((r) => r.json()),
  getConditions: (lat, lon) => fetchConditions(lat, lon, async (url) => (await fetch(`/proxy?url=${encodeURIComponent(url)}`)).json()),
  loadPrefs: () => { try { return JSON.parse(N.loadPrefs() || 'null'); } catch { return null; } },
  savePrefs: (p) => N.savePrefs(JSON.stringify(p)),
  vibrate: (ms) => N.vibrate(ms),
});
window.GG = {
  cmd: (j) => core.cmd(typeof j === 'string' ? JSON.parse(j) : j),
  gyro: (flat) => core.gyro(flat),
};
N.ready();
