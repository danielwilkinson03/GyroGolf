// Wii-Sports-style power meter on the TV. The phone streams swing progress (backswing length, then
// club speed) as fractions of the player's calibrated full swing; the caddie's target is a marker.

export class PowerMeter {
  constructor(el) {
    this.el = el;
    el.innerHTML = '<div class="meter-label"></div><div class="meter-bar"><div class="meter-fill"></div><div class="meter-target"></div><div class="meter-full"></div></div><div class="meter-value"></div>';
    this.label = el.querySelector('.meter-label');
    this.fill = el.querySelector('.meter-fill');
    this.target = el.querySelector('.meter-target');
    this.full = el.querySelector('.meter-full');
    this.value = el.querySelector('.meter-value');
  }

  /** Scale so the target sits about 3/4 of the way up, and 100% always fits. */
  scale(target) { return Math.max(1.15, (target || 0) * 1.33); }

  show(phase, value, target, putter) {
    const max = this.scale(target);
    this.el.classList.remove('hidden', 'done');
    this.el.dataset.phase = phase;
    this.label.textContent = putter ? 'Putt' : 'Power';
    this.fill.style.height = `${Math.min(100, (value / max) * 100)}%`;
    this.target.style.bottom = `${(target / max) * 100}%`;
    this.target.classList.toggle('hidden', !target);
    this.full.style.bottom = `${(1 / max) * 100}%`;
    this.full.classList.toggle('hidden', !!putter);
    this.value.textContent = phase === 'backswing' ? 'Backswing' : phase === 'address' ? 'Ready' : `${Math.round(value * 100)}%`;
  }

  /** Freeze on the final swing: actual power vs the target. */
  result(swing, putter) {
    const target = swing.target ?? null;
    this.show('impact', swing.power ?? 0, target ?? 0, putter);
    this.el.classList.add('done');
    if (target) {
      const diff = Math.round((swing.power / target - 1) * 100);
      this.value.innerHTML = `${Math.round(swing.power * 100)}%<small>${Math.abs(diff) <= 3 ? 'Perfect' : diff > 0 ? `${diff}% long` : `${-diff}% short`}</small>`;
    }
  }

  hide() { this.el.classList.add('hidden'); }
}
