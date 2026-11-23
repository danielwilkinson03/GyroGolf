// D-pad navigation for TV remotes: arrow keys move focus to the nearest .focusable element in that
// direction within the active scope; OK/Enter clicks it (the browser does that for focused buttons).

export function initRemoteNav({ enabled, scope }) {
  const visible = (el) => el.offsetParent !== null && !el.disabled;
  const candidates = () => {
    const root = scope();
    return root ? [...root.querySelectorAll('.focusable, input.focusable')].filter(visible) : [];
  };

  function focusFirst(sel) {
    const root = scope();
    if (!root) return;
    const pick = (sel && root.querySelector(sel)) || root.querySelector('.selected.focusable') || candidates()[0];
    pick?.focus({ preventScroll: false });
  }

  function move(dir) {
    const list = candidates();
    if (!list.length) return;
    const cur = document.activeElement;
    if (!list.includes(cur)) return focusFirst();
    const a = cur.getBoundingClientRect();
    const ax = a.left + a.width / 2, ay = a.top + a.height / 2;
    const pick = (useCone) => {
    let best = null, bestScore = Infinity;
    for (const el of list) {
      if (el === cur) continue;
      const b = el.getBoundingClientRect();
      const bx = b.left + b.width / 2, by = b.top + b.height / 2;
      const dx = bx - ax, dy = by - ay;
      const along = { left: -dx, right: dx, up: -dy, down: dy }[dir];
      if (along <= 4) continue;
      const across = dir === 'left' || dir === 'right' ? Math.abs(dy) : Math.abs(dx);
      if (useCone && across > along * 2) continue; // prefer a ~63° cone in that direction
      const score = along + across * 2.5;
      if (score < bestScore) { bestScore = score; best = el; }
    }
    return best;
    };
    const best = pick(true) ?? pick(false);
    if (best) { best.focus(); best.scrollIntoView({ block: 'nearest' }); }
  }

  window.addEventListener('keydown', (e) => {
    if (!enabled()) return;
    const dir = { ArrowLeft: 'left', ArrowRight: 'right', ArrowUp: 'up', ArrowDown: 'down' }[e.key];
    if (!dir) return;
    // Let text inputs keep left/right for the caret.
    if (document.activeElement?.tagName === 'INPUT' && (dir === 'left' || dir === 'right')) return;
    if (!scope()) return;
    e.preventDefault();
    move(dir);
  });

  return { focusFirst, move };
}
