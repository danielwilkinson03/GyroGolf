"""Renders leafy branches in Blender into the picture atlases ("cards") that the trees are built from.

    python art/nature/cards.py [broad_a broad_b spruce pine palm bush broad_a_bare broad_b_bare bush_bare]
The _bare ones are the same branches in winter and need no downloaded sources.
Each atlas has 2 x 2 branches, stem at the bottom middle: <name>_albedo.png (with alpha), <name>_normal.png.
"""
import math
import random
import sys

import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

from common import *

CELL = 512


def tex(asset: str, part: str) -> dict:
    d = f"{SRC}/{asset}/textures/"
    pick = lambda kind: next(d + e % kind for e in (part + "_%s_1k.png", part + "_%s_1k.jpg") if os.path.exists(d + e % kind))
    return {"diff": pick("diff"), "alpha": pick("alpha")}


def library(asset: str, names: list, part: str, tint, ao=0.55, ao_dist=0.25) -> list:
    """Sprig meshes turned so the stem points along +y and the leaves face +z, with the base at the origin."""
    mat = data_material(asset + part, tex(asset, part), tint, ao, ao_dist)
    out = []
    for o in append(asset, names):
        me = o.data
        v = np.empty(len(me.vertices) * 3)
        me.vertices.foreach_get("co", v)
        v = v.reshape(-1, 3)
        c = v.mean(0)
        direction = Vector(c) if np.linalg.norm(c) > 0.02 else Vector((0, 1, 0))
        normal = Vector(np.linalg.svd(v - c, full_matrices=False)[2][2])
        if normal.z < 0:
            normal.negate()
        me.transform(frame(direction, normal).transposed().to_4x4())
        me.materials.clear()
        me.materials.append(mat)
        out.append(me)
    assert out, asset
    return out


def put(me, at: Vector, direction: Vector, normal: Vector, scale: float) -> None:
    o = bpy.data.objects.new("leaf", me)
    o.matrix_world = Matrix.Translation(at) @ frame(direction, normal).to_4x4() @ Matrix.Scale(scale, 4)
    bpy.context.scene.collection.objects.link(o)


def stem(points: list, r0: float, r1: float, mat) -> None:
    n = len(points)
    v, f, _ = tube(points, [r0 + (r1 - r0) * i / (n - 1) for i in range(n)], 6)
    me = bpy.data.meshes.new("stem")
    me.from_pydata(v, [], f)
    me.materials.append(mat)
    bpy.context.scene.collection.objects.link(bpy.data.objects.new("stem", me))


def plain(name: str, color) -> bpy.types.Material:
    m = data_material(name, {}, (1, 1, 1), 0.5, 0.2)
    node = next(n for n in m.node_tree.nodes if n.type == "VECT_MATH" and n.operation == "MULTIPLY")
    m.node_tree.links.remove(node.inputs[0].links[0])
    node.inputs[0].default_value = color
    return m


def curve(rng, start: Vector, angle: float, length: float, bend: float, steps=8, sag=0.0) -> list:
    pts, a, p = [start.copy()], angle, start.copy()
    for i in range(steps):
        a += bend / steps + rng.uniform(-0.08, 0.08)
        p = p + Vector((math.sin(a), math.cos(a), -sag * i / steps)) * (length / steps)
        pts.append(p.copy())
    return pts


def leafy(rng, sprigs, mat, size: float, density: float, scale: float, side_len=0.5, sides=9, spread=0.9) -> None:
    """A spray: one main stem, alternating side stems, sprigs all along them."""
    main = curve(rng, Vector((0, 0, 0)), rng.uniform(-0.1, 0.1), size * 0.86, rng.uniform(-0.3, 0.3))
    stem(main, 0.011 * size, 0.003 * size, mat)
    stems = [(main, 0.25)]
    for i in range(sides):
        t = 0.12 + 0.8 * i / sides
        p = main[0].lerp(main[-1], 0) if t <= 0 else main[int(t * 8)].lerp(main[min(int(t * 8) + 1, 8)], t * 8 % 1)
        sign = 1 if i % 2 else -1
        reach = size * side_len * (1.0 - 0.55 * t) * rng.uniform(0.8, 1.1)
        side = curve(rng, p, sign * spread * rng.uniform(0.8, 1.15), reach, -sign * 0.5, 8)
        stem(side, 0.006 * size, 0.002 * size, mat)
        stems.append((side, 0.12))
    for pts, first in stems:
        length = (pts[-1] - pts[0]).length
        for k in range(max(2, int(length * density))):
            t = first + (1 - first) * (k + rng.random()) / max(2, int(length * density)) * 0.999
            i = min(int(t * 8), 7)
            p = pts[i].lerp(pts[i + 1], t * 8 - i)
            d = (pts[i + 1] - pts[i]).normalized()
            d = Matrix.Rotation(rng.choice((-1, 1)) * rng.uniform(0.2, 1.2), 3, "Z") @ d
            d.z += rng.uniform(-0.35, 0.45)
            n = Vector((rng.gauss(0, 0.45), rng.gauss(0, 0.45), 1))
            put(rng.choice(sprigs), p + Vector((0, 0, rng.uniform(-0.05, 0.05) * size)), d, n, scale * rng.uniform(0.75, 1.15))


def twiggy(rng, mat, size: float, thick: float, sides=11, side_len=0.62, spread=0.75) -> None:
    """The same kind of spray without its leaves: stems that fork twice into ever finer twigs."""

    def grow(start: Vector, angle: float, length: float, radius: float, bend: float, level: int) -> None:
        pts = curve(rng, start, angle, length, bend)
        stem(pts, radius, max(radius * 0.45, 0.0026 * thick), mat)
        if level == 3:
            return
        count = [sides, 6, 3][level]
        for i in range(count):
            t = 0.1 + 0.86 * (i + rng.uniform(0, 0.6)) / count
            p = pts[int(t * 8)].lerp(pts[min(int(t * 8) + 1, 8)], t * 8 % 1)
            sign = 1 if i % 2 else -1
            reach = length * side_len * (1.0 - 0.5 * t) * rng.uniform(0.7, 1.1)
            grow(p, angle + bend * t + sign * spread * rng.uniform(0.6, 1.1), reach, radius * 0.62, -sign * 0.45, level + 1)

    grow(Vector((0, 0, 0)), rng.uniform(-0.1, 0.1), size * 0.86, 0.0075 * thick, rng.uniform(-0.3, 0.3), 0)


def frond(rng, size: float) -> None:
    """Palm frond, modelled leaflet by leaflet."""
    spine = curve(rng, Vector((0, 0, 0)), 0.0, size * 0.93, rng.uniform(-0.15, 0.15), 24)
    stem(spine, 0.012 * size, 0.003 * size, plain("spine", (0.19, 0.2, 0.06)))
    v, f, c = [], [], []
    for i in range(2, 24):
        for k in range(4):
            for sign in (-1, 1):
                t = (i + k / 4) / 24.5
                p = spine[i].lerp(spine[min(i + 1, 24)], k / 4)
                length = size * 0.27 * math.sin(math.pi * min(1, 0.16 + 0.8 * t)) ** 0.7 * rng.uniform(0.85, 1.05)
                a = sign * (1.15 - 0.75 * t) + rng.uniform(-0.09, 0.09)
                d = Vector((math.sin(a), math.cos(a), rng.uniform(-0.2, 0.25))).normalized()
                w = d.cross(Vector((0, 0, 1))).normalized() * size * 0.0065
                tint = rng.uniform(0.75, 1.2)
                base = len(v)
                for s, width in ((0, 0.5), (0.3, 1), (0.7, 0.75), (1, 0.05)):
                    q = p + d * length * s + Vector((0, 0, -0.1 * length * s * s))
                    v += [q - w * width, q + Vector((0, 0, 0.004 * size * width)), q + w * width]
                    shade = tint * (0.8 + 0.35 * s)
                    dry = max(0.0, s - 0.85) * rng.random() * 3
                    c += [(0.055 * shade + 0.2 * dry, 0.115 * shade + 0.1 * dry, 0.022 * shade, 1)] * 3
                for s in range(3):
                    b = base + s * 3
                    f += [(b, b + 1, b + 4, b + 3), (b + 1, b + 2, b + 5, b + 4)]
    me = bpy.data.meshes.new("frond")
    me.from_pydata(v, [], f)
    layer = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    layer.data.foreach_set("color", np.array(c, np.float32).ravel())
    me.materials.append(data_material("frond", {}, (1, 1, 1), 0.5, 0.15))
    bpy.context.scene.collection.objects.link(bpy.data.objects.new("frond", me))


def branch(kind: str, variant: int) -> float:
    """Builds one branch and returns the width of the square it fills, in metres."""
    rng = random.Random(kind + str(variant))
    if kind == "broad_a":
        s = library("tree_small_02", [f"tree_small_02_leaves_{k}_LOD0" for k in "abcd"], "tree_small_02_leaves", (0.95, 1.0, 0.85))
        leafy(rng, s, plain("w", (0.1, 0.075, 0.05)), 1.5, 17, 0.85, 0.62, 11)
        return 1.75
    if kind == "broad_b":
        s = library("island_tree_01", [f"island_tree_01_leaves_{k}_LOD1" for k in "abc"], "island_tree_01_leaves", (0.85, 1.12, 0.9))
        leafy(rng, s, plain("w", (0.13, 0.1, 0.07)), 1.2, 27, 0.8, 0.6, 11)
        return 1.42
    if kind == "bush":
        s = library("tree_small_02", [f"tree_small_02_leaves_{k}_LOD0" for k in "abcd"], "tree_small_02_leaves", (0.8, 0.8, 0.6))
        leafy(rng, s, plain("w", (0.1, 0.075, 0.05)), 0.8, 44, 0.4, 0.62, 11)
        return 0.96
    if kind == "broad_a_bare":
        twiggy(rng, plain("w", (0.175, 0.145, 0.115)), 1.5, 1.5)
        return 1.75
    if kind == "broad_b_bare":
        twiggy(rng, plain("w", (0.20, 0.165, 0.13)), 1.2, 1.2)
        return 1.42
    if kind == "bush_bare":
        twiggy(rng, plain("w", (0.17, 0.12, 0.085)), 0.8, 0.8)
        return 0.96
    if kind == "spruce":
        names = [f"fir_tree_01_twig_{k}_LOD1" for k in ("main_a", "main_c", "tip_d", "tip_b")]
        s = library("fir_tree_01", names, "fir_tree_01_twig", (1.15, 1.2, 1.1), 0.4)
        wood = plain("w", (0.07, 0.05, 0.035))
        spine = curve(rng, Vector((0, 0, 0)), 0.0, 2.0, rng.uniform(-0.15, 0.15))
        stem(spine, 0.016, 0.005, wood)
        for k in range(17):
            t = 0.08 + 0.82 * k / 17
            p = spine[int(t * 8)]
            sign = 1 if k % 2 else -1
            d = Vector((sign * rng.uniform(0.7, 1.0) * (1.15 - t), 0.75, rng.uniform(-0.1, 0.1)))
            put(s[k % 4], p, d, Vector((rng.gauss(0, 0.25), 0, 1)), rng.uniform(0.42, 0.55) * (1.15 - 0.45 * t))
        put(s[2], spine[5], Vector((0, 1, 0)), Vector((0, 0, 1)), 0.45)
        return 2.35
    if kind == "pine":
        s = library("pine_tree_01", [f"pine_tree_01_twig_{k}_LOD1" for k in "abcfg"], "pine_tree_01_twig", (0.85, 1.35, 0.95), 0.5)
        leafy(rng, s, plain("w", (0.12, 0.08, 0.055)), 1.55, 9, 0.62, 0.55, 9, 0.75)
        return 1.95
    if kind == "palm":
        frond(rng, 3.2)
        return 3.3
    raise ValueError(kind)


def bake(kind: str) -> None:
    color = np.zeros((CELL * 2, CELL * 2, 4), np.float32)
    normal = np.zeros_like(color)
    for i in range(4):
        scene = reset(CELL, CELL, 24)
        width = branch(kind, i)
        ortho_camera(scene, (0, width / 2 - 0.01, 10), (0, 0, 0), width)
        r, c = divmod(i, 2)
        at = (slice(r * CELL, (r + 1) * CELL), slice(c * CELL, (c + 1) * CELL))
        color[at] = render(scene, "card")
        use_normals(True)
        normal[at] = render(scene, "card_n")
    alpha = np.clip(color[..., 3], 0, 1)
    rgb = bleed(srgb(color[..., :3]), alpha)
    n = bleed(normal[..., :3], alpha) * 2 - 1
    n[..., 2] = np.abs(n[..., 2])          # leaves are two-sided: always face the viewer
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-4)
    save(f"{OUT}/{kind}_albedo.png", np.dstack([rgb, alpha]))
    if not kind.endswith("_bare"):         # twigs are too thin to need their own relief
        save(f"{OUT}/{kind}_normal.png", n * 0.5 + 0.5)
    print(kind, "cover %.2f" % (alpha > 0.5).mean(), "mean linear", color[..., :3][alpha > 0.5].mean(0).round(3))


if __name__ == "__main__":
    for name in sys.argv[1:] or ["broad_a", "broad_b", "bush", "spruce", "pine", "palm", "broad_a_bare", "broad_b_bare", "bush_bare"]:
        bake(name)
