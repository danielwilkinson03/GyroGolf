// Top-down map of the current hole, rotated so the tee is at the bottom and the green at the top.
// The course layer is painted once per hole; balls, aim line and pin are drawn on top on updates.

const COL = {
  bg: '#3f7a27', out: '#4d6631', fairway: '#69bd3e', green: '#86d955', tee: '#79c84a', bunker: '#eadcaa',
  water: '#2c73ae', woods: '#25501b', deep_rough: '#66733a', path: '#b6a889',
};
const ORDER = ['deep_rough', 'woods', 'fairway', 'path', 'tee', 'green', 'bunker', 'water'];

export class Minimap {
  constructor(canvas) {
    this.canvas = canvas;
    this.base = document.createElement('canvas');
  }

  setHole(course, hole, tee) {
    this.course = course;
    this.hole = hole;
    const pin = hole.pin;
    // Frame: origin at the tee, "up" along tee -> pin.
    const ang = Math.atan2(pin[0] - tee[0], pin[1] - tee[1]);
    this.cos = Math.cos(ang); this.sin = Math.sin(ang);
    this.origin = [tee[0], tee[1]];
    const pts = [tee, pin, ...(hole.line ?? []), ...hole.tees].map((p) => this.local(p));
    let minA = Infinity, maxA = -Infinity, maxX = 0;
    for (const [x, a] of pts) { minA = Math.min(minA, a); maxA = Math.max(maxA, a); maxX = Math.max(maxX, Math.abs(x)); }
    const len = maxA - minA;
    this.minA = minA - 25; this.maxA = maxA + 25;
    this.halfW = Math.max(55, maxX + 35, len * 0.2);
    this.resize();
    this.paintBase();
  }

  resize() {
    const r = this.canvas.getBoundingClientRect();
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    this.W = Math.max(60, Math.round(r.width * dpr));
    this.H = Math.max(100, Math.round(r.height * dpr));
    this.canvas.width = this.base.width = this.W;
    this.canvas.height = this.base.height = this.H;
    const sx = this.W / (2 * this.halfW), sy = this.H / (this.maxA - this.minA);
    this.s = Math.min(sx, sy);
    this.offX = this.W / 2;
    this.offY = this.H / 2 + ((this.maxA + this.minA) / 2) * this.s;
  }

  /** World (east, north) -> hole frame (across, along). */
  local([x, y]) {
    const dx = x - this.origin[0], dy = y - this.origin[1];
    return [dx * this.cos - dy * this.sin, dx * this.sin + dy * this.cos];
  }

  px(p) {
    const [x, a] = this.local(p);
    return [this.offX + x * this.s, this.offY - a * this.s];
  }

  paintBase() {
    const ctx = this.base.getContext('2d');
    ctx.fillStyle = COL.bg;
    ctx.fillRect(0, 0, this.W, this.H);
    const feats = this.course.data.features;
    const boundary = feats.filter((f) => f.type === 'boundary');
    if (boundary.length) {
      ctx.fillStyle = COL.out;
      ctx.fillRect(0, 0, this.W, this.H);
      ctx.fillStyle = COL.bg;
      for (const f of boundary) { this.trace(ctx, f.rings); ctx.fill('evenodd'); }
    }
    for (const type of ORDER) {
      ctx.fillStyle = COL[type];
      for (const f of feats) {
        if (f.type !== type) continue;
        this.trace(ctx, f.rings);
        ctx.fill('evenodd');
      }
    }
    // Hole centre line.
    ctx.strokeStyle = 'rgba(255,255,255,0.25)';
    ctx.lineWidth = 1;
    ctx.setLineDash([4, 4]);
    ctx.beginPath();
    (this.hole.line ?? []).forEach((p, i) => { const [x, y] = this.px(p); i ? ctx.lineTo(x, y) : ctx.moveTo(x, y); });
    ctx.stroke();
    ctx.setLineDash([]);
  }

  trace(ctx, rings) {
    ctx.beginPath();
    for (const r of rings) {
      r.forEach((p, i) => { const [x, y] = this.px(p); i ? ctx.lineTo(x, y) : ctx.moveTo(x, y); });
      ctx.closePath();
    }
  }

  /** { balls: [{pos, color, active}], pin: [x,y], aim: {from, heading, dist} | null } */
  draw({ balls, pin, aim }) {
    if (!this.course) return;
    const ctx = this.canvas.getContext('2d');
    ctx.drawImage(this.base, 0, 0);
    const u = Math.max(1, this.W / 160);
    if (aim && aim.dist > 0) {
      const h = (aim.heading * Math.PI) / 180;
      // Predicted (possibly curving) flight, or a straight line along the aim.
      const pts = aim.path && aim.path.length > 1 ? aim.path : [aim.from, [aim.from[0] + Math.sin(h) * aim.dist, aim.from[1] + Math.cos(h) * aim.dist]];
      ctx.strokeStyle = 'rgba(255,255,255,0.9)';
      ctx.lineWidth = 1.5 * u;
      ctx.setLineDash([4 * u, 3 * u]);
      ctx.beginPath();
      pts.forEach((p, i) => { const [x, y] = this.px(p); i ? ctx.lineTo(x, y) : ctx.moveTo(x, y); });
      ctx.stroke();
      ctx.setLineDash([]);
      const [x1, y1] = this.px(pts.at(-1));
      ctx.beginPath(); ctx.arc(x1, y1, 4 * u, 0, 6.3); ctx.stroke();
    }
    // Pin flag.
    const [fx, fy] = this.px(pin);
    ctx.strokeStyle = '#fff'; ctx.lineWidth = 1.2 * u;
    ctx.beginPath(); ctx.moveTo(fx, fy); ctx.lineTo(fx, fy - 12 * u); ctx.stroke();
    ctx.fillStyle = '#e8262c';
    ctx.beginPath(); ctx.moveTo(fx, fy - 12 * u); ctx.lineTo(fx + 8 * u, fy - 9 * u); ctx.lineTo(fx, fy - 6 * u); ctx.fill();
    for (const b of balls) {
      const [x, y] = this.px(b.pos);
      ctx.fillStyle = b.color;
      ctx.strokeStyle = '#000';
      ctx.lineWidth = u;
      ctx.beginPath(); ctx.arc(x, y, (b.active ? 4.5 : 3.5) * u, 0, 6.3); ctx.fill(); ctx.stroke();
    }
  }
}
