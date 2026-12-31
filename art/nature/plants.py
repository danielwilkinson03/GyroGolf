"""Models the small plants and stones that dress a course, in Blender: python art/nature/plants.py

reeds (with bulrushes), flowers, agave, grass_tuft (dry ornamental grass), stones. Origin on the ground.
Vertex colour is the paint, white where the game tints each plant; uv.x is how much a point sways, uv.y how much light
comes through it.
"""
import math
import random

import bpy
import numpy as np
from mathutils import Vector, noise

from common import *
from wildlife import Animal, mix


def blade(b: Animal, foot: Vector, heading: float, height: float, lean: float, width: float, root, tip, steps=3, through=0.8, power=1.8, sway=1.0):
    """A leaf that bends over: a strip that narrows to a point."""
    out = Vector((math.cos(heading), math.sin(heading), 0))
    side = Vector((-out.y, out.x, 0)) * width * 0.5
    start = len(b.v)
    for i in range(steps + 1):
        t = i / steps
        p = foot + out * lean * t ** power + Vector((0, 0, height * (t - 0.25 * lean / max(height, 0.01) * t * t * t)))
        w = (1 - t) ** 0.6 * (0.75 + 0.5 * math.sin(math.pi * t))
        for s in ((-1, 1) if i < steps else (0,)):
            b.v.append(p + side * s * w)
            b.c.append(mix(root, tip, t))
            b.uv.append((sway * t * t, through))
    for i in range(steps - 1):
        a = start + i * 2
        b.f.append((a, a + 1, a + 3, a + 2))
    a = start + (steps - 1) * 2
    b.f.append((a, a + 1, a + 2))


def reeds(seed: int):
    b = Animal(seed)
    r = b.rng
    for i in range(34):
        a = r.uniform(0, math.tau)
        d = 0.42 * math.sqrt(r.random())
        green = mix((0.055, 0.085, 0.022), (0.16, 0.15, 0.06), r.random() ** 2)
        blade(b, Vector((math.cos(a) * d, math.sin(a) * d, -0.08)), a + r.uniform(-0.9, 0.9), r.uniform(0.75, 1.45), r.uniform(0.1, 0.55), r.uniform(0.014, 0.024),
              tuple(c * 0.45 for c in green), tuple(c * 1.25 for c in green))
    for i in range(5):
        a = r.uniform(0, math.tau)
        d = 0.30 * math.sqrt(r.random())
        x, y, h = math.cos(a) * d, math.sin(a) * d, r.uniform(1.15, 1.55)
        lx, ly = x + r.uniform(-0.1, 0.1), y + r.uniform(-0.1, 0.1)
        at = lambda t: (x + (lx - x) * t, y + (ly - y) * t, h * t)
        first = len(b.v)
        b.loft([(at(0.0), 0.005, 0.005), (at(0.86), 0.004, 0.004)], 3, lambda t, up, p: (0.10, 0.12, 0.04))
        b.loft([(at(0.84), 0.004, 0.004), (at(0.855), 0.014, 0.014), (at(0.965), 0.014, 0.014), (at(0.98), 0.003, 0.003), (at(1.06), 0.001, 0.001)], 5, lambda t, up, p: (0.075, 0.032, 0.014))
        b.uv[first:] = [((p.z / h) ** 2, 0.0) for p in b.v[first:]]
    b.export("reeds_%s" % "ab"[seed % 2])


def flowers():
    b = Animal(4)
    r = b.rng
    for i in range(26):
        a = r.uniform(0, math.tau)
        d = 0.55 * math.sqrt(r.random())
        foot = Vector((math.cos(a) * d, math.sin(a) * d, -0.01))
        h = r.uniform(0.16, 0.40)
        lean = r.uniform(0.02, 0.10)
        blade(b, foot, a, h, lean, 0.008, (0.03, 0.05, 0.012), (0.07, 0.11, 0.03), steps=2, sway=0.8)
        blade(b, foot, a + 2.0, h * 0.55, 0.10, 0.018, (0.03, 0.05, 0.012), (0.08, 0.12, 0.03), steps=2, sway=0.4)
        top = foot + Vector((math.cos(a) * lean, math.sin(a) * lean, h * 0.97))
        size = r.uniform(0.032, 0.052)
        tilt = Vector((r.uniform(-0.5, 0.5), r.uniform(-0.5, 0.5), 1)).normalized()
        e1 = tilt.orthogonal().normalized()
        e2 = tilt.cross(e1)
        start = len(b.v)
        b.v.append(top)
        b.c.append((0.45, 0.28, 0.03))
        for k in range(12):                       # six petals: every other point is pulled in
            w = math.tau * k / 12
            q = size if k % 2 == 0 else size * 0.5
            b.v.append(top + (e1 * math.cos(w) + e2 * math.sin(w)) * q + tilt * q * 0.35)
            b.c.append((1.0, 1.0, 1.0))
        b.uv += [(0.8, 0.6)] * 13
        b.f += [(start, start + 1 + k, start + 1 + (k + 1) % 12) for k in range(12)]
    b.export("flowers")


def tuft():
    b = Animal(8)
    r = b.rng
    for i in range(46):
        a = r.uniform(0, math.tau)
        d = 0.10 * math.sqrt(r.random())
        t = r.random()
        blade(b, Vector((math.cos(a) * d, math.sin(a) * d, -0.02)), a + r.uniform(-0.4, 0.4), r.uniform(0.35, 0.85), r.uniform(0.15, 0.55), r.uniform(0.006, 0.011),
              mix((0.05, 0.06, 0.02), (0.10, 0.08, 0.035), t), mix((0.20, 0.19, 0.08), (0.36, 0.28, 0.14), t))
    b.export("grass_tuft")


def agave():
    b = Animal(6)
    r = b.rng
    for i in range(38):
        t = i / 37                                # from the lowest, flattest leaf to the upright heart
        a = i * 2.39996
        up = math.radians(12 + 66 * t)
        long = 0.62 * (1.0 - 0.35 * t) * r.uniform(0.9, 1.1)
        out = Vector((math.cos(a) * math.cos(up), math.sin(a) * math.cos(up), math.sin(up)))
        side = Vector((-math.sin(a), math.cos(a), 0))
        over = side.cross(out) * -1
        if over.z < 0:
            over.negate()
        start = len(b.v)
        for s, w in ((0.0, 0.040), (0.35, 0.058), (0.75, 0.040), (1.0, 0.0)):
            mid = Vector((0, 0, 0.05)) + out * long * s + Vector((0, 0, 0.10 * s * s * (1 - t)))
            shade = 0.45 + 0.55 * s
            for k, lift in ((-1, 0.022), (0, 0.0), (1, 0.022)):
                b.v.append(mid + side * w * k + over * lift * (1 - s))
                c = mix((0.13, 0.19, 0.13), (0.30, 0.30, 0.16), 1.0 if k else 0.0)
                b.c.append(tuple(x * shade for x in ((0.05, 0.03, 0.02) if s == 1.0 else c)))
                b.uv.append((0.0, 0.1))
        for i2 in range(3):
            for k in range(2):
                q = start + i2 * 3 + k
                b.f.append((q, q + 1, q + 4, q + 3))
    b.export("agave")


def stones():
    b = Animal(11)
    r = b.rng
    for x, y, size in ((0, 0, 0.42), (0.55, 0.18, 0.26), (-0.38, 0.40, 0.20), (0.32, -0.42, 0.15), (-0.55, -0.12, 0.13)):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3 if size > 0.3 else 2, radius=1.0)
        me = bpy.context.object.data
        start = len(b.v)
        shift = Vector((x, y, size)) * 9
        cuts = [(Vector((r.gauss(0, 1), r.gauss(0, 1), r.gauss(0, 1))).normalized(), r.uniform(0.62, 0.9)) for _ in range(9)]
        for v in me.vertices:
            p = v.co.copy()
            for n, d in cuts:                     # flat faces, as broken stone has
                over = p.dot(n) - d
                if over > 0:
                    p -= n * over * 0.92
            p *= 1.0 + 0.10 * noise.noise(p * 2.5 + shift)
            grain = 0.5 + 0.5 * noise.noise(p * 6 + shift)
            c = mix((0.17, 0.155, 0.135), (0.30, 0.28, 0.245), grain)
            c = mix(c, (0.055, 0.045, 0.030), (0.1 - p.z) * 1.4)
            b.v.append(Vector((x + p.x * size, y + p.y * size * 0.85, p.z * size * 0.7 + size * 0.22)))
            b.c.append(c)
            b.uv.append((0.0, 0.0))
        b.f += [tuple(start + i for i in f.vertices) for f in me.polygons]
    b.export("stones")


if __name__ == "__main__":
    reeds(0)
    reeds(1)
    flowers()
    tuft()
    agave()
    stones()
