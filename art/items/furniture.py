"""Bunker rake, bench, ball washer and litter bin."""
import math

import numpy as np
import bpy  # noqa: F401  must come first: it provides mathutils
from mathutils import Matrix

import bake
from nodes import Surface, material, mix, noise, position, smooth
from shapes import arc, box, lathe, loft, reset, slab, tube
from stuff import cast_iron, grounded, oak, painted, plastic, rubber, steel

GREEN = (0.018, 0.075, 0.035)


def rake():
    """Lying on its teeth, handle pointing back."""
    reset()
    black = material("head", lambda: grounded(plastic((0.05, 0.052, 0.055), 0.5), 0.03, 0.5).under(sand(), smooth(0.7, 0.95, noise(0.012, 6)) * 0.5), bevel=0.0015)
    grip = material("rubber", rubber)
    pole = material("pole", lambda: Surface(mix((0.62, 0.45, 0.05), (0.52, 0.37, 0.05), noise(0.1, 5, (1, 6, 1))), 0.42 + 0.2 * noise(0.02, 5)))
    parts = [box((0.60, 0.022, 0.016), black, 0.004, 1, at=(0, 0, 0.078))]
    # A flat blade along the back for smoothing sand.
    parts.append(slab([(-0.30, 0.0), (0.30, 0.0), (0.30, 0.034), (-0.30, 0.034)], 0.004, black, 0.001, 1, at=(0, 0.012, 0.074), rot=(-25, 0, 0)))
    for i in range(17):
        x = -0.28 + 0.035 * i
        parts.append(tube([(x, 0.0, 0.074), (x, 0.003, 0.045), (x, 0.0, 0.018), (x, -0.008, 0.0)], [0.0058, 0.0052, 0.0042, 0.0022], black, sides=6))
    parts.append(tube([(0, 0.004, 0.078), (0, -0.05, 0.081), (0, -0.13, 0.077)], [0.019, 0.017, 0.0165], black, sides=14))
    for s in (-1, 1):
        parts.append(tube([(s * 0.13, 0, 0.078), (s * 0.05, -0.035, 0.080), (0, -0.10, 0.079)], 0.006, black, sides=8))
    end = -1.62
    handle = tube([(0, -0.10, 0.0785), (0, end + 0.16, 0.0205)], 0.0125, pole, sides=14, uv_scale=0.6)
    parts += [handle, tube([(0, end + 0.17, 0.0209), (0, end + 0.012, 0.0145), (0, end, 0.0140)], [0.0150, 0.0145, 0.010], grip, sides=14)]
    bake.item("bunker_rake", parts, 512, ao_distance=0.05)


def sand():
    return Surface((0.55, 0.47, 0.33), 0.95, 0.0, 0.0002 * noise(0.001, 2))


def bench():
    reset()
    wood = material("slats", lambda: oak((0.92, 0.74, 0.58), 0.5, "x", 0.45), bevel=0.003)
    iron = material("iron", lambda: grounded(cast_iron((0.045, 0.05, 0.048)), 0.06), bevel=0.003)
    bolts = material("bolts", lambda: steel(0.35, 0.45))
    parts = []
    # Seat slats follow a gentle dip, the back leans 14 degrees.
    seat = [(0.215, 0.436), (0.128, 0.424), (0.040, 0.418), (-0.048, 0.419), (-0.136, 0.428)]
    back = [(-0.232, 0.545), (-0.256, 0.643), (-0.280, 0.741), (-0.304, 0.838)]
    slats = [((y, z), a) for (y, z), a in zip(seat, (-8, -5, -1, 3, 7))] + [((y, z), 90 + 14) for y, z in back]
    for (y, z), tilt in slats:
        parts.append(box((1.56, 0.078, 0.026), wood, 0.005, 2, at=(0, y, z), rot=(-tilt if tilt < 45 else tilt, 0, 0)))
    ends = []

    def bar(points, radius, corner=0.05):
        # Flat cast bars: a round tube squashed sideways.
        ob = tube(arc([(0, y, z) for y, z in points], corner, 6), radius, iron, sides=10)
        ob.data.transform(Matrix.Scale(1.45, 4, (1, 0, 0)))
        ob.data.transform(Matrix.Translation((0.62, 0, 0)))
        return ob
    ends.append(bar([(0.255, 0.012), (0.205, 0.16), (0.235, 0.33), (0.245, 0.415), (0.0, 0.385), (-0.17, 0.405), (-0.215, 0.44), (-0.33, 0.90)], 0.0165))
    ends.append(bar([(-0.30, 0.012), (-0.20, 0.17), (-0.155, 0.31), (-0.17, 0.40)], 0.0165))
    ends.append(bar([(0.205, 0.17), (0.02, 0.255), (-0.185, 0.18)], 0.011, 0.12))
    ends.append(bar([(0.225, 0.40), (0.285, 0.52), (0.27, 0.635), (0.10, 0.655), (-0.10, 0.63), (-0.268, 0.665)], 0.0155, 0.07))
    for y in (0.262, -0.306):
        ends.append(box((0.075, 0.085, 0.014), iron, 0.004, 2, at=(0.62, y, 0.007)))
    for (y, z), tilt in slats:
        a = math.radians(tilt if tilt < 45 else tilt)
        up = np.array((0.0, math.sin(a), math.cos(a))) if tilt < 45 else np.array((0.0, math.sin(math.radians(76)), math.cos(math.radians(76))))
        ends.append(lathe([(0.0085, 0.0), (0.0080, 0.0025), (0.005, 0.0045), (0, 0.005)], bolts, sides=10, at=(0.62, *(np.array((y, z)) + up[1:] * 0.0125)), rot=(-math.degrees(math.atan2(up[1], up[2])), 0, 0)))
    bake.item("bench", parts, 1024, copies=[(ends, [Matrix.Scale(-1, 4, (1, 0, 0))])], ao_distance=0.25)


def ball_washer():
    reset()
    green = material("green", lambda: painted(GREEN, 0.3, 0.7), bevel=0.003)
    post = material("post", lambda: grounded(painted(GREEN, 0.34, 0.6), 0.12), bevel=0.003)
    metal = material("metal", lambda: steel(0.22, 0.6))
    knob = material("knob", lambda: plastic((0.045, 0.045, 0.05), 0.35))
    towel = material("towel", towel_look)
    parts = [lathe([(0.0, 0.0), (0.125, 0.0), (0.125, 0.010), (0.118, 0.016), (0.045, 0.026), (0.034, 0.045), (0.032, 0.060)][1:], post, sides=28, smooth=40),
        lathe([(0.030, 0.03), (0.030, 0.80)], post, sides=20, uv_scale=0.7),
        lathe([(0.030, 0.78), (0.055, 0.80), (0.062, 0.815), (0.062, 0.822)], green, sides=24)]
    # Washing body: rounded square, wider at the shoulders.
    def ring(w, d, z, power=4.0, n=36):
        out = []
        for i in range(n):
            a = 2 * math.pi * i / n
            c, s = math.cos(a), math.sin(a)
            r = (abs(c) ** power + abs(s) ** power) ** (-1 / power)
            out.append((w * c * r, d * s * r, z))
        return out
    parts.append(loft([ring(0.060, 0.050, 0.815), ring(0.072, 0.062, 0.822), ring(0.076, 0.066, 0.835), ring(0.080, 0.070, 1.02), ring(0.088, 0.078, 1.035), ring(0.088, 0.078, 1.055),
        ring(0.080, 0.070, 1.068), ring(0.034, 0.034, 1.082, 2.0), ring(0.031, 0.031, 1.100, 2.0)], green, smooth=40))
    parts.append(tube([(0, 0, 1.09), (0, 0, 1.175)], 0.0075, metal, sides=14))
    parts.append(lathe([(0.0, 1.165), (0.014, 1.166), (0.020, 1.174), (0.027, 1.188), (0.029, 1.200), (0.025, 1.213), (0.014, 1.221), (0.0, 1.223)], knob, sides=24, smooth=60))
    # Drain screw and front plate.
    parts.append(box((0.088, 0.006, 0.105), metal, 0.002, 2, at=(0, 0.0695, 0.93)))
    for sx in (-1, 1):
        for sz in (-1, 1):
            parts.append(lathe([(0.0045, 0), (0.004, 0.002), (0, 0.003)], metal, sides=8, at=(sx * 0.036, 0.0725, 0.93 + sz * 0.044), rot=(-90, 0, 0)))
    # Towel ring with a hanging towel.
    ring_points = [(0.135 + 0.0 * a, 0.060 * math.cos(a), 0.925 + 0.045 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 28, endpoint=False)]
    parts.append(tube(ring_points, 0.0042, metal, sides=8, closed=True))
    parts.append(tube([(0.07, 0, 0.972), (0.135, 0, 0.972)], 0.006, metal, sides=10))
    parts.append(cloth(towel))
    bake.item("ball_washer", parts, 1024, lods=(0.3, 0.07), ao_distance=0.12)


def cloth(mat):
    """A towel gathered through the ring, falling in folds."""
    rows, n = 18, 40
    rings = []
    for j in range(rows + 1):
        t = j / rows
        z = 0.895 - 0.42 * t
        spread = 0.052 + 0.050 * min(t * 3, 1) ** 0.6
        ring = []
        for i in range(n):
            a = 2 * math.pi * i / n
            fold = 1 + (0.10 + 0.20 * t) * math.sin(a * 5 + 0.8 * math.sin(t * 3)) * (0.5 + 0.5 * abs(math.sin(a)))
            ring.append((0.135 + 0.020 * (1 + 0.35 * t) * math.cos(a) * fold, spread * math.sin(a) * (1 + 0.06 * math.sin(a * 3 + t)), z - 0.018 * t * math.cos(a * 2)))
        rings.append(ring)
    top = [(0.135 + 0.010 * math.cos(2 * math.pi * i / n), 0.046 * math.sin(2 * math.pi * i / n), 0.912) for i in range(n)]
    return loft([top] + rings, mat, smooth=80)


def towel_look():
    x, y, z = position()
    pile = noise(0.0018, 3)
    white = Surface(mix((0.70, 0.70, 0.67), (0.56, 0.56, 0.52), noise(0.06, 5)), 0.95, 0.0, 0.0009 * pile)
    stripe = smooth(0.530, 0.531, z) * smooth(0.556, 0.555, z)
    white = white.under(Surface(GREEN, 0.9, 0.0, 0.0007 * pile), stripe)
    return white.under(Surface((0.30, 0.25, 0.17), 0.95, 0.0, 0.0009 * pile), smooth(0.80, 1.0, noise(0.035, 6)) * 0.5)


def bin_():
    """Slatted timber litter bin with a dark liner."""
    reset()
    wood = material("slats", lambda: grounded(oak((0.90, 0.72, 0.56), 0.4, "z", 0.5), 0.10), bevel=0.003)
    iron = material("iron", lambda: grounded(painted((0.04, 0.042, 0.045), 0.45, 0.6), 0.06), bevel=0.003)
    liner = material("liner", lambda: plastic((0.045, 0.045, 0.048), 0.6))
    parts = []
    n, r = 16, 0.235
    slats = [box((0.078, 0.020, 0.66), wood, 0.004, 2, at=(math.sin(a) * r, math.cos(a) * r, 0.41), rot=(0, 0, -math.degrees(a))) for a in (2 * math.pi * i / n for i in range(n))]
    parts += slats
    for z in (0.17, 0.62):
        parts.append(lathe([(r - 0.012, z - 0.018), (r - 0.016, z - 0.018), (r - 0.016, z + 0.018), (r - 0.012, z + 0.018)][::-1], iron, sides=32, smooth=30))
    parts.append(lathe([(r - 0.03, 0.05), (r + 0.012, 0.05), (r + 0.012, 0.085), (r - 0.03, 0.085)], iron, sides=32, smooth=30))
    parts.append(lathe([(0.0, 0.10), (0.200, 0.10), (0.205, 0.73), (0.195, 0.73), (0.190, 0.12), (0.0, 0.12)], liner, sides=28, smooth=40))
    # Rolled rim, then a domed lid on three posts.
    rim = [(0.215 + 0.034 * math.cos(a), 0.750 + 0.016 * math.sin(a)) for a in np.linspace(math.pi, -math.pi, 13)]
    parts.append(lathe(rim[::-1], iron, sides=36, smooth=60))
    for i in range(3):
        a = 2 * math.pi * i / 3 + 0.5
        parts.append(tube([(0.205 * math.cos(a), 0.205 * math.sin(a), 0.75), (0.205 * math.cos(a), 0.205 * math.sin(a), 0.93)], 0.009, iron, sides=10))
        parts.append(tube([(0.17 * math.cos(a), 0.17 * math.sin(a), 0.0), (0.17 * math.cos(a), 0.17 * math.sin(a), 0.06)], 0.02, iron, sides=12))
    parts.append(lathe([(0.0, 0.922), (0.240, 0.918), (0.252, 0.922), (0.252, 0.932), (0.225, 0.950), (0.15, 0.978), (0.06, 0.992), (0.0, 0.994)], iron, sides=36, smooth=40))
    bake.item("bin", parts, 1024, lods=(0.3, 0.08), ao_distance=0.2)


def build():
    for make in (rake, bench, ball_washer, bin_):
        make()
