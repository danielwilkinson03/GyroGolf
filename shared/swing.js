// Swing detection from phone motion sensors.
//
// Grip: hold the phone in portrait with both hands like a club grip, the top of the phone
// pointing down at the ball and the screen facing the target (the screen is the club face).
//
// Device frame (W3C DeviceMotion): x = right edge, y = top edge, z = out of the screen.
// So the phone's y axis runs along the shaft. Rotation about y = the face opening/closing.
// Rotation about the other two axes = the swing arc itself.
//
// The detector is grip-agnostic for the arc: it learns the backswing rotation direction and
// treats the opposite direction as the downswing. Impact is the moment of peak downswing
// angular speed, which is where a real club is fastest.

const RAD = Math.PI / 180;

export const STATES = { IDLE: 'idle', SETTLING: 'settling', ADDRESS: 'address', BACKSWING: 'backswing', DOWNSWING: 'downswing' };

export class SwingDetector {
  /**
   * opts.putter: lower thresholds for a putting stroke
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
    this.faceRoll = 0; // integrated rotation about the shaft (rad)
    this.backDir = [0, 0]; // accumulated backswing arc direction in (x, z)
    this.backStart = 0;
    this.topT = 0;
    this.peak = null;
    this.lastEvent = null;
    this.backAngle = 0; // how far the club has been taken back (rad)
    this.liveSpeed = 0; // current downswing angular speed (rad/s)
  }

  /**
   * Live swing progress for a power meter: { phase, value } where value is a fraction of the
   * calibrated full swing — backswing length while going back, swing speed coming down.
   */
  progress() {
    const fullBack = this.opts.putter ? 0.35 : 2.2; // rad: a full backswing (putts: a long stroke)
    const ref = this.opts.putter ? this.opts.putterRefOmega : this.opts.refOmega;
    if (this.state === STATES.BACKSWING) return { phase: 'backswing', value: this.backAngle / fullBack };
    if (this.state === STATES.DOWNSWING) return { phase: 'downswing', value: Math.max(this.liveSpeed, this.peak?.omega ?? 0) / ref };
    if (this.state === STATES.ADDRESS) return { phase: 'address', value: 0 };
    return { phase: this.state, value: 0 };
  }

  /** Begin looking for an address position (player pressed "ready"). */
  arm() {
    this.reset();
    this.state = STATES.SETTLING;
  }

  get thresholds() {
    return this.opts.putter
      ? { still: 0.25, start: 0.35, follow: 0.5, minPeak: 0.4 }
      : { still: 0.6, start: 1.6, follow: 0.55, minPeak: 4 };
  }

  /**
   * Feed one sample: { t: ms, rx, ry, rz } with rotation rates in rad/s about device x, y, z.
   * Returns an event object when something notable happens, else null.
   */
  feed(s) {
    const dt = this.lastT == null ? 0 : Math.min(0.1, (s.t - this.lastT) / 1000);
    this.lastT = s.t;
    const th = this.thresholds;
    const arcX = s.rx, arcZ = s.rz; // components of the swing arc
    const arcMag = Math.hypot(arcX, arcZ);
    const total = Math.hypot(s.rx, s.ry, s.rz);

    switch (this.state) {
      case STATES.IDLE:
        return null;

      case STATES.SETTLING: {
        if (total < th.still) {
          if (this.stillSince == null) this.stillSince = s.t;
          if (s.t - this.stillSince > 400) {
            this.state = STATES.ADDRESS;
            this.faceRoll = 0;
            this.backDir = [0, 0];
            return { type: 'address' };
          }
        } else this.stillSince = null;
        return null;
      }

      case STATES.ADDRESS: {
        this.faceRoll += s.ry * dt;
        if (arcMag > th.start) {
          this.state = STATES.BACKSWING;
          this.backStart = s.t;
          this.backDir = [arcX, arcZ];
          return { type: 'backswing' };
        }
        // Waggles are fine; drift the roll integrator back to zero while settled.
        if (total < th.still) this.faceRoll *= 0.9;
        return null;
      }

      case STATES.BACKSWING: {
        this.faceRoll += s.ry * dt;
        const d = norm2(this.backDir);
        const along = arcX * d[0] + arcZ * d[1];
        if (along > 0) {
          this.backAngle += along * dt;
          this.backDir[0] += arcX * dt;
          this.backDir[1] += arcZ * dt;
        }
        if (along < -th.start * 0.5) {
          this.state = STATES.DOWNSWING;
          this.topT = s.t;
          this.peak = null;
          return { type: 'top' };
        }
        if (s.t - this.backStart > 4000) { this.arm(); return { type: 'timeout' }; }
        return null;
      }

      case STATES.DOWNSWING: {
        this.faceRoll += s.ry * dt;
        const d = norm2(this.backDir);
        const along = -(arcX * d[0] + arcZ * d[1]); // downswing speed (positive)
        this.liveSpeed = along;
        if (!this.peak || along > this.peak.omega) {
          // Path: how far the arc's rotation axis is twisted away from the backswing plane.
          const perp = arcX * -d[1] + arcZ * d[0];
          this.peak = { omega: along, t: s.t, perp, faceRoll: this.faceRoll };
        }
        const follow = this.peak.omega > th.minPeak && along < this.peak.omega * th.follow;
        const timeout = s.t - this.topT > 1500;
        if (follow || timeout) {
          const result = this.peak.omega > th.minPeak ? this.computeResult() : null;
          this.state = STATES.IDLE;
          return result ? { type: 'swing', swing: result } : { type: 'whiff' };
        }
        return null;
      }
    }
    return null;
  }

  computeResult() {
    const p = this.peak;
    const mirror = this.opts.leftHanded ? -1 : 1;
    const backMs = this.topT - this.backStart;
    const downMs = p.t - this.topT;
    const tempo = downMs > 0 ? backMs / downMs : 3;
    // Face: degrees open (+) or closed (-) relative to address, clamped to a sane range.
    const faceAngle = clamp((p.faceRoll / RAD) * mirror, -25, 25);
    const path = clamp(Math.atan2(p.perp, p.omega) / RAD * mirror, -15, 15);
    const ref = this.opts.putter ? this.opts.putterRefOmega : this.opts.refOmega;
    const power = p.omega / ref; // 1.0 = calibrated full swing
    // Good tempo (around 3:1 for full swings, 2:1 for putts) gives a centred strike.
    const idealTempo = this.opts.putter ? 2 : 3;
    const strike = clamp(1 - Math.abs(Math.log(tempo / idealTempo)) * 0.35, 0.55, 1);
    return { peakOmega: p.omega, power, faceAngle, path, tempo, strike, backMs, downMs };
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

function norm2(v) {
  const l = Math.hypot(v[0], v[1]) || 1;
  return [v[0] / l, v[1] / l];
}
function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
