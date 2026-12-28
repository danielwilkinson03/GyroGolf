"""Clubhouse, about 30 x 17 m: stone base, painted boards, slate roof, porch and terrace.
The front, with the porch, faces +y (Godot -z). Origin at ground level under the middle."""
import math

import bake
import tiled
from shapes import box, lathe, part, reset, tube

BASE = 0.95   # top of the stone base
FLOOR = 0.45  # terrace and porch


class House:
    def __init__(self, detail, m):
        self.detail, self.m, self.parts = detail, m, []

    def add(self, ob, size=1.0, along=None):
        self.parts.append(tiled.lay(ob, size, along))

    def block(self, x0, x1, y0, y1, z0, z1, mat, size=1.0, along=None, bevel=0.0):
        self.add(box((x1 - x0, y1 - y0, z1 - z0), self.m[mat], bevel if self.detail == 0 else 0, 1, at=((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)), size, along)

    def quad(self, points, mat, size):
        self.add(part(points, [tuple(range(len(points)))], self.m[mat]), size)

    def walls(self, x0, x1, y0, y1, top, ridge, axis, doorway=0.0):
        """Boarded walls above a stone base, with gable ends facing along `axis`. `doorway` is half
        the width of a gap in the middle of the front base."""
        pieces = [(x0, x1, 0.0)]
        if doorway:
            m = (x0 + x1) / 2
            pieces = [(x0, m - doorway - 0.17, 0.0), (m + doorway + 0.17, x1, 0.0), (m - doorway - 0.3, m + doorway + 0.3, 0.2)]
        for a, b, back in pieces:
            self.block(a - 0.12, b + 0.12, y0 - 0.12, y1 + 0.12 - back, -0.6, BASE, "stone", 2.2)
            if self.detail < 2:
                self.block(a - 0.17, b + 0.17, y0 - 0.17, y1 + 0.17 - back, BASE, BASE + 0.07, "trim")
        s = 1.28
        self.quad([(x1, y1, BASE), (x0, y1, BASE), (x0, y1, top), (x1, y1, top)], "siding", s)
        self.quad([(x0, y0, BASE), (x1, y0, BASE), (x1, y0, top), (x0, y0, top)], "siding", s)
        self.quad([(x1, y0, BASE), (x1, y1, BASE), (x1, y1, top), (x1, y0, top)], "siding", s)
        self.quad([(x0, y1, BASE), (x0, y0, BASE), (x0, y0, top), (x0, y1, top)], "siding", s)
        if axis == "x":
            m = (y0 + y1) / 2
            self.quad([(x1, y0, top), (x1, y1, top), (x1, m, ridge)], "siding", s)
            self.quad([(x0, y1, top), (x0, y0, top), (x0, m, ridge)], "siding", s)
        else:
            m = (x0 + x1) / 2
            self.quad([(x1, y1, top), (x0, y1, top), (m, y1, ridge)], "siding", s)
            self.quad([(x0, y0, top), (x1, y0, top), (m, y0, ridge)], "siding", s)
        if self.detail < 2:
            for x, y in ((x0, y0), (x0, y1), (x1, y0), (x1, y1)):
                self.block(x - 0.09, x + 0.09, y - 0.09, y + 0.09, BASE + 0.07, top, "trim")

    def plane(self, a, b, c, d, thick=0.16):
        """A roof slope: a-b along the eave, c-d along the ridge, seen from outside counter-clockwise."""
        low = [(x, y, z - thick) for x, y, z in (a, b, c, d)]
        self.quad([a, b, c, d], "roof", 2.6)
        self.quad([low[3], low[2], low[1], low[0]], "trim", 1)
        for p, q, r, s in ((a, b, low[1], low[0]), (b, c, low[2], low[1]), (d, a, low[0], low[3]), (c, d, low[3], low[2])):
            self.quad([p, s, r, q], "trim", 1)

    def gable(self, x0, x1, y0, y1, top, ridge, axis, over=0.55, start=None):
        """Two slopes. `over` is how far the roof reaches past the walls."""
        if axis == "x":
            m, half = (y0 + y1) / 2, (y1 - y0) / 2
            drop = over * (ridge - top) / half
            xa, xb = x0 - over, x1 + over
            lift = 0.10
            self.plane((xb, y1 + over, top - drop + lift), (xa, y1 + over, top - drop + lift), (xa, m, ridge + lift), (xb, m, ridge + lift))
            self.plane((xa, y0 - over, top - drop + lift), (xb, y0 - over, top - drop + lift), (xb, m, ridge + lift), (xa, m, ridge + lift))
            self.ridge((xa, m, ridge + lift), (xb, m, ridge + lift))
        else:
            m, half = (x0 + x1) / 2, (x1 - x0) / 2
            drop = over * (ridge - top) / half
            ya, yb = start if start is not None else y0 - over, y1 + over
            lift = 0.12
            self.plane((x0 - over, yb, top - drop + lift), (x0 - over, ya, top - drop + lift), (m, ya, ridge + lift), (m, yb, ridge + lift))
            self.plane((x1 + over, ya, top - drop + lift), (x1 + over, yb, top - drop + lift), (m, yb, ridge + lift), (m, ya, ridge + lift))
            self.ridge((m, ya, ridge + lift), (m, yb, ridge + lift))

    def ridge(self, a, b):
        if self.detail < 2:
            self.add(tube([a, b], 0.09, self.m["lead"], sides=8), 1)

    def window(self, x, y, z, w, h, facing, columns=2, rows=3, sill=True):
        """Facing is the way the glass looks: +y, -y, +x or -x."""
        turn = {"+y": 0, "-y": 180, "+x": -90, "-x": 90}[facing]
        a = math.radians(turn)

        def put(cx, cz, sx, sz, depth, out, mat):
            px, py = cx * math.cos(a) - out * math.sin(a), cx * math.sin(a) + out * math.cos(a)
            self.add(box((sx, depth, sz), self.m[mat], 0.008 if self.detail == 0 and depth > 0.05 else 0, 1, at=(x + px, y + py, z + cz), rot=(0, 0, turn)), 1)
        put(0, 0, w, h, 0.03, 0.01, "glass")
        if self.detail == 2:
            return
        t = 0.11
        for s in (-1, 1):
            put(s * (w / 2 + t / 2), 0, t, h, 0.13, 0.03, "trim")
        put(0, h / 2 + 0.09, w + 2 * t + 0.10, 0.18, 0.16, 0.04, "trim")
        put(0, -h / 2 - 0.05, w + 2 * t + (0.12 if sill else 0), 0.10, 0.22 if sill else 0.13, 0.06, "trim")
        if self.detail == 0:
            for i in range(1, columns):
                put(-w / 2 + w * i / columns, 0, 0.05, h, 0.05, 0.025, "trim")
            for j in range(1, rows):
                put(0, -h / 2 + h * j / rows, w, 0.04, 0.045, 0.025, "trim")
        else:
            put(0, 0, 0.06, h, 0.05, 0.025, "trim")

    def column(self, x, y, top):
        self.block(x - 0.27, x + 0.27, y - 0.27, y + 0.27, FLOOR - 0.6, FLOOR + 1.0, "stone", 2.2)
        self.block(x - 0.31, x + 0.31, y - 0.31, y + 0.31, FLOOR + 1.0, FLOOR + 1.08, "trim", bevel=0.01)
        self.block(x - 0.15, x + 0.15, y - 0.15, y + 0.15, FLOOR + 1.08, top, "trim", bevel=0.015)
        if self.detail == 0:
            self.block(x - 0.20, x + 0.20, y - 0.20, y + 0.20, top - 0.14, top - 0.04, "trim", bevel=0.015)
            self.block(x - 0.19, x + 0.19, y - 0.19, y + 0.19, FLOOR + 1.08, FLOOR + 1.20, "trim", bevel=0.015)


def parts(detail, m):
    h = House(detail, m)
    # Main hall, taller middle bay facing the course, lower wing.
    h.walls(-11, 11, -5, 5, 4.3, 8.2, "x")
    h.gable(-11, 11, -5, 5, 4.3, 8.2, "x")
    h.walls(-4.2, 4.2, 4.0, 8.0, 4.7, 8.35, "y", doorway=1.27)
    h.gable(-4.2, 4.2, 4.0, 8.0, 4.7, 8.35, "y", start=0.0)
    h.walls(11, 17.5, -4, 3.4, 3.8, 6.6, "x")
    h.gable(11.6, 17.5, -4, 3.4, 3.8, 6.6, "x")

    # Terrace and steps.
    h.block(-11.6, 11.6, 4.5, 11.0, -0.6, FLOOR, "stone", 2.2)
    h.block(-11.7, 11.7, 4.5, 11.1, FLOOR, FLOOR + 0.06, "paving", 2.0)
    for i in range(3):
        h.block(-2.4, 2.4, 11.0, 11.4 + 0.36 * i, -0.4, FLOOR - 0.13 * (i + 1) + 0.03, "paving", 2.0)

    # Porches either side of the middle bay.
    for s in (-1, 1):
        a, b = sorted((s * 4.2, s * 11.5))
        front, eave, wall = 8.6, 3.45, 4.35
        pts = [(b, front, eave), (a, front, eave), (a, 5.0, wall), (b, 5.0, wall)]
        h.plane(*pts, thick=0.14)
        h.block(a, b, 8.05, 8.35, 3.06, 3.36, "trim", bevel=0.01)
        for x in (4.75, 7.0, 9.1, 11.2):
            h.column(s * x, 8.2, 3.08)
        if detail < 2:
            for x0, x1 in ((4.75, 7.0), (7.0, 9.1), (9.1, 11.2)):
                lo, hi = sorted((s * (x0 + 0.27), s * (x1 - 0.27)))
                h.block(lo, hi, 8.16, 8.24, FLOOR + 0.92, FLOOR + 0.99, "trim")
                h.block(lo, hi, 8.17, 8.23, FLOOR + 0.18, FLOOR + 0.24, "trim")
                n = 13 if detail == 0 else 5
                for i in range(1, n):
                    x = lo + (hi - lo) * i / n
                    h.block(x - 0.02, x + 0.02, 8.18, 8.22, FLOOR + 0.24, FLOOR + 0.92, "trim")
        for x in (5.7, 8.0, 10.0):
            h.window(s * x, 5.0, 2.15, 1.35, 1.95, "+y")

    # Middle bay: double doors, tall side lights and a window filling the gable.
    h.block(-1.05, 1.05, 7.98, 8.07, FLOOR + 0.06, 2.75, "door", 1.2, (0, 0, 1))
    if detail < 2:
        for x in (-1.16, 1.16):
            h.block(x - 0.11, x + 0.11, 7.98, 8.13, FLOOR + 0.06, 2.86, "trim", bevel=0.01)
        h.block(-1.36, 1.36, 7.98, 8.17, 2.75, 2.97, "trim", bevel=0.01)
        h.block(-0.012, 0.012, 8.06, 8.075, FLOOR + 0.06, 2.75, "lead")
        for s in (-1, 1):
            h.window(s * 0.52, 8.07, 1.95, 0.55, 1.15, "+y", 2, 3, False)
            h.add(tube([(s * 0.13, 8.13, 1.35), (s * 0.13, 8.13, 1.75)], 0.018, m["brass"], sides=8))
    for s in (-1, 1):
        h.window(s * 2.55, 8.0, 2.15, 1.5, 2.2, "+y", 2, 3)
    h.window(0, 8.0, 4.30, 2.6, 1.75, "+y", 4, 2)
    for s in (-1, 1):
        h.window(s * 2.15, 8.0, 4.10, 1.0, 1.35, "+y", 2, 2)
    h.window(0, 8.0, 6.30, 1.2, 1.1, "+y", 2, 2)

    # Sides and back.
    for x in (-9, -6, -3, 0, 3, 6, 9):
        h.window(x, -5.0, 2.4, 1.35, 1.8, "-y")
    for y in (-2.6, 0, 2.6):
        h.window(-11.0, y, 2.4, 1.3, 1.8, "-x")
    h.window(-11.0, 0, 5.9, 1.3, 1.2, "-x", 2, 2)
    for y in (-2.2, 1.6):
        h.window(17.5, y, 2.3, 1.3, 1.7, "+x")
    for x in (12.9, 15.6):
        h.window(x, 3.4, 2.3, 1.4, 1.7, "+y")
        h.window(x, -4.0, 2.3, 1.4, 1.7, "-y")

    # Chimney and lantern.
    h.block(-8.2, -6.9, -2.6, -1.6, 4.0, 9.6, "stone", 2.2)
    h.block(-8.32, -6.78, -2.72, -1.48, 9.6, 9.78, "trim", bevel=0.02)
    if detail < 2:
        for x in (-7.9, -7.2):
            h.add(lathe([(0.13, 9.78), (0.15, 9.95), (0.13, 10.25), (0.11, 10.25), (0.11, 9.9)], m["clay"], sides=12, at=(x, -2.1, 0)))
    h.block(-0.95, 0.95, -0.95, 0.95, 7.2, 9.0, "trim")
    h.block(-1.10, 1.10, -1.10, 1.10, 9.0, 9.1, "trim", bevel=0.01)
    h.block(-0.75, 0.75, -0.75, 0.75, 9.1, 10.05, "trim")
    for f, x, y in (("+y", 0, 0.75), ("-y", 0, -0.75), ("+x", 0.75, 0), ("-x", -0.75, 0)):
        h.window(x, y, 9.58, 0.85, 0.65, f, 3, 2, False)
    e, p = 1.05, 11.15
    corners = [(e, e), (-e, e), (-e, -e), (e, -e)]
    for i in range(4):
        (ax, ay), (bx, by) = corners[i], corners[(i + 1) % 4]
        h.quad([(ax, ay, 10.05), (bx, by, 10.05), (0, 0, p)], "roof", 2.6)
    h.quad([(-e, e, 10.05), (e, e, 10.05), (e, -e, 10.05), (-e, -e, 10.05)], "trim", 1)
    if detail < 2:
        h.add(tube([(0, 0, p - 0.05), (0, 0, p + 0.95)], 0.02, m["lead"], sides=6))
        h.add(lathe([(0, -0.09), (0.09, 0), (0, 0.09)], m["brass"], sides=10, smooth=80, at=(0, 0, p + 0.25)))
        h.add(box((0.75, 0.02, 0.05), m["lead"], at=(0, 0, p + 0.62)))
        h.add(part([(0.55, 0, p + 0.62), (0.34, 0.012, p + 0.75), (0.34, 0.012, p + 0.49), (0.34, -0.012, p + 0.75), (0.34, -0.012, p + 0.49)], [(0, 1, 2), (0, 4, 3), (1, 3, 4, 2)], m["lead"]))
    if detail == 0:
        # Gutters along the long eaves.
        for y, z, a, b in ((-5.62, 3.93, -11.5, 11.5), (8.66, 3.38, 4.3, 11.5), (8.66, 3.38, -11.5, -4.3)):
            h.add(tube([(a, y, z), (b, y, z)], 0.065, m["trim"], sides=8))
        for x, y, top in ((-10.8, -5.12, 3.9), (10.8, -5.12, 3.9)):
            h.add(tube([(x, y, 0.1), (x, y, top)], 0.045, m["trim"], sides=8))
    return h.parts


def build():
    reset()
    m = {
        "siding": tiled.siding_material("clubhouse_siding", (0.80, 0.79, 0.75)),
        "stone": tiled.photo_material("clubhouse_stone", "rustic_stone_wall_02"),
        "roof": tiled.photo_material("clubhouse_roof", "roof_slates_02", (0.44, 0.45, 0.48), 0.25),
        "paving": tiled.photo_material("clubhouse_paving", "grey_stone_path"),
        "door": tiled.photo_material("clubhouse_door", "oak_veneer_01", (0.55, 0.38, 0.28)),
        "trim": bake.plain_material("clubhouse_trim", (0.72, 0.72, 0.69), 0.45),
        "glass": bake.plain_material("clubhouse_glass", (0.045, 0.055, 0.065), 0.06, 0.4),
        "lead": bake.plain_material("clubhouse_lead", (0.10, 0.105, 0.115), 0.5, 0.6),
        "brass": bake.plain_material("clubhouse_brass", (0.55, 0.40, 0.17), 0.3, 1.0),
        "clay": bake.plain_material("clubhouse_clay", (0.42, 0.20, 0.12), 0.85),
    }
    lods = [tiled.shaded(parts(d, m), f"clubhouse{d}", (1.4, 1.4, 0)[d], 2.0) for d in range(3)]
    bake.export("clubhouse", lods)
