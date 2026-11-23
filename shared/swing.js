// Swing detection from phone motion sensors.
//
// Grip: hold the phone in portrait with both hands like a club grip, the top of the phone
// pointing down at the ball and the screen facing the target (the screen is the club face).
//
// Device frame (W3C DeviceMotion): x = right edge, y = top edge, z = out of the screen.
// So the phone's y axis runs along the shaft. Rotation about y = the face opening/closing.
// Rotation about the other two axes = the swing arc itself.
//
// The detector is grip-agnostic for the arc: it learns the swing plane from the takeaway, then
// tracks the club's angle along it. Impact is where the club returns to its address angle.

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
    if (this.state === STATES.DOWNSWING) return { phase: 'downswing', value: (this.impact ? this.impact.omega : Math.max(0, this.liveSpeed)) / ref };
    if (this.state === STATES.ADDRESS) return { phase: 'address', value: 0 };
    return { phase: this.state, value: 0 };
  }

  /** Begin looking for an address position (player pressed "ready"). */
  arm() {
    this.reset();
    this.state = STATES.SETTLING;
  }

  get thresholds() {
    // still: rad/s to count as "at address"; start: speed that begins the takeaway;
    // minBack: smallest backswing (rad) that counts as a swing rather than a waggle;
    // minImpact: slowest club rotation at impact that still hits the ball.
    return this.opts.putter
      ? { still: 0.25, start: 0.2, minBack: 0.04, minImpact: 0.12 }
      : { still: 0.6, start: 0.7, minBack: 0.25, minImpact: 0.8 };
  }

  /**
   * Feed one sample: { t: ms, rx, ry, rz } with rotation rates in rad/s about device x, y, z.
   * Returns an event object when something notable happens, else null.
   *
   * The swing is tracked by club ANGLE, not speed: rotation along the swing arc is integrated from
   * address. The top is where that angle peaks; impact is where the club comes back through the
   * address angle (like a real club meeting the ball), and the speed there is the club speed. The
   * swing only finishes once the club is well into the follow-through, so speed dips in the
   * downswing, wrist hinge or a slow chip can't end it early.
   */
  feed(s) {
    const dt = this.lastT == null ? 0 : Math.max(0, Math.min(0.1, (s.t - this.lastT) / 1000));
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
            this.toAddress();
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
          this.backDir = [arcX * dt, arcZ * dt];
          this.axis = norm2([arcX, arcZ]);
          this.theta = 0;
          this.topTheta = 0;
          this.topT = s.t;
          return { type: 'backswing' };
        }
        // Waggles are fine; drift the roll integrator back to zero while settled.
        if (total < th.still) this.faceRoll *= 0.9;
        return null;
      }

      case STATES.BACKSWING: {
        this.faceRoll += s.ry * dt;
        const w = arcX * this.axis[0] + arcZ * this.axis[1];
        this.theta += w * dt;
        if (w > 0) {
          // Refine the swing-plane axis from the takeaway itself.
          this.backDir[0] += arcX * dt;
          this.backDir[1] += arcZ * dt;
          this.axis = norm2(this.backDir);
        }
        if (this.theta > this.topTheta) { this.topTheta = this.theta; this.topT = s.t; }
        this.backAngle = this.topTheta;
        // Clearly on the way back down from a real backswing -> downswing.
        const back = Math.max(0.03, this.topTheta * 0.2);
        if (this.topTheta >= th.minBack && this.theta < this.topTheta - back && w < 0) {
          this.state = STATES.DOWNSWING;
          this.impact = null;
          this.downPeak = 0;
          return { type: 'top' };
        }
        // A small waggle that came back: still at address.
        if (this.topTheta < th.minBack && this.theta <= this.topTheta * 0.3 && total < th.start) {
          this.toAddress();
          return null;
        }
        if (s.t - this.backStart > 4000) { this.arm(); return { type: 'timeout' }; }
        return null;
      }

      case STATES.DOWNSWING: {
        const w = -(arcX * this.axis[0] + arcZ * this.axis[1]); // downswing speed (positive)
        this.liveSpeed = w;
        this.downPeak = Math.max(this.downPeak, w);
        const prevTheta = this.theta;
        this.theta -= w * dt;
        if (!this.impact) {
          this.faceRoll += s.ry * dt;
          if (this.theta <= 0 && prevTheta > 0) {
            // Club back at the address angle: impact. Interpolate the exact moment.
            const f = prevTheta / Math.max(1e-6, prevTheta - this.theta);
            const perp = arcX * -this.axis[1] + arcZ * this.axis[0];
            this.impact = { omega: w, t: (this.lastT - dt * 1000) + f * dt * 1000, perp, faceRoll: this.faceRoll };
          }
        } else if (s.t - this.impact.t < 25 && w > this.impact.omega) {
          this.impact.omega = w; // allow for sensor noise right at impact
        }
        if (this.impact) {
          const deepFollow = this.theta < -Math.min(0.6, this.topTheta * 0.4);
          const stopped = w < this.impact.omega * 0.25;
          if (deepFollow || stopped || s.t - this.impact.t > 500) {
            this.state = STATES.IDLE;
            if (this.impact.omega < th.minImpact) return { type: 'whiff' };
            return { type: 'swing', swing: this.computeResult() };
          }
        } else if (s.t - this.topT > 1800) {
          // Never came back through the ball (stopped short).
          this.state = STATES.IDLE;
          return { type: 'whiff' };
        }
        return null;
      }
    }
    return null;
  }

  toAddress() {
    this.state = STATES.ADDRESS;
    this.faceRoll = 0;
    this.backDir = [0, 0];
    this.theta = 0;
    this.topTheta = 0;
    this.backAngle = 0;
  }

  computeResult() {
    const p = this.impact;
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
    return { peakOmega: p.omega, power, faceAngle, path, tempo, strike, backMs, downMs, backAngle: this.topTheta };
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
