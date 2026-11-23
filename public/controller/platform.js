// Controller platform: phone browser talking to the Node server (web mode).
// The Android phone build swaps this for platform-android.js (see scripts/build-web.mjs).

import { Net } from '/common/net.js';

const DEG = Math.PI / 180;

export const platform = {
  kind: 'web',
  createNet: (onOpen) => new Net(onOpen),

  /** Start the gyroscope. Calls onSample({ t ms, rx, ry, rz rad/s }). Resolves to a sensor name or null. */
  async startSensors(onSample) {
    // iOS 13+: explicit permission from a user gesture.
    try {
      if (typeof DeviceMotionEvent !== 'undefined' && typeof DeviceMotionEvent.requestPermission === 'function') {
        const r = await DeviceMotionEvent.requestPermission();
        if (r !== 'granted') return null;
      }
    } catch (e) { console.warn(e); }
    // Prefer the Generic Sensor API (Android Chrome) for a higher sample rate.
    if ('Gyroscope' in window) {
      try {
        const gyro = new window.Gyroscope({ frequency: 120 });
        await new Promise((res, rej) => {
          let first = true;
          gyro.addEventListener('reading', () => {
            if (first) { first = false; res(); }
            onSample({ t: performance.now(), rx: gyro.x, ry: gyro.y, rz: gyro.z });
          });
          gyro.addEventListener('error', (e) => rej(e.error));
          gyro.start();
          setTimeout(() => rej(new Error('no gyro readings')), 1500);
        });
        return 'gyroscope';
      } catch (e) { console.warn('Gyroscope API unavailable:', e?.message ?? e); }
    }
    return new Promise((resolve) => {
      let got = false;
      window.addEventListener('devicemotion', (e) => {
        const r = e.rotationRate;
        if (!r || r.alpha == null) return;
        if (!got) { got = true; resolve('devicemotion'); }
        // rotationRate is deg/s: beta = about x, gamma = about y, alpha = about z.
        onSample({ t: performance.now(), rx: r.beta * DEG, ry: r.gamma * DEG, rz: r.alpha * DEG });
      });
      setTimeout(() => { if (!got) resolve(null); }, 2000);
    });
  },

  vibrate(p) { try { navigator.vibrate?.(p); } catch { /* iOS has no vibration API */ } },

  async keepAwake() {
    try { await navigator.wakeLock?.request('screen'); } catch { /* not supported */ }
  },

  // Native-only features.
  canScan: false,
  canDiscover: false,
  needsAddress: false,
};

export function parseJoinLink() { return null; }
