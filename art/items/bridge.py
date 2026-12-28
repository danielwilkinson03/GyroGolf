"""Small arched timber footbridge, 6 m long, running front to back. The deck meets the ground
(z = 0) at both ends; the legs reach 0.7 m below for a stream bed."""
import math

import bake
import tiled
from shapes import box, lathe, loft, reset

LENGTH, WIDTH, RISE = 6.0, 1.7, 0.34


def deck(y):
    return RISE * (1 - (2 * y / LENGTH) ** 2)


def slope(y):
    return math.degrees(math.atan(-8 * RISE * y / LENGTH ** 2))


def parts(detail, boards, beams, iron):
    out = []

    def timber(size, mat, along, at, rot=(0, 0, 0), bevel=0.008):
        ob = box(size, mat, bevel if detail == 0 else 0, 1, at=at, rot=rot)
        out.append(tiled.lay(ob, 1.4, along))

    # Deck boards across the walk.
    pitch = 0.150 if detail < 2 else 0.6
    n = round(LENGTH / pitch)
    for i in range(n):
        y = -LENGTH / 2 + pitch * (i + 0.5)
        wobble = 0.004 * math.sin(i * 12.9898)
        timber((WIDTH + 0.10 + wobble * 4, pitch - (0.010 if detail < 2 else 0), 0.045), boards, (1, 0, 0), (wobble, y, deck(y) - 0.0225 + wobble * 0.5), (slope(y), 0, wobble * 40), 0.006)

    def curve(x, w, h, lift, mat, steps):
        rings = []
        for i in range(steps + 1):
            y = -LENGTH / 2 + LENGTH * i / steps
            z = deck(y) + lift
            rings.append([(x - w / 2, y, z - h / 2), (x + w / 2, y, z - h / 2), (x + w / 2, y, z + h / 2), (x - w / 2, y, z + h / 2)])
        out.append(tiled.lay(loft(rings, mat, smooth=25), 1.4, (0, 1, 0)))
    steps = (16, 8, 4)[detail]
    for s in (-1, 1):
        x = s * (WIDTH / 2 - 0.02)
        curve(x, 0.11, 0.26, -0.175, beams, steps)
        curve(s * (WIDTH / 2 + 0.03), 0.14, 0.05, 0.985, beams, steps)
        for lift in (0.36, 0.68):
            curve(s * (WIDTH / 2 + 0.03), 0.045, 0.10, lift, beams, steps)
        for i in range(5):
            y = -LENGTH / 2 + 0.18 + (LENGTH - 0.36) * i / 4
            low = -0.75 if i in (0, 4) else -0.30
            timber((0.11, 0.11, 0.96 - low), beams, (0, 0, 1), (s * (WIDTH / 2 + 0.085), y, deck(y) + (0.96 + low) / 2))
            if detail == 0:
                for z in (0.36, 0.68, -0.175):
                    out.append(tiled.lay(lathe([(0.016, 0.0), (0.016, 0.004), (0.009, 0.011), (0, 0.012)], iron, sides=8, at=(s * (WIDTH / 2 + 0.14), y, deck(y) + z), rot=(0, 90 * s, 0)), 0.5))
    for y in (-LENGTH / 2 + 0.18, 0, LENGTH / 2 - 0.18):
        timber((WIDTH + 0.02, 0.10, 0.18), beams, (1, 0, 0), (0, y, deck(y) - 0.36))
    return out


def build():
    reset()
    boards = tiled.photo_material("bridge_boards", "rough_wood", (1.25, 1.12, 0.98), 0.25, (0.45, 0.40, 0.34))
    beams = tiled.photo_material("bridge_beams", "rough_wood", (0.85, 0.68, 0.54), 0.2, (0.42, 0.36, 0.30))
    iron = bake.plain_material("bridge_bolts", (0.09, 0.085, 0.08), 0.6, 0.7)
    # The photograph's grain runs up the picture, so turn the texture a quarter.
    lods = []
    for d in range(3):
        ob = tiled.shaded(parts(d, boards, beams, iron), f"bridge{d}", 0.9 if d < 2 else 0, 0.6)
        lods.append(ob)
    for ob in lods:
        uv = ob.data.uv_layers.active.data
        for loop in uv:
            loop.uv = (loop.uv[1], loop.uv[0])
    bake.export("bridge", lods)
