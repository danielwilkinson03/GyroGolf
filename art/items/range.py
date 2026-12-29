"""For the driving range: a distance board and a pyramid of practice balls."""
import math

import bpy  # noqa: F401  must come first: it provides mathutils

import bake
from nodes import Surface, material, mix, noise, smooth
from shapes import box, part, reset
from stuff import grounded, oak, painted, plastic

BOARD = (2.3, 1.15)     # wide, high; its middle is 1.45 m up. The game writes the distance on it.
BALL_R = 0.02135


def sign():
    """A white board on two posts, facing the tee (+y here, -z in the game)."""
    reset()
    posts = material("posts", lambda: grounded(painted((0.045, 0.045, 0.05), 0.45, 0.6), 0.25), bevel=0.004)
    face = material("face", lambda: painted((0.72, 0.72, 0.69), 0.55, 0.3, (0.33, 0.27, 0.20), 0.0, 0.004), bevel=0.003)
    frame = material("frame", lambda: painted((0.020, 0.075, 0.040), 0.42, 0.6, (0.33, 0.27, 0.20), 0.0, 0.004), bevel=0.004)
    w, h = BOARD
    parts = [box((w, 0.03, h), face, 0.004, 1, at=(0, 0, 1.45))]
    for s in (-1, 1):
        parts.append(box((0.10, 0.10, 2.35), posts, 0.008, 2, at=(s * (w / 2 - 0.25), -0.066, 0.875)))
        parts.append(box((0.07, 0.055, h + 0.07), frame, 0.006, 2, at=(s * w / 2, 0.004, 1.45)))
        parts.append(box((w + 0.07, 0.055, 0.07), frame, 0.006, 2, at=(0, 0.004, 1.45 + s * h / 2)))
    bake.item("range_sign", parts, 512, lods=(0.4, 0.12), ao_distance=0.3)


def ball(at, mat, rings, sides):
    """A plain ball: from standing height nobody sees its dimples."""
    verts = [(0, 0, -BALL_R)]
    for j in range(1, rings):
        a = math.pi * j / rings - math.pi / 2
        verts += [(BALL_R * math.cos(a) * math.cos(2 * math.pi * i / sides), BALL_R * math.cos(a) * math.sin(2 * math.pi * i / sides), BALL_R * math.sin(a)) for i in range(sides)]
    verts.append((0, 0, BALL_R))
    top = len(verts) - 1
    faces = [(0, 1 + (i + 1) % sides, 1 + i) for i in range(sides)]
    for j in range(rings - 2):
        a, b = 1 + j * sides, 1 + (j + 1) * sides
        faces += [(a + i, a + (i + 1) % sides, b + (i + 1) % sides, b + i) for i in range(sides)]
    last = 1 + (rings - 2) * sides
    faces += [(last + i, last + (i + 1) % sides, top) for i in range(sides)]
    return part(verts, faces, mat, smooth=80, at=at)


def pyramid():
    reset()

    def scuffed():
        white = plastic((0.74, 0.74, 0.71), 0.32)
        return white.under(Surface(mix((0.42, 0.43, 0.36), (0.30, 0.36, 0.18), noise(0.01, 4)), 0.7), smooth(0.72, 0.95, noise(0.012, 5)) * 0.35)
    white = material("balls", scuffed)
    wood = material("tray", lambda: oak((0.90, 0.72, 0.56), 0.4, "x", 0.5), bevel=0.002)
    n, gap = 5, BALL_R * 2.02
    side = n * gap
    parts = [box((side + 0.05, side + 0.05, 0.012), wood, 0.002, 1, at=(0, 0, 0.012))]
    for s in (-1, 1):
        parts.append(box((side + 0.05, 0.014, 0.032), wood, 0.003, 1, at=(0, s * (side / 2 + 0.018), 0.022)))
        parts.append(box((0.014, side + 0.05, 0.032), wood, 0.003, 1, at=(s * (side / 2 + 0.018), 0, 0.022)))
    for layer in range(n):
        across = n - layer
        z = 0.018 + BALL_R + layer * gap / math.sqrt(2)
        for i in range(across):
            for j in range(across):
                parts.append(ball(((i - (across - 1) / 2) * gap, (j - (across - 1) / 2) * gap, z), white, 8, 12))
    bake.item("ball_pyramid", parts, 1024, lods=(0.3, 0.06), ao_distance=0.05)


def build():
    sign()
    pyramid()
