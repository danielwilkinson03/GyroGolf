// Difficulty levels: how forgiving the swing is, how much the wind and lie matter, and how much help
// you get on the greens. Applied on the display, so every phone plays the same game.

export const DIFFICULTY = {
  // A fun round: big misses are tamed, small ones vanish. Not an aimbot — power is still yours.
  easy: { label: 'Easy', faceScale: 0.3, faceDead: 3, faceCap: 6, pathScale: 0.3, pathDead: 3, pathCap: 6, strike: 0.3, wind: 0.5, lie: 0.4, slopeArrows: true, puttTarget: true, puttLine: true },
  normal: { label: 'Normal', faceScale: 0.55, faceDead: 2, faceCap: 12, pathScale: 0.55, pathDead: 2, pathCap: 12, strike: 0.6, wind: 0.8, lie: 0.75, slopeArrows: true, puttTarget: true, puttLine: false },
  // Your swing as measured, full wind, full lie penalties, no reads on the green. Path is the one
  // exception: the phone moves with the hands, and the hands' path through impact reads ~1.5–2× the
  // club head's (recordings: ±6–15° between similar drives vs ±3–6° for real golfers), so 0.6.
  pro: { label: 'Pro', faceScale: 1, faceDead: 0, faceCap: 25, pathScale: 0.6, pathDead: 0, pathCap: 25, strike: 1, wind: 1, lie: 1, slopeArrows: false, puttTarget: false, puttLine: false },
};

export function difficulty(name) { return DIFFICULTY[name] ?? DIFFICULTY.normal; }

/** Dead zone, then scale, then cap: small errors vanish, big ones are reduced. */
function soften(v, scale, dead, cap) {
  if (!Number.isFinite(v)) return 0;
  const m = Math.max(0, Math.abs(v) - dead) * scale;
  return Math.sign(v) * Math.min(cap, m);
}

/** The swing as the ball flight sees it at this difficulty. */
export function applyDifficulty(swing, name) {
  const d = difficulty(name);
  return {
    ...swing,
    faceAngle: soften(swing.faceAngle ?? 0, d.faceScale, d.faceDead, d.faceCap),
    path: soften(swing.path ?? 0, d.pathScale, d.pathDead, d.pathCap),
    strike: 1 - (1 - (swing.strike ?? 1)) * d.strike,
    lieK: d.lie,
  };
}
