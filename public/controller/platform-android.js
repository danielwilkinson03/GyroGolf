// Controller platform for the Android phone app. The Kotlin shell provides window.GyroNative:
//   connect(url), send(text), disconnect(), startGyro(), stopGyro(), vibrate(ms),
//   scanQr(), startDiscovery(), stopDiscovery(), initialLink(), appVersion()
// and calls window.__ggNative.onOpen/onMessage/onClose/onGyro/onQr/onDiscovered/onLink.

const N = window.GyroNative;
const hooks = (window.__ggNative = window.__ggNative ?? {});

/** Net-compatible client whose socket lives in Kotlin (plain ws:// on the LAN). */
class NativeNet extends EventTarget {
  constructor(onOpen) {
    super();
    this.onOpen = onOpen;
    this.queue = [];
    this.isOpen = false;
    this.url = null;
    hooks.onOpen = () => {
      this.isOpen = true;
      this.emit('status', 'open');
      this.onOpen?.(this);
      for (const m of this.queue.splice(0)) this.send(m);
    };
    hooks.onMessage = (text) => {
      let msg;
      try { msg = JSON.parse(text); } catch { return; }
      this.emit('message', msg);
      this.emit(msg.t, msg);
    };
    hooks.onClose = () => {
      const was = this.isOpen;
      this.isOpen = false;
      this.emit('status', 'closed');
      if (this.url) setTimeout(() => this.url && !this.isOpen && N.connect(this.url), was ? 500 : 2000);
    };
  }
  get connected() { return this.isOpen; }
  emit(type, detail) { this.dispatchEvent(new CustomEvent(type, { detail })); }
  /** Point at a TV and connect (or reconnect). */
  connectTo(host, port) {
    const url = `ws://${host}:${port}/ws`;
    if (url === this.url && this.isOpen) return;
    this.url = url;
    this.isOpen = false;
    N.connect(url);
  }
  /** Forget the current game (e.g. this phone stopped hosting it). */
  disconnect() { this.url = null; this.isOpen = false; N.disconnect(); }
  send(msg) {
    if (this.isOpen) N.send(JSON.stringify(msg));
    else this.queue.push(msg);
  }
  on(type, fn) { this.addEventListener(type, (e) => fn(e.detail)); }
}

let gyroCb = null;
hooks.onGyro = (flat) => {
  // Batches of [t_ms, rx, ry, rz, t_ms, rx, ry, rz, …] from SensorManager at ~200 Hz.
  if (!gyroCb) return;
  for (let i = 0; i + 3 < flat.length; i += 4) gyroCb({ t: flat[i], rx: flat[i + 1], ry: flat[i + 2], rz: flat[i + 3] });
};

export const platform = {
  kind: 'android',
  createNet: (onOpen) => new NativeNet(onOpen),
  async startSensors(onSample) {
    gyroCb = onSample;
    const ok = N.startGyro();
    return ok ? `native gyroscope (${N.gyroInfo()})` : null;
  },
  vibrate(p) {
    const ms = Array.isArray(p) ? p.reduce((a, b) => a + b, 0) : p;
    N.vibrate(Math.max(1, Math.min(500, ms | 0)));
  },
  async keepAwake() { /* FLAG_KEEP_SCREEN_ON is set natively */ },

  canScan: true,
  canDiscover: true,
  needsAddress: true,
  scanQr() { N.scanQr(); },
  onQr(fn) { hooks.onQr = fn; },
  startDiscovery(fn) { hooks.onDiscovered = fn; N.startDiscovery(); },
  stopDiscovery() { N.stopDiscovery(); },
  initialLink() { return N.initialLink() || null; },
  onLink(fn) { hooks.onLink = fn; },
  version: () => N.appVersion(),
  prefsBackup: { get: () => N.loadPrefs?.() || null, set: (s) => N.savePrefs?.(s) },

  // Hosting: this phone runs + renders the game and streams it to a TV running the GyroGolf TV app.
  canHost: typeof N.startHost === 'function',
  findScreens(fn) { hooks.onScreenFound = (j) => fn(typeof j === 'string' ? JSON.parse(j) : j); N.findScreens(); },
  stopFindScreens() { N.stopFindScreens?.(); },
  startHost(host, port) { N.startHost(host, port); },
  stopHost() { N.stopHost(); },
  isHosting: () => N.isHosting?.() ?? false,
  latencyTest(on) { N.latencyTest?.(!!on); },
  onHostState(fn) { hooks.onHostState = (j) => fn(JSON.parse(j)); },
  onHostRoom(fn) { hooks.onHostRoom = (j) => fn(JSON.parse(j)); },
  onHostStats(fn) { hooks.onHostStats = (j) => fn(JSON.parse(j)); },
  deviceName: () => N.deviceName?.() ?? 'android',
  /** Save a recording to the app's files (adb-pullable) and open the share sheet. Returns where. */
  saveRecording: (name, json) => N.saveRecording?.(name, json) || null,
};

/** Parse gyrogolf://join?h=IP&p=PORT&r=ROOM */
export function parseJoinLink(text) {
  try {
    const u = new URL(text);
    if (u.protocol !== 'gyrogolf:') return null;
    const h = u.searchParams.get('h'), p = Number(u.searchParams.get('p')), r = u.searchParams.get('r');
    if (!h || !p) return null;
    return { host: h, port: p, room: (r ?? '').toUpperCase() };
  } catch {
    return null;
  }
}
