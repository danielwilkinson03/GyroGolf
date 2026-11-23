// Swing detection from the phone's gyroscope.
//
// Grip: hold the phone in portrait with both hands like a club grip, the top of the phone
// pointing down at the ball and the screen facing the target (the screen is the club face).
//
// Device frame (W3C DeviceMotion / Android sensors): x = right edge, y = top edge, z = out of the
// screen. The phone's y axis runs along the shaft.
//
// How it works (3D, so the forearm rolling the phone over through impact doesn't fool it):
//  1. At address (held still) the pose is the reference frame "A" and the gyro bias is measured.
//  2. Every sample's rotation is integrated into a quaternion q: phone orientation relative to A.
//  3. The shaft direction is s = q·ŷ. Once the takeaway is clearly under way, the swing plane is
//     learned (normal n = ŷ × s). The club angle φ is the signed angle of s from ŷ in that plane —
//     roll about the shaft (face rotation) doesn't change it.
//  4. Top = where φ peaks. Impact = where φ comes back through 0 (club back at the ball).
//     Club speed = angular speed perpendicular to the shaft at that moment.
//  5. Face = twist about the shaft at impact relative to address. Path = club-head direction through
//     impact relative to the reverse of the takeaway direction (both in the address frame): coming
//     "over the top" of the backswing plane reads out-to-in. Neither depends on how the phone is
//     turned in the hands.
// A backswing only counts once motion is sustained, waggles are ignored, and if the real takeaway
// goes the other way from a fidget the direction is re-learned.

const RAD = Math.PI / 180;

export const STATES = { IDLE: 'idle', SETTLING: 'settling', ADDRESS: 'address', BACKSWING: 'backswing', DOWNSWING: 'downswing' };

export class SwingDetector {
  /**
   * opts.putter: thresholds for a putting stroke
   * opts.leftHanded: mirror face/path signs
   * opts.refOmega: angular speed (rad/s) that counts as a 100% full swing (from calibration)
   */
  constructor(opts = {}) {
    this.opts = { putter: false, leftHanded: false, refOmega: 26, putterRefOmega: 2.2, ...opts };
    this.reset();
  }

  setOptions(o) { Object.assign(this.opts, o); }

  reset() {
    this.state = STATES.IDLE;
    this.stillSince = null;
    this.lastT = null;
    this.bias = [0, 0, 0];
    this.biasAcc = null;
    this.toAddressVars();
    this.liveSpeed = 0;
    this.impact = null;
  }

  toAddressVars() {
    this.q = [1, 0, 0, 0];
    this.n = null; // swing-plane normal in the address frame
    this.phi = 0;
    this.top = 0;
    this.topT = 0;
    this.backAngle = 0;
    this.moveMs = 0;
  }

  /** Begin looking for an address position (player pressed "ready"). */
  arm() {
    this.reset();
    this.state = STATES.SETTLING;
  }

  get thresholds() {
    // still: rad/s that counts as holding still; start: speed perpendicular to the shaft that,
    // sustained for sustainMs, begins a takeaway; minBack: smallest backswing (rad) that counts as
    // a swing rather than a waggle; minImpact: slowest club rotation at impact that hits the ball.
    return this.opts.putter
      ? { still: 0.2, start: 0.18, sustainMs: 60, minBack: 0.05, minImpact: 0.12, fullBack: 0.35 }
      : { still: 0.5, start: 1.2, sustainMs: 90, minBack: 0.35, minImpact: 2.0, fullBack: 2.2 };
  }

  /**
   * Live swing progress for a power meter: { phase, value } where value is a fraction of the
   * calibrated full swing — backswing length while going back, swing speed coming down.
   */
  progress() {
    const th = this.thresholds;
    const ref = this.opts.putter ? this.opts.putterRefOmega : this.opts.refOmega;
    if (this.state === STATES.BACKSWING) return { phase: 'backswing', value: this.top / th.fullBack };
    if (this.state === STATES.DOWNSWING) return { phase: 'downswing', value: (this.impact ? this.impact.omega : Math.max(0, this.liveSpeed)) / ref };
    if (this.state === STATES.ADDRESS) return { phase: 'address', value: 0 };
    return { phase: this.state, value: 0 };
  }

  /**
   * Feed one sample: { t: ms, rx, ry, rz } with rotation rates in rad/s about device x, y, z.
   * Returns an event object when something notable happens, else null.
   */
  feed(s) {
    const dt = this.lastT == null ? 0 : Math.max(0, Math.min(0.05, (s.t - this.lastT) / 1000));
    this.lastT = s.t;
    const th = this.thresholds;
    const raw = [s.rx, s.ry, s.rz];
    const total = Math.hypot(raw[0], raw[1], raw[2]);

    if (this.state === STATES.IDLE) return null;

    if (this.state === STATES.SETTLING) {
      if (total < th.still * 1.5) {
        if (this.stillSince == null) { this.stillSince = s.t; this.biasAcc = [0, 0, 0, 0]; }
        this.biasAcc[0] += raw[0]; this.biasAcc[1] += raw[1]; this.biasAcc[2] += raw[2]; this.biasAcc[3]++;
        if (s.t - this.stillSince > 400) {
          const n = this.biasAcc[3];
          this.bias = [this.biasAcc[0] / n, this.biasAcc[1] / n, this.biasAcc[2] / n];
          this.state = STATES.ADDRESS;
          this.toAddressVars();
          return { type: 'address' };
        }
      } else this.stillSince = null;
      return null;
    }

    // Bias-corrected rates; integrate orientation.
    const w = [raw[0] - this.bias[0], raw[1] - this.bias[1], raw[2] - this.bias[2]];
    const perp = Math.hypot(w[0], w[2]); // rotation that moves the club head (not roll about the shaft)
    const prevQ = this.q;
    this.integrate(w, dt);
    const sv = qrot(this.q, [0, 1, 0]); // shaft direction in the address frame
    const dev = Math.acos(clamp(sv[1], -1, 1)); // unsigned angle from address

    switch (this.state) {
      case STATES.ADDRESS: {
        // Holding still: keep re-zeroing so the address pose (and the reference frame) stays current.
        if (total < th.still && dev < 0.12) { this.q = [1, 0, 0, 0]; this.moveMs = 0; return null; }
        this.moveMs = perp > th.start ? this.moveMs + dt * 1000 : 0;
        if (this.moveMs >= th.sustainMs && dev > (this.opts.putter ? 0.015 : 0.06)) {
          this.state = STATES.BACKSWING;
          this.backStart = s.t - this.moveMs;
          this.n = norm3(cross([0, 1, 0], sv));
          this.phi = this.signedAngle(sv);
          this.top = this.phi;
          this.topT = s.t;
          this.takeaway = horiz(cross(qrot(this.q, w), sv)); // club-head direction going back
          return { type: 'backswing' };
        }
        return null;
      }

      case STATES.BACKSWING: {
        this.phi = this.unwrap(this.signedAngle(sv));
        if (this.top < th.minBack && this.phi < -Math.max(0.08, this.top)) {
          // A fidget went one way, the real takeaway the other: flip the plane.
          this.n = [-this.n[0], -this.n[1], -this.n[2]];
          this.takeaway = horiz(cross(qrot(this.q, w), sv));
          this.phi = -this.phi;
          this.top = this.phi;
          this.topT = s.t;
          this.backStart = s.t;
        }
        if (this.phi > this.top) {
          this.top = this.phi; this.topT = s.t;
          // Refine the plane from the takeaway itself while it's still short.
          if (this.top < 1.2) this.n = norm3(cross([0, 1, 0], sv));
        }
        this.backAngle = this.top;
        const back = Math.max(0.03, this.top * 0.15);
        if (this.top >= th.minBack && this.phi < this.top - back) {
          this.state = STATES.DOWNSWING;
          this.impact = null;
          this.liveSpeed = 0;
          return { type: 'top' };
        }
        // A waggle that came back and settled: still at address.
        if (this.top < th.minBack && dev < 0.05 && total < th.still) {
          this.state = STATES.ADDRESS;
          this.toAddressVars();
          return null;
        }
        if (s.t - this.backStart > 5000) { this.arm(); return { type: 'timeout' }; }
        return null;
      }

      case STATES.DOWNSWING: {
        const prev = this.phi;
        this.phi = this.unwrap(this.signedAngle(sv));
        this.liveSpeed = perp;
        if (!this.impact) {
          if (prev > 0 && this.phi <= 0) {
            // Club back at the ball: impact. Interpolate the moment between the two samples.
            const f = prev / Math.max(1e-6, prev - this.phi);
            // The phone is still rolling fast here, so take the pose at the exact crossing, not at
            // the sample after it (5 ms of forearm roll is several degrees of face).
            this.impact = { omega: perp, t: s.t - dt * 1000 * (1 - f), q: nlerp(prevQ, this.q, f), w: [...w] };
          }
        } else if (s.t - this.impact.t < 25 && perp > this.impact.omega) {
          this.impact.omega = perp; // allow for sensor noise right at impact
        }
        if (this.impact) {
          const deepFollow = this.phi < -Math.min(0.6, this.top * 0.4);
          const stopped = perp < this.impact.omega * 0.25;
          if (deepFollow || stopped || s.t - this.impact.t > 500) {
            this.state = STATES.IDLE;
            if (this.impact.omega < th.minImpact) return { type: 'whiff' };
            return { type: 'swing', swing: this.computeResult() };
          }
        } else if (s.t - this.topT > 2000) {
          this.state = STATES.IDLE; // never came back through the ball
          return { type: 'whiff' };
        }
        return null;
      }
    }
    return null;
  }

  integrate(w, dt) {
    const a = Math.hypot(w[0], w[1], w[2]) * dt;
    if (a < 1e-9) return;
    const k = Math.sin(a / 2) / (a / dt);
    this.q = qnorm(qmul(this.q, [Math.cos(a / 2), w[0] * k, w[1] * k, w[2] * k]));
  }

  /** Signed angle of the shaft from address within the learned swing plane. */
  signedAngle(sv) {
    const c = cross([0, 1, 0], sv);
    return Math.atan2(dot(c, this.n), sv[1]);
  }

  /** Keep φ continuous past ±180° (a full backswing can go over the top). */
  unwrap(a) {
    let x = a;
    while (x - this.phi > Math.PI) x -= 2 * Math.PI;
    while (x - this.phi < -Math.PI) x += 2 * Math.PI;
    return x;
  }

  computeResult() {
    const p = this.impact;
    const mirror = this.opts.leftHanded ? -1 : 1;
    const backMs = this.topT - this.backStart;
    const downMs = p.t - this.topT;
    const tempo = downMs > 0 ? backMs / downMs : 3;
    // Face: twist about the shaft (body y) relative to address.
    const twist = 2 * Math.atan2(p.q[2], p.q[0]);
    const faceAngle = clamp((wrapPi(twist) / RAD) * mirror, -25, 25);
    // Path: club-head direction through impact vs straight back down the takeaway line.
    const s = qrot(p.q, [0, 1, 0]);
    const v = horiz(cross(qrot(p.q, p.w), s));
    const back = [-this.takeaway[0], -this.takeaway[1], -this.takeaway[2]];
    const path = clamp((Math.atan2(dot([0, 1, 0], cross(back, v)), dot(back, v)) / RAD) * mirror, -15, 15);
    const ref = this.opts.putter ? this.opts.putterRefOmega : this.opts.refOmega;
    const power = p.omega / ref; // 1.0 = calibrated full swing
    const idealTempo = this.opts.putter ? 2 : 3;
    const strike = clamp(1 - Math.abs(Math.log(tempo / idealTempo)) * 0.35, 0.55, 1);
    return { peakOmega: p.omega, power, faceAngle, path, tempo, strike, backMs, downMs, backAngle: this.top };
  }
}

/** Map a detector result to club head speed for a given club. */
export function clubSpeedFor(club, swing, playerPower = 1) {
  if (club.putter) {
    // Pendulum putting stroke: speed comes straight from the measured rotation.
    return Math.min(9, swing.peakOmega * 0.9);
  }
  // Full shots: power 1.0 ≈ the player's calibrated full swing. Overswinging gives a bit more,
  // but with diminishing returns (and the strike quality suffers via tempo).
  const p = swing.power <= 1 ? swing.power : 1 + (1 - Math.exp(-(swing.power - 1) * 2)) * 0.12;
  return club.clubSpeed * playerPower * p;
}

// ---------- small vector / quaternion helpers ([w, x, y, z]) ----------
export function qmul(a, b) {
  return [
    a[0] * b[0] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3],
    a[0] * b[1] + a[1] * b[0] + a[2] * b[3] - a[3] * b[2],
    a[0] * b[2] - a[1] * b[3] + a[2] * b[0] + a[3] * b[1],
    a[0] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[0],
  ];
}
function nlerp(a, b, f) {
  const sgn = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3] < 0 ? -1 : 1;
  return qnorm([a[0] + (sgn * b[0] - a[0]) * f, a[1] + (sgn * b[1] - a[1]) * f, a[2] + (sgn * b[2] - a[2]) * f, a[3] + (sgn * b[3] - a[3]) * f]);
}
export function qnorm(q) { const l = Math.hypot(q[0], q[1], q[2], q[3]) || 1; return [q[0] / l, q[1] / l, q[2] / l, q[3] / l]; }
export function qrot(q, v) {
  const r = qmul(qmul(q, [0, v[0], v[1], v[2]]), [q[0], -q[1], -q[2], -q[3]]);
  return [r[1], r[2], r[3]];
}
export function qaxis(axis, angle) { const s = Math.sin(angle / 2); return [Math.cos(angle / 2), axis[0] * s, axis[1] * s, axis[2] * s]; }
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
/** Direction projected onto the address "ground" plane (perpendicular to the address shaft), unit. */
function horiz(v) { return norm3([v[0], 0, v[2]]); }
function norm3(v) { const l = Math.hypot(v[0], v[1], v[2]) || 1; return [v[0] / l, v[1] / l, v[2] / l]; }
function wrapPi(a) { while (a > Math.PI) a -= 2 * Math.PI; while (a < -Math.PI) a += 2 * Math.PI; return a; }
function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
