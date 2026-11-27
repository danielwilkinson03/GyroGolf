// Display platform for the Android TV app. The Kotlin shell provides:
//   window.GyroNative (JavascriptInterface): hostInfo(), send(cid, text), close(cid),
//     saveCourse(id, json, metaJson) -> "ok"|error, deleteCourse(id), exit()
//   same-origin endpoints (intercepted natively): /api/courses, /api/courses/<id>, /proxy?url=
// and calls window.__ggNative.onClientOpen/onClientMessage/onClientClose/onBack.
// Room logic (shared/rooms.js) runs right here in the page; phones connect to the native WebSocket server.

import QRCode from 'qrcode';
import { Rooms } from '../../shared/rooms.js';
import { courseMeta } from '../../shared/course.js';
import { fetchConditions } from '../../shared/conditions.js';
import { proxyImporterDeps } from '../common/png.js';

const N = window.GyroNative;
// Loaded by the TV app, or by a phone that hosts the game and streams it to the TV (?host=phone).
const phoneHost = new URLSearchParams(location.search).get('host') === 'phone';
const rooms = new Rooms({ canHost: (conn) => conn.local === true });
const clients = new Map(); // cid -> conn
const hooks = (window.__ggNative = window.__ggNative ?? {});

hooks.onClientOpen = (cid) => {
  const conn = { open: true, send: (s) => N.send(cid, s), close: () => N.close(cid) };
  clients.set(cid, conn);
};
hooks.onClientMessage = (cid, text) => { const c = clients.get(cid); if (c) rooms.receive(c, text); };
hooks.onClientClose = (cid) => {
  const c = clients.get(cid);
  if (!c) return;
  c.open = false;
  clients.delete(cid);
  rooms.onClose(c);
};

// A fresh page (first launch, or after the WebView renderer was restarted) knows no sockets yet:
// ask the native server to drop any old connections so phones reconnect and rejoin this page.
N.ready?.();

/** The display's own connection to the in-page room host. */
class LocalNet {
  constructor(onOpen) {
    this.listeners = new Map();
    this.conn = {
      local: true,
      open: true,
      send: (s) => queueMicrotask(() => this.deliver(JSON.parse(s))),
      close() {},
    };
    queueMicrotask(() => onOpen?.(this));
  }
  deliver(msg) {
    for (const fn of this.listeners.get('message') ?? []) fn(msg);
    for (const fn of this.listeners.get(msg.t) ?? []) fn(msg);
  }
  send(msg) { rooms.receive(this.conn, JSON.stringify(msg)); }
  on(type, fn) {
    if (!this.listeners.has(type)) this.listeners.set(type, []);
    this.listeners.get(type).push(fn);
  }
}

export const platform = {
  kind: 'android',
  phoneHost,
  lowPower: true, // TV-sized memory budgets for textures (a phone host shares RAM with the controller)
  // A phone host renders on a flagship phone GPU: allow the Ultra tier and antialiasing.
  tierCap: phoneHost ? 'ultra' : null,
  antialias: phoneHost,
  onThermal(fn) { hooks.onThermal = fn; },
  onLatencyTest(fn) { hooks.onLatencyTest = fn; },
  onScreenInfo(fn) { hooks.onScreenInfo = fn; },
  onCoursesChanged(fn) { hooks.onCoursesChanged = fn; },
  createNet: (onOpen) => new LocalNet(onOpen),
  async joinInfo(code) {
    N.setRoom(code); // advertised over network discovery so phones can find this TV
    const host = JSON.parse(N.hostInfo());
    const text = `gyrogolf://join?h=${host.ip}&p=${host.port}&r=${code}`;
    const svg = await QRCode.toString(text, { type: 'svg', margin: 1, color: { dark: '#0b2a14', light: '#ffffff' } });
    return {
      svg,
      lines: phoneHost
        ? [['Other players: open the GyroGolf app and scan', ''], ['Or enter this address', `${host.ip}:${host.port}`]]
        : [['Open the GyroGolf app on your phone and scan', ''], ['Or enter this address', `${host.ip}:${host.port}`]],
      warn: host.ip === '0.0.0.0' ? (phoneHost ? 'The phone is not on Wi-Fi.' : 'The TV is not connected to a network.') : null,
    };
  },
  listCourses: () => fetch('/api/courses').then((r) => r.json()),
  loadCourse: (id) => fetch(`/api/courses/${encodeURIComponent(id)}`).then((r) => r.json()),
  getConditions: (lat, lon) => fetchConditions(lat, lon, async (url) => (await fetch(`/proxy?url=${encodeURIComponent(url)}`)).json()),
  importerDeps: (log) => proxyImporterDeps(log),
  async saveCourse(course) {
    const meta = courseMeta(course);
    const r = N.saveCourse(course.id, JSON.stringify(course), JSON.stringify(meta));
    if (r !== 'ok') throw new Error(r);
    return meta;
  },
  async deleteCourse(id) {
    const r = N.deleteCourse(id);
    if (r !== 'ok') throw new Error(r);
  },
  canDelete: true,
  exit: () => N.exit(),
  logPerf: (o) => N.logPerf?.(JSON.stringify(o)),
  deviceInfo: () => { try { return JSON.parse(N.deviceInfo()); } catch { return {}; } },
};
