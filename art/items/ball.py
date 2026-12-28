"""The ball (origin at its centre) and the tee peg."""
import math

import bpy
import numpy as np
from PIL import Image

import bake
from nodes import Surface, attribute, material, mix, noise, position, smooth
from shapes import finish, lathe, reset
from stuff import lettering, oak

RADIUS = 0.02135
DIMPLE = 0.00203


def cube_sphere(n):
    """Unit directions, faces and texture positions; all sizes share one texture layout."""
    t = np.linspace(-1, 1, n + 1)
    a, b = np.meshgrid(np.tan(t * math.pi / 4), np.tan(t * math.pi / 4), indexing="ij")
    one = np.ones_like(a)
    sides = [(a, b, one), (b, a, -one), (one, a, b), (-one, b, a), (b, one, a), (a, -one, b)]
    verts, faces, uvs = [], [], []
    gap = 0.012
    for s, side in enumerate(sides):
        v = np.stack(side, -1).reshape(-1, 3)
        verts.append(v / np.linalg.norm(v, axis=1, keepdims=True))
        i, j = np.meshgrid(np.arange(n), np.arange(n), indexing="ij")
        k = (i * (n + 1) + j).ravel() + s * (n + 1) ** 2
        faces.append(np.stack([k, k + n + 1, k + n + 2, k + 1], 1))
        u, w = np.meshgrid(np.linspace(0, 1, n + 1), np.linspace(0, 1, n + 1), indexing="ij")
        uvs.append(np.stack([(s % 3 + gap + u * (1 - 2 * gap)) / 3, (s // 3 + gap + w * (1 - 2 * gap)) / 2], -1).reshape(-1, 2))
    return np.concatenate(verts), np.concatenate(faces), np.concatenate(uvs)


def sphere(n, radius, mat):
    d, f, uv = cube_sphere(n)
    me = bpy.data.meshes.new("ball")
    me.from_pydata((d * (radius if np.isscalar(radius) else radius[:, None])).tolist(), [], f.tolist())
    me.uv_layers.new(name="UVMap").data.foreach_set("uv", uv[f.ravel()].astype(np.float32).ravel())
    return finish(me, mat, "ball", smooth=180), d


def dimples():
    """362 evenly spread directions in the usual twenty-triangle pattern."""
    g = (1 + 5 ** 0.5) / 2
    ico = np.array([(-1, g, 0), (1, g, 0), (-1, -g, 0), (1, -g, 0), (0, -1, g), (0, 1, g), (0, -1, -g), (0, 1, -g), (g, 0, -1), (g, 0, 1), (-g, 0, -1), (-g, 0, 1)])
    tris = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
        (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    pts = {}
    for t in tris:
        for i in range(7):
            for j in range(7 - i):
                p = (ico[t[0]] * i + ico[t[1]] * j + ico[t[2]] * (6 - i - j)) / 6
                p /= np.linalg.norm(p)
                pts[tuple(np.round(p, 5))] = p
    p = np.array(list(pts.values()))
    for _ in range(60):
        d = p[:, None] - p[None]
        r = np.linalg.norm(d, axis=2) + np.eye(len(p))
        p += 0.0004 * (d / r[..., None] ** 4).sum(1) * 0.02
        p /= np.linalg.norm(p, axis=1, keepdims=True)
    return p


def surface():
    line, number = attribute("line"), attribute("number")
    s = Surface(mix((0.78, 0.78, 0.77), (0.72, 0.72, 0.70), noise(0.012, 5)), 0.26 + 0.12 * noise(0.006, 5))
    s = s.under(Surface((0.06, 0.06, 0.065), 0.3), smooth(0.4, 0.6, line))
    s = s.under(Surface((0.60, 0.05, 0.04), 0.3), smooth(0.4, 0.6, number))
    return s.under(Surface((0.42, 0.44, 0.33), 0.55), smooth(0.86, 1.0, noise(0.005, 6)) * 0.35)


def ball():
    reset()
    d, _, _ = cube_sphere(320)
    p = dimples()
    from scipy.spatial import cKDTree
    away = cKDTree(p).query(d)[0] * RADIUS
    t = np.clip(away / DIMPLE, 0, 1.15)
    # Shallow bowl with a slightly rounded lip.
    depth = 0.00025 * np.clip(1 - t ** 2, 0, 1)
    fine, d = sphere(320, RADIUS - depth, material("ball", surface))
    x, y, z = (d * RADIUS * 1000).T
    front = y > 0
    line = front & (np.abs(z) < 0.45) & (np.abs(x) < 10) | front & (np.abs(x) > 8) & (np.abs(x) < 11.5) & (np.abs(z) < (11.5 - np.abs(x)) * 0.55)
    digit = np.asarray(Image.open(lettering("1", "ball_number", 256, 256, 230)), np.float32) / 255
    u, v = np.clip(((-x / 7 + 0.5) * 255), 0, 255).astype(int), np.clip(((0.5 - (z - 6) / 7) * 255), 0, 255).astype(int)
    number = digit[v, u] * front * (np.abs(x) < 3.4) * (np.abs(z - 6) < 3.4)
    for name, value in (("line", line), ("number", number)):
        fine.data.attributes.new(name, "FLOAT", "POINT").data.foreach_set("value", value.astype(np.float32))
    lods = [sphere(n, RADIUS - 0.00008, fine.data.materials[0])[0] for n in (16, 8, 4)]
    m = bake.bake(lods[0], "ball", 1024, source=fine, reach=0.0006, ao_distance=0.0012)
    for ob in lods:
        bake.use(ob, m)
    bake.export("ball", lods)


def tee_peg():
    reset()
    top = 0.040

    def look():
        _, _, z = position()
        wood = oak((1.0, 0.95, 0.9), 0.05, "z", 0.4)
        wood.height = 0.0
        paint = Surface((0.76, 0.76, 0.74), 0.3, 0.0, 0.00004)
        # Painted cup, one wide and one narrow ring.
        rings = smooth(0.0300, 0.0303, z) + smooth(0.0240, 0.0243, z) * smooth(0.0273, 0.0270, z) + smooth(0.0205, 0.0208, z) * smooth(0.0220, 0.0217, z)
        return wood.under(paint, rings)
    m = material("tee_peg", look)
    # The ball sits in the cup: its centre is 0.0599 m above the ground.
    profile = [(0, top - 0.0028), (0.0030, top - 0.0023), (0.0052, top - 0.0008), (0.0058, top), (0.0062, top - 0.0003), (0.0062, top - 0.0016), (0.0050, top - 0.0050),
        (0.0034, top - 0.0095), (0.0024, top - 0.014), (0.0023, 0.0), (0.0023, -0.020), (0.0006, -0.0315), (0, -0.032)]
    lods = [lathe(profile[::-1], m, sides=n, smooth=50) for n in (28, 12, 6)]
    for ob in lods:
        bake.unroll(ob, (0.01, 0.01, 0.98, 0.98))
    done = bake.bake(lods[0], "tee_peg", 256, ao_distance=0.004)
    for ob in lods:
        bake.use(ob, done)
    bake.export("tee_peg", lods)


def build():
    ball()
    tee_peg()
