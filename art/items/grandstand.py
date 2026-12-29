"""A temporary grandstand and the ropes that keep a crowd back.

grandstand: 12 m wide, 7 rows; the first row is at the front, which faces +y (Godot -z). Origin at the ground under the
middle of the front edge. Its sides and legs reach 2.5 m below that, so it can stand on a slope. The game seats people
by the numbers below: keep them equal to the ones in game/render/crowd_plan.gd.
rope: a post and 3 m of rope to the next one, towards the front."""
import bake
import tiled
from shapes import box, part, reset, tube

WIDTH = 12.0
ROWS = 7
FIRST_FLOOR = 0.75   # height of the first row's floor
RISE = 0.40
DEPTH = 0.80
SEAT = 0.42          # above the row's floor
AISLE = 1.2          # gap in the middle
BELOW = -2.5


def stand(detail, m):
    out = []

    def add(ob, size=1.0):
        out.append(tiled.lay(ob, size))

    def block(x0, x1, y0, y1, z0, z1, mat, bevel=0.0):
        add(box((x1 - x0, y1 - y0, z1 - z0), m[mat], bevel if detail == 0 else 0, 1, at=((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)))

    def bar(points, mat="steel", radius=0.021):
        add(tube(points, radius, m[mat], [8, 5, 3][detail]))

    half = WIDTH / 2
    for r in range(ROWS):
        floor, y = FIRST_FLOOR + r * RISE, -r * DEPTH
        block(-half, half, y - DEPTH, y, floor - 0.05, floor, "deck")
        block(-half, half, y - 0.03, y, floor - RISE, floor - 0.05, "deck")
        for x0, x1 in ((-half + 0.08, -AISLE / 2), (AISLE / 2, half - 0.08)):
            block(x0, x1, y - 0.62, y - 0.32, floor + SEAT - 0.05, floor + SEAT, "seat", 0.012)
            if detail == 0:
                n = 4
                for i in range(n):
                    x = x0 + 0.3 + (x1 - x0 - 0.6) * i / (n - 1)
                    block(x - 0.03, x + 0.03, y - 0.52, y - 0.42, floor, floor + SEAT - 0.05, "steel")
        if detail < 2 and r:                       # half steps up the aisle
            block(-AISLE / 2 + 0.05, AISLE / 2 - 0.05, y, y + 0.28, floor - RISE, floor - RISE / 2, "step")
    top, back = FIRST_FLOOR + (ROWS - 1) * RISE, -ROWS * DEPTH
    # Cloth all round the frame.
    side = [(0, BELOW), (0, FIRST_FLOOR), (back, top), (back, BELOW)]
    for x in (-half, half):
        ring = [(x, y, z) for y, z in side]
        add(part(ring, [(0, 1, 2, 3) if x < 0 else (3, 2, 1, 0)], m["cloth"]))
        ring = [(x * 1.001, y, z - 0.10) for y, z in side[1:3]] + [(x * 1.001, y, z - 0.28) for y, z in side[2:0:-1]]
        add(part(ring, [(0, 1, 2, 3) if x < 0 else (3, 2, 1, 0)], m["band"]))
    add(part([(half, 0.01, BELOW), (-half, 0.01, BELOW), (-half, 0.01, FIRST_FLOOR), (half, 0.01, FIRST_FLOOR)], [(0, 1, 2, 3)], m["cloth"]))
    add(part([(half, 0.015, 0.47), (-half, 0.015, 0.47), (-half, 0.015, 0.65), (half, 0.015, 0.65)], [(0, 1, 2, 3)], m["band"]))
    add(part([(-half, back, BELOW), (half, back, BELOW), (half, back, top + 1.15), (-half, back, top + 1.15)], [(0, 1, 2, 3)], m["cloth"]))
    add(part([(half, back + 0.01, top), (-half, back + 0.01, top), (-half, back + 0.01, top + 1.15), (half, back + 0.01, top + 1.15)], [(0, 1, 2, 3)], m["cloth"]))
    # Rails.
    for x in (-half, half):
        low, high = (x, 0, FIRST_FLOOR), (x, back, top)
        for up in (1.1,) if detail == 2 else (0.6, 1.1):
            bar([(low[0], low[1], low[2] + up), (x, -DEPTH * (ROWS - 1), top + up), (high[0], high[1], high[2] + up)])
        for r in range(0, ROWS + 1, [1, 2, 7][detail]):
            z = FIRST_FLOOR + min(r, ROWS - 1) * RISE
            bar([(x, -r * DEPTH, z), (x, -r * DEPTH, z + 1.1)])
    for up in (1.05,) if detail == 2 else (0.35, 0.7, 1.05):
        for x0, x1 in ((-half, -AISLE / 2), (AISLE / 2, half)):
            bar([(x0, 0, FIRST_FLOOR + up), (x1, 0, FIRST_FLOOR + up)])
    for i in range([9, 5, 3][detail]):
        x = -half + WIDTH * i / ([9, 5, 3][detail] - 1)
        if abs(x) > AISLE / 2:
            bar([(x, 0, FIRST_FLOOR), (x, 0, FIRST_FLOOR + 1.05)])
    if detail < 2:
        for x in (-AISLE / 2, AISLE / 2):
            bar([(x, 0, FIRST_FLOOR), (x, 0, FIRST_FLOOR + 1.05)])
            bar([(x, 0.9, 0.0), (x, 0.9, 0.95), (x, 0, FIRST_FLOOR + 1.05)])
    for k in range(3):                             # the way up at the front
        block(-AISLE / 2, AISLE / 2, 0.28 * (2 - k) + 0.02, 0.28 * (3 - k) + 0.02, -0.4, 0.19 * (k + 1), "step")
    return out


def rope(detail, m):
    sides = [8, 5, 3][detail]
    post = tube([(0, 0, -0.3), (0, 0, 0.92)], 0.016, m["post"], sides)
    n = [10, 6, 3][detail]
    line = tube([(0, 3.0 * i / n, 0.86 - 0.10 * (1 - (2 * i / n - 1) ** 2)) for i in range(n + 1)], 0.007 if detail == 0 else 0.010, m["line"], [6, 4, 3][detail], caps=False)
    return [tiled.lay(post, 1.0), tiled.lay(line, 1.0)]


def build():
    reset()
    m = {
        "deck": bake.plain_material("grandstand_deck", (0.42, 0.43, 0.44), 0.55, 0.5),
        "step": bake.plain_material("grandstand_step", (0.30, 0.31, 0.32), 0.6, 0.5),
        "seat": bake.plain_material("grandstand_seat", (0.62, 0.63, 0.62), 0.45, 0.2),
        "steel": bake.plain_material("grandstand_steel", (0.55, 0.56, 0.58), 0.35, 0.8),
        "cloth": bake.plain_material("grandstand_cloth", (0.012, 0.060, 0.038), 0.85),
        "band": bake.plain_material("grandstand_band", (0.62, 0.62, 0.58), 0.8),
    }
    lods = [tiled.shaded(stand(d, m), f"grandstand{d}", (1.5, 0, 0)[d], 1.2) for d in range(3)]
    bake.export("grandstand", lods)
    reset()
    m = {"post": bake.plain_material("rope_post", (0.02, 0.09, 0.05), 0.5), "line": bake.plain_material("rope_line", (0.60, 0.58, 0.50), 0.9)}
    bake.export("rope", [tiled.shaded(rope(d, m), f"rope{d}", 0, 0.3) for d in range(3)])
