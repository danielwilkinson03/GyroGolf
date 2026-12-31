"""Solid shapes described by distance: negative inside, positive outside, in millimetres.

Cast and forged club heads have soft blends that are hard to make from boxes and tubes, so
the heads are described here with numpy and turned into a mesh by marching cubes."""
import numpy as np
from skimage.measure import marching_cubes


def union(a, b, blend=0.0):
    if not blend:
        return np.minimum(a, b)
    h = np.clip(0.5 + 0.5 * (b - a) / blend, 0, 1)
    return b + (a - b) * h - blend * h * (1 - h)


def cut(a, b, blend=0.0):
    """a with b removed."""
    return -union(-a, b, blend)


def both(a, b, blend=0.0):
    return -union(-a, -b, blend)


def rounded(a, b, r):
    """The overlap of a and b with the edge between them rounded to radius r."""
    return np.minimum(np.maximum(a, b), -r) + np.hypot(np.maximum(a + r, 0), np.maximum(b + r, 0))


def rod(p, start, direction, length, radius):
    """Flat-ended round bar."""
    d = np.asarray(direction, float) / np.linalg.norm(direction)
    rel = [c - s for c, s in zip(p, start)]
    along = sum(r * k for r, k in zip(rel, d))
    off = np.sqrt(np.maximum(sum(r * r for r in rel) - along * along, 0))
    return np.maximum(off - radius, np.maximum(-along, along - length))


def finger(p, start, direction, length, radius):
    """Round bar whose lower end is a half ball, so it blends into a head without an edge."""
    d = np.asarray(direction, float) / np.linalg.norm(direction)
    rel = [c - s for c, s in zip(p, start)]
    along = sum(r * k for r, k in zip(rel, d))
    low = np.minimum(along, 0)
    off = np.sqrt(np.maximum(sum(r * r for r in rel) - along * along, 0) + low * low)
    return np.maximum(off - radius, along - length)


def polygon(x, y, points):
    """Distance to a flat outline."""
    pts = np.asarray(points, float)
    d = np.full(x.shape, np.inf)
    inside = np.zeros(x.shape, bool)
    for (ax, ay), (bx, by) in zip(pts, np.roll(pts, -1, 0)):
        ex, ey = bx - ax, by - ay
        wx, wy = x - ax, y - ay
        t = np.clip((wx * ex + wy * ey) / (ex * ex + ey * ey), 0, 1)
        d = np.minimum(d, (wx - ex * t) ** 2 + (wy - ey * t) ** 2)
        cross = ((ay > y) != (by > y)) & (wx < ex * wy / np.where(ey == 0, 1e-9, ey))
        inside ^= cross
    d = np.sqrt(d)
    return np.where(inside, -d, d)


def outline(points, corner=8.0, steps=6):
    """Round the corners of a control outline."""
    pts = [np.asarray(p, float) for p in points]
    out = []
    n = len(pts)
    for i in range(n):
        a, b, c = pts[i - 1], pts[i], pts[(i + 1) % n]
        r = min(corner, np.linalg.norm(a - b) * 0.5, np.linalg.norm(c - b) * 0.5)
        p = b + (a - b) / np.linalg.norm(a - b) * r
        q = b + (c - b) / np.linalg.norm(c - b) * r
        out += [(1 - t) ** 2 * p + 2 * t * (1 - t) * b + t * t * q for t in np.linspace(0, 1, steps)]
    return [p for i, p in enumerate(out) if np.linalg.norm(p - out[i - 1]) > 1e-6]


def even(d, step):
    """Make a rough inside/outside field behave like a distance near its surface."""
    g = np.sqrt(sum(k * k for k in np.gradient(d, step)))
    return d / np.maximum(g, 0.05)


def mesh(shape, low, high, step):
    """`shape(p)` takes (x, y, z) arrays in mm. Returns vertices in metres, and faces."""
    # Off-round start, so flat faces never land exactly on grid points and make slivers.
    low = [a + 0.137 * step for a in low]
    axes = [np.arange(a, b + step, step, np.float32) for a, b in zip(low, high)]
    p = np.meshgrid(*axes, indexing="ij")
    v, f, _, _ = marching_cubes(shape(p), 0.0, spacing=(step,) * 3, allow_degenerate=False)
    return (v + np.asarray(low)) / 1000.0, f
