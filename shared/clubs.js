// Club catalogue. Reference numbers are PGA Tour TrackMan averages:
// clubSpeed and ballSpeed in m/s, launch in degrees, spin in rpm.
// They are used to scale a player's measured swing into realistic launch conditions.

const MPH = 0.44704;

export const CLUBS = [
  { id: 'DR', name: 'Driver', loft: 10.5, lengthM: 1.15, clubSpeed: 113 * MPH, ballSpeed: 167 * MPH, launch: 10.9, spin: 2686 },
  { id: '3W', name: '3 Wood', loft: 15, lengthM: 1.08, clubSpeed: 107 * MPH, ballSpeed: 158 * MPH, launch: 9.2, spin: 3655 },
  { id: '5W', name: '5 Wood', loft: 18, lengthM: 1.06, clubSpeed: 103 * MPH, ballSpeed: 152 * MPH, launch: 9.4, spin: 4350 },
  { id: '4H', name: '4 Hybrid', loft: 22, lengthM: 1.02, clubSpeed: 100 * MPH, ballSpeed: 146 * MPH, launch: 10.2, spin: 4437 },
  { id: '4I', name: '4 Iron', loft: 22, lengthM: 0.99, clubSpeed: 96 * MPH, ballSpeed: 137 * MPH, launch: 11.0, spin: 4836 },
  { id: '5I', name: '5 Iron', loft: 25, lengthM: 0.98, clubSpeed: 94 * MPH, ballSpeed: 132 * MPH, launch: 12.1, spin: 5361 },
  { id: '6I', name: '6 Iron', loft: 28, lengthM: 0.96, clubSpeed: 92 * MPH, ballSpeed: 127 * MPH, launch: 14.1, spin: 6231 },
  { id: '7I', name: '7 Iron', loft: 32, lengthM: 0.95, clubSpeed: 90 * MPH, ballSpeed: 120 * MPH, launch: 16.3, spin: 7097 },
  { id: '8I', name: '8 Iron', loft: 36, lengthM: 0.93, clubSpeed: 87 * MPH, ballSpeed: 115 * MPH, launch: 18.1, spin: 7998 },
  { id: '9I', name: '9 Iron', loft: 40, lengthM: 0.92, clubSpeed: 85 * MPH, ballSpeed: 109 * MPH, launch: 20.4, spin: 8647 },
  { id: 'PW', name: 'Pitching Wedge', loft: 45, lengthM: 0.91, clubSpeed: 83 * MPH, ballSpeed: 102 * MPH, launch: 24.2, spin: 9304 },
  { id: 'GW', name: 'Gap Wedge', loft: 50, lengthM: 0.90, clubSpeed: 80 * MPH, ballSpeed: 94 * MPH, launch: 27.5, spin: 9800 },
  { id: 'SW', name: 'Sand Wedge', loft: 56, lengthM: 0.89, clubSpeed: 77 * MPH, ballSpeed: 85 * MPH, launch: 31, spin: 10200 },
  { id: 'LW', name: 'Lob Wedge', loft: 60, lengthM: 0.88, clubSpeed: 74 * MPH, ballSpeed: 76 * MPH, launch: 34, spin: 10500 },
  { id: 'PT', name: 'Putter', loft: 3, lengthM: 0.86, clubSpeed: 3, ballSpeed: 4.5, launch: 1.5, spin: 0, putter: true },
];

export const CLUB_BY_ID = Object.fromEntries(CLUBS.map((c) => [c.id, c]));

const DEG = Math.PI / 180;

/**
 * Turn a measured swing into ball launch conditions.
 * swing: { clubSpeed (m/s), faceAngle (deg, + = open/right), path (deg, + = in-to-out/right),
 *          attack (deg, optional), strike (0..1 centredness, optional) }
 * lie: surface the ball sits on — affects speed, spin and launch.
 * Returns { speed, launchDeg, azimuthDeg (relative to aim, + = right), spinRpm, spinAxisDeg (+ = curves right) }
 */
export function launchFromSwing(club, swing, lie = 'fairway') {
  const strike = swing.strike ?? 1;
  const ratio = swing.clubSpeed / club.clubSpeed; // how hard relative to tour reference
  const smash = (club.ballSpeed / club.clubSpeed) * (0.88 + 0.12 * strike);
  let speed = swing.clubSpeed * smash;
  let launchDeg = club.launch + (swing.attack ?? 0) * 0.3 + (swing.faceAngle ?? 0) * 0.0;
  let spinRpm = club.spin * Math.min(1.25, Math.max(0.35, ratio)) ** 0.85;

  const lieFx = LIE_EFFECTS[lie] ?? LIE_EFFECTS.fairway;
  const lk = swing.lieK ?? 1; // difficulty: 1 = full lie effects, smaller = more forgiving
  if (!club.putter) {
    speed *= 1 - (1 - lieFx.speed) * lk;
    spinRpm *= 1 - (1 - lieFx.spin) * lk;
    launchDeg += lieFx.launch * lk;
    if (club.id === 'DR' && lie !== 'tee') speed *= 0.93; // driver off the deck
  } else {
    speed *= lie === 'green' || lie === 'fringe' ? 1 : lie === 'fairway' ? 0.85 : 0.6;
  }

  // D-plane: start direction is mostly the face; curvature comes from face-to-path.
  const face = swing.faceAngle ?? 0;
  const path = swing.path ?? 0;
  let azimuthDeg = club.putter ? face * 0.9 + path * 0.1 : face * 0.75 + path * 0.25;
  const faceToPath = face - path;
  // Spin axis tilt grows with face-to-path and is stronger with less loft.
  let spinAxisDeg = club.putter ? 0 : faceToPath * (2.2 - club.loft / 60);

  // Intentional shot shaping (from the aim screen): what a player does by changing setup.
  const sh = swing.shape;
  if (sh && !club.putter) {
    const curve = clampN(sh.curve), height = clampN(sh.height), spin = clampN(sh.spin);
    // Curve: negative = right-to-left (a draw for right-handers). Start it the other side of the
    // target and tilt the spin axis so it bends back; less effect with lofted clubs.
    const shapeK = 2.2 - club.loft / 60;
    spinAxisDeg += curve * 7 * shapeK;
    azimuthDeg -= curve * 2.6;
    // Height: ball position / shaft lean. Higher launch + a little more spin, or a lower punch.
    launchDeg += height * (club.loft < 20 ? 2 : 3.5);
    spinRpm *= 1 + height * 0.12;
    speed *= 1 - Math.abs(height) * 0.015;
    // Spin: more (zip / check) or less (release / run-out).
    spinRpm *= 1 + spin * 0.3;
    launchDeg -= spin * 0.7;
  }
  spinAxisDeg = Math.max(-45, Math.min(45, spinAxisDeg));
  launchDeg = Math.max(club.putter ? 0 : 1, launchDeg);

  return { speed, launchDeg, azimuthDeg, spinRpm, spinAxisDeg };
}

const clampN = (v) => Math.max(-1, Math.min(1, Number(v) || 0));

export const LIE_EFFECTS = {
  tee: { speed: 1.0, spin: 1.0, launch: 0 },
  fairway: { speed: 1.0, spin: 1.0, launch: 0 },
  fringe: { speed: 0.98, spin: 0.95, launch: 0 },
  green: { speed: 0.98, spin: 0.95, launch: 0 },
  rough: { speed: 0.9, spin: 0.7, launch: 1 },
  deep_rough: { speed: 0.72, spin: 0.5, launch: 3 },
  bunker: { speed: 0.78, spin: 0.75, launch: 2 },
  woods: { speed: 0.65, spin: 0.6, launch: 2 },
  path: { speed: 0.97, spin: 0.9, launch: 0 },
};

/** Rough full-swing carry in metres at tour speed, for the caddie's club suggestion. */
export const NOMINAL_CARRY_M = {
  DR: 251, '3W': 222, '5W': 210, '4H': 206, '4I': 186, '5I': 177, '6I': 167, '7I': 157,
  '8I': 146, '9I': 135, PW: 124, GW: 110, SW: 95, LW: 80, PT: 0,
};

export { DEG };
