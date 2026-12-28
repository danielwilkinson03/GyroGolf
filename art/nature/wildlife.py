"""Models the birds and butterflies in Blender: python art/nature/wildlife.py

goose, goose_grazing, duck: at rest, origin under the feet or on the waterline. bird, hawk, goose_flying, butterfly:
wings spread, for the game to flap. All face -z in the game (+y here). Vertex colour is the paint; uv.x says how far
out along a wing a point is (0 body, 1 tip), uv.y how much it bobs (0 feet, 1 head).
"""
import math
import random

import bpy
import numpy as np
from mathutils import Vector

from common import *

BLACK, WHITE = (0.012, 0.012, 0.014), (0.72, 0.70, 0.66)


def mix(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(x + (y - x) * t for x, y in zip(a, b))


class Animal:
    def __init__(self, seed=1):
        self.v, self.f, self.c, self.uv = [], [], [], []
        self.rng = random.Random(seed)

    def loft(self, rings, sides, paint, bob=lambda p: 0.0):
        """rings: (centre, half width, half height). The ring stands across the way from one centre to the next."""
        start = len(self.v)
        for i, (at, w, h) in enumerate(rings):
            at = Vector(at)
            along = (Vector(rings[min(i + 1, len(rings) - 1)][0]) - Vector(rings[max(i - 1, 0)][0])).normalized()
            up = Vector((1, 0, 0)).cross(along).normalized()
            for s in range(sides):
                a = 2 * math.pi * s / sides
                p = at + Vector((1, 0, 0)) * math.sin(a) * w + up * math.cos(a) * h
                self.v.append(p)
                self.c.append(paint(i / (len(rings) - 1), math.cos(a), p))
                self.uv.append((0.0, bob(p)))
        for i in range(len(rings) - 1):
            for s in range(sides):
                a, b = start + i * sides + s, start + i * sides + (s + 1) % sides
                self.f.append((a, b, b + sides, a + sides))
        for ring, order in ((0, 1), (len(rings) - 1, -1)):
            self.f.append(tuple(start + ring * sides + s for s in range(sides))[::order])

    def wing(self, side, outline, paint, at=(0, 0, 0), camber=0.12):
        """outline: (out, front y, back y, z) from shoulder to tip, front view flat, a little arched from front to back."""
        start = len(self.v)
        far = outline[-1][0]
        for out, front, back, z in outline:
            for k in range(4):
                t = k / 3
                y = front + (back - front) * t
                arch = camber * (front - back) * math.sin(math.pi * min(t * 1.3, 1.0))
                self.v.append(Vector(at) + Vector((side * out, y, z + arch)))
                self.c.append(paint(out / far, t))
                self.uv.append((out / far, 0.0))
        for i in range(len(outline) - 1):
            for k in range(3):
                a = start + i * 4 + k
                q = (a, a + 1, a + 5, a + 4)
                self.f.append(q if side < 0 else q[::-1])

    def export(self, name):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.v, [], self.f)
        me.update()
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        col = me.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
        col.data.foreach_set("color", np.array([(*c, 1.0) for c in self.c], np.float32).ravel())
        uv = me.uv_layers.new(name="UVMap")
        corner = np.empty(len(me.loops), np.int32)
        me.loops.foreach_get("vertex_index", corner)
        # glTF counts v from the top.
        uv.data.foreach_set("uv", np.array([(u, 1.0 - w) for u, w in self.uv], np.float32)[corner].ravel())
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}.glb", export_format="GLB", export_yup=True, export_animations=False,
                                  export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_materials="NONE")
        me.calc_loop_triangles()
        print(name, len(me.loop_triangles), "triangles")


def goose_paint(rng):
    """A Canada goose: barred brown back, pale chest, white under the tail, black tail."""
    def paint(t, up, p):
        bar = 0.82 + 0.36 * (math.sin(p.y * 95 + p.x * 20) * 0.5 + 0.5) * rng.uniform(0.7, 1.2)
        back, chest = (0.115, 0.080, 0.050), (0.42, 0.35, 0.27)
        c = mix(chest, back, up * 1.6 + 0.75 - max(0.0, t - 0.68) * 5.0)
        c = tuple(v * bar for v in c)
        if t < 0.16:
            c = BLACK if up > -0.3 else WHITE
        elif t < 0.34 and up < 0.0:
            c = mix(c, WHITE, 0.9)
        return c
    return paint


def neck_paint(t, up, p):
    return WHITE if 0.60 < t < 0.74 and up < 0.15 else (0.02, 0.018, 0.018) if t > 0.05 else (0.16, 0.12, 0.09)


def goose(name: str, grazing: bool):
    g = Animal(3)
    bob = lambda p: min(max((p.z - 0.34) / 0.5, 0.0), 1.0)
    body = [((0, -0.44, 0.40), 0.015, 0.01), ((0, -0.36, 0.40), 0.05, 0.025), ((0, -0.26, 0.385), 0.095, 0.07), ((0, -0.13, 0.37), 0.13, 0.115),
            ((0, 0.02, 0.36), 0.145, 0.14), ((0, 0.15, 0.37), 0.13, 0.135), ((0, 0.25, 0.395), 0.09, 0.10), ((0, 0.31, 0.43), 0.04, 0.05)]
    g.loft(body, 12, goose_paint(g.rng), bob)
    if grazing:
        neck = [((0, 0.20, 0.42), 0.065, 0.07), ((0, 0.33, 0.44), 0.042, 0.045), ((0, 0.43, 0.38), 0.032, 0.034), ((0, 0.49, 0.27), 0.028, 0.03),
                ((0, 0.52, 0.16), 0.028, 0.03), ((0, 0.545, 0.10), 0.036, 0.040), ((0, 0.57, 0.055), 0.030, 0.032), ((0, 0.585, 0.02), 0.013, 0.012)]
    else:
        neck = [((0, 0.20, 0.42), 0.065, 0.07), ((0, 0.29, 0.50), 0.045, 0.048), ((0, 0.325, 0.60), 0.032, 0.035), ((0, 0.33, 0.70), 0.028, 0.03),
                ((0, 0.335, 0.78), 0.030, 0.032), ((0, 0.37, 0.825), 0.037, 0.040), ((0, 0.42, 0.825), 0.030, 0.030), ((0, 0.475, 0.812), 0.012, 0.010)]
    g.loft(neck, 8, neck_paint, bob)
    for side in (-1, 1):
        x = side * 0.055
        g.loft([((x, 0.0, 0.27), 0.022, 0.022), ((x, -0.01, 0.13), 0.010, 0.010), ((x, 0.0, 0.015), 0.009, 0.009)], 4, lambda t, up, p: BLACK)
        g.loft([((x, -0.02, 0.012), 0.010, 0.006), ((x, 0.09, 0.010), 0.045, 0.004)], 4, lambda t, up, p: BLACK)
    g.export(name)


def duck():
    """A mallard drake, afloat."""
    d = Animal(5)
    brown, grey = (0.10, 0.045, 0.025), (0.36, 0.34, 0.31)

    def paint(t, up, p):
        if t < 0.18:
            return BLACK if up > -0.2 else WHITE
        c = mix(grey, (0.15, 0.11, 0.08), up * 1.4)
        return mix(c, brown, (t - 0.70) * 9.0)

    def head(t, up, p):
        if t < 0.24:
            return brown if t < 0.1 else WHITE
        return (0.008, 0.065, 0.032) if t < 0.80 else (0.40, 0.33, 0.05)

    d.loft([((0, -0.28, 0.12), 0.012, 0.01), ((0, -0.21, 0.085), 0.05, 0.03), ((0, -0.12, 0.055), 0.085, 0.07), ((0, 0.0, 0.04), 0.10, 0.09),
            ((0, 0.12, 0.05), 0.085, 0.085), ((0, 0.19, 0.075), 0.045, 0.05)], 10, paint)
    d.loft([((0, 0.13, 0.09), 0.045, 0.05), ((0, 0.165, 0.15), 0.030, 0.032), ((0, 0.18, 0.20), 0.032, 0.034), ((0, 0.205, 0.235), 0.036, 0.036),
            ((0, 0.24, 0.23), 0.026, 0.024), ((0, 0.30, 0.215), 0.014, 0.006)], 8, head)
    d.export("duck")


def flyer(name, length, span, chord, back, below, tail, neck=0.0, head=None, fingers=0.0):
    """Any flying bird. Lengths in metres; `neck` is how far the head reaches ahead of the wings."""
    b = Animal(9)
    w = length * 0.115
    front = length * 0.32

    def paint(t, up, p):
        c = mix(below, back, up * 1.5 + 0.5)
        return tail if t < 0.12 else head if head and t > 0.72 else c

    rings = [((0, -length * 0.5, 0), w * 1.1, 0.01), ((0, -length * 0.36, 0), w * 0.6, w * 0.35), ((0, -length * 0.12, 0), w, w * 0.9), ((0, length * 0.12, 0), w, w)]
    if neck:
        rings += [((0, front, 0.0), w * 0.42, w * 0.42), ((0, front + neck * 0.8, 0.0), w * 0.33, w * 0.33), ((0, front + neck, 0.0), w * 0.42, w * 0.4), ((0, front + neck * 1.3, 0), w * 0.1, w * 0.08)]
    else:
        rings += [((0, front, 0.01), w * 0.62, w * 0.62), ((0, front + length * 0.1, 0.01), w * 0.45, w * 0.42), ((0, front + length * 0.18, 0), 0.004, 0.004)]
    b.loft(rings, 8, paint)
    half = span / 2
    y = length * 0.13
    shape = [(w * 0.5, 0.42, -0.58, 0.0), (0.28, 0.52, -0.52, 0.03), (0.52, 0.55, -0.36, 0.035), (0.76, 0.36, -0.36 - fingers * 0.2, 0.02), (1.0, -0.06, -0.28 - fingers * 0.3, 0.0)]
    outline = [(x if i == 0 else x * half, y + f * chord, y + r * chord, z * half) for i, (x, f, r, z) in enumerate(shape)]
    edge = tuple(c * 0.35 for c in back)
    for side in (-1, 1):
        b.wing(side, outline, lambda out, t: mix(back, edge, max(out - 0.62, t - 0.55) * 2.6), at=(0, 0, w * 0.3))
    b.export(name)


def butterfly():
    b = Animal(2)
    b.loft([((0, -0.012, 0), 0.0015, 0.0015), ((0, 0.0, 0), 0.0022, 0.0022), ((0, 0.012, 0), 0.001, 0.001)], 4, lambda t, up, p: BLACK)

    def paint(out, t):                  # white; the game tints each one
        return (0.05, 0.045, 0.04) if out > 0.85 or t > 0.9 and out > 0.3 else (0.8, 0.8, 0.8)

    for side in (-1, 1):
        b.wing(side, [(0.001, 0.010, 0.0, 0), (0.020, 0.026, 0.0, 0), (0.034, 0.028, 0.008, 0)], paint, camber=0.0)
        b.wing(side, [(0.001, 0.0, -0.010, 0), (0.016, 0.001, -0.024, 0), (0.026, -0.004, -0.018, 0)], paint, camber=0.0)
    b.export("butterfly")


if __name__ == "__main__":
    goose("goose", False)
    goose("goose_grazing", True)
    duck()
    flyer("bird", 0.30, 0.62, 0.13, (0.030, 0.028, 0.030), (0.07, 0.06, 0.055), (0.02, 0.02, 0.02))
    flyer("gull", 0.42, 1.10, 0.15, (0.42, 0.44, 0.47), (0.75, 0.75, 0.74), (0.78, 0.78, 0.77), head=(0.78, 0.78, 0.77))
    flyer("hawk", 0.52, 1.25, 0.27, (0.085, 0.050, 0.030), (0.40, 0.33, 0.25), (0.26, 0.085, 0.035), fingers=1.0)
    flyer("goose_flying", 0.62, 1.60, 0.26, (0.105, 0.075, 0.050), (0.30, 0.25, 0.20), BLACK, neck=0.30, head=(0.02, 0.018, 0.018))
    butterfly()
