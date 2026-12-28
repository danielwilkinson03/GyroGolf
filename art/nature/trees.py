"""Models every tree and bush in Blender and exports it with three detail levels.

    python art/nature/trees.py [names...]
<name>.glb has meshes lod0, lod1 and lod2, each with a "bark" and a "leaves" surface.
Vertex colour: r = how open to the sky (1 outside, darker inside the crown), g = how much it sways, b = random.
Shapes follow the crowns the ball physics uses (docs/ARCHITECTURE.md, course data): broadleaf from 25% of the
height, conifer cone from 10%, palm from 78%, tall pine from 45%, bush from the ground.
"""
import math
import random
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

from common import *

# name: kind, height, crown radius, card atlas, card size in metres, cards at lod0
SPECIES = {
    "oak_a": ("broad", 14.0, 6.4, "broad_a", 2.9, 620),
    "oak_b": ("broad", 15.0, 5.0, "broad_a", 2.7, 540),
    "lime_a": ("broad", 15.0, 4.0, "broad_b", 2.4, 480),
    "lime_b": ("broad", 14.0, 3.0, "broad_b", 2.2, 380),
    "spruce_a": ("cone", 16.0, 3.4, "spruce", 0, 0),
    "spruce_b": ("cone", 15.0, 2.5, "spruce", 0, 0),
    "pine_a": ("pine", 20.0, 4.2, "pine", 2.5, 340),
    "pine_b": ("pine", 19.0, 3.4, "pine", 2.3, 280),
    "palm_a": ("palm", 11.0, 2.9, "palm", 0, 0),
    "palm_b": ("palm", 9.0, 2.6, "palm", 0, 0),
    "bush_a": ("bush", 1.8, 1.15, "bush", 0.95, 120),
    "bush_b": ("bush", 1.5, 0.95, "bush", 0.8, 100),
}


class Build:
    """Collects one mesh: bark tubes and leaf cards."""

    def __init__(self):
        self.v, self.f, self.uv, self.n, self.c, self.mat = [], [], [], [], [], []

    def add(self, verts, faces, uvs, normals, colors, mat):
        base = len(self.v)
        self.v += verts
        self.n += normals
        self.c += colors
        self.uv += uvs
        self.f += [tuple(i + base for i in f) for f in faces]
        self.mat += [mat] * len(faces)

    def bark(self, points, radii, sides, sway=(0.0, 0.0), shade=(1.0, 1.0)):
        v, f, uv = tube(points, radii, sides)
        n = sides + 1
        rings = len(points)
        normals, colors, uvs = [], [], []
        around = max(1, round(2 * math.pi * radii[0] / 0.9))
        for i, p in enumerate(v):
            ring = i // n
            t = ring / (rings - 1)
            normals.append((p - points[ring]).normalized())
            colors.append((shade[0] + (shade[1] - shade[0]) * t, sway[0] + (sway[1] - sway[0]) * t, 0.5, 1))
            uvs.append((uv[i][0] * around, uv[i][1] / 0.9))
        self.add(v, f, uvs, normals, colors, 0)

    def card(self, rng, at, direction, normal, size, center, squash, shade, sway, rows, crop=0.0, bend=0.25, soft=0.75, width=1.0):
        """A bent picture of a leafy branch, stem at `at`, growing along `direction`."""
        m = frame(direction, normal)
        cell = rng.randrange(4)
        u0, v0 = (cell % 2) * 0.5, 0.5 - (cell // 2) * 0.5
        flip = rng.random() < 0.5
        cols = 2 if rows > 1 else 1
        verts, uvs, normals, colors, faces = [], [], [], [], []
        tone = rng.random()
        for r in range(rows + 1):
            t = r / rows
            for c in range(cols + 1):
                s = c / cols * 2 - 1
                k = s * (0.5 - crop)
                drop = -bend * size * t * t - 0.12 * size * abs(s) * (cols > 1)
                p = at + m.col[0] * (k * size * width) + m.col[1] * (t * size) + m.col[2] * drop
                verts.append(p)
                uvs.append((u0 + 0.5 * (0.5 + (-k if flip else k)), v0 + 0.5 * t))
                out = Vector(((p.x - center.x) / squash.x, (p.y - center.y) / squash.y, (p.z - center.z) / squash.z))
                out = out.normalized() if out.length > 1e-3 else Vector((0, 0, 1))
                normals.append((out * soft + m.col[2] * (1 - soft)).normalized())
                colors.append((shade(p), sway * (0.35 + 0.65 * t), tone, 1))
        for r in range(rows):
            for c in range(cols):
                a = r * (cols + 1) + c
                faces.append((a, a + 1, a + cols + 2, a + cols + 1))
        self.add(verts, faces, uvs, normals, colors, 1)

    def mesh(self, name, mats):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.v, [], self.f)
        me.polygons.foreach_set("material_index", self.mat)
        me.polygons.foreach_set("use_smooth", [True] * len(self.f))
        loops = np.array([i for f in self.f for i in f])
        me.uv_layers.new(name="UVMap").data.foreach_set("uv", np.array(self.uv, np.float32)[loops].ravel())
        # Byte colours are exported as they are; float colours would be too large in the file.
        me.color_attributes.new("Col", "FLOAT_COLOR", "POINT").data.foreach_set("color", np.array(self.c, np.float32).ravel())
        for m in mats:
            me.materials.append(m)
        me.normals_split_custom_set_from_vertices([tuple(n) for n in self.n])
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        return o


def colonize(rng, targets: np.ndarray, trunk: list, step: float, reach: float, kill: float):
    """Space colonisation: branches grow towards free crown space, which is how real crowns fill in."""
    pos = [np.array(p) for p in trunk]
    parent = [i - 1 for i in range(len(trunk))]
    alive = targets.copy()
    for _ in range(120):
        if not len(alive):
            break
        nodes = np.array(pos)
        d = np.linalg.norm(alive[:, None] - nodes[None], axis=2)
        near = d.argmin(1)
        dist = d[np.arange(len(alive)), near]
        grown = False
        for i in np.unique(near[dist < reach]):
            pull = alive[(near == i) & (dist < reach)] - nodes[i]
            g = (pull / np.linalg.norm(pull, axis=1, keepdims=True)).mean(0)
            if parent[i] >= 0:                      # keep some of the old direction: smoother limbs
                old = nodes[i] - nodes[parent[i]]
                g = g + 0.45 * old / (np.linalg.norm(old) + 1e-6)
            g += np.array([rng.gauss(0, 0.12) for _ in range(3)])
            new = nodes[i] + g / (np.linalg.norm(g) + 1e-6) * step
            if min(np.linalg.norm(new - p) for p in pos) > step * 0.35:
                pos.append(new)
                parent.append(int(i))
                grown = True
        alive = alive[np.linalg.norm(alive[:, None] - np.array(pos)[None], axis=2).min(1) > kill]
        if not grown:
            break
    return pos, parent


def limbs(pos, parent, r_tip: float, r_base: float):
    """Splits the branch tree into chains, thickest first, with pipe-model radii."""
    n = len(pos)
    kids = [[] for _ in range(n)]
    for i, p in enumerate(parent):
        if p >= 0:
            kids[p].append(i)
    area = [0.0] * n
    for i in range(n - 1, -1, -1):
        area[i] = max(sum(area[k] for k in kids[i]), 1.0) if kids[i] else 1.0
    top = area[0]
    radius = [r_tip + (r_base - r_tip) * (a / top) ** 0.6 for a in area]
    chains, stack = [], [0]
    while stack:
        i = stack.pop()
        start = parent[i] if parent[i] >= 0 else i
        chain = [start] if start != i else []
        chain.append(i)
        while kids[i]:
            order = sorted(kids[i], key=lambda k: -area[k])
            stack += order[1:]
            i = order[0]
            chain.append(i)
        if len(chain) > 1:
            chains.append(chain)
    tips = [i for i in range(n) if not kids[i]]
    return chains, radius, tips


def crown_shape(kind: str, h: float, r: float):
    """Centre and half sizes of the crown."""
    low = {"broad": 0.25, "pine": 0.45, "bush": 0.0}[kind] * h
    return Vector((0, 0, (low + h) / 2)), Vector((r, r, (h - low) / 2))


def leafy_tree(name: str, lod: int) -> Build:
    kind, h, r, _atlas, size, count = SPECIES[name]
    rng = random.Random(name)
    center, half = crown_shape(kind, h, r)
    if kind == "broad":
        center.z -= 0.06 * h                       # egg shape: widest below the middle
    b = Build()

    def inside(p) -> float:
        """0 in the middle of the crown, 1 at its surface."""
        dz = (p[2] - center.z) / (h - center.z if p[2] > center.z else center.z - (h - 2 * half.z))
        return math.sqrt((p[0] / r) ** 2 + (p[1] / r) ** 2 + dz * dz)

    # Lumpy crown: a few big foliage masses with gaps between, not one smooth ball.
    lumps = []
    for i in range(11 if kind == "broad" else 9):
        a = i * 2.4 + rng.uniform(-0.4, 0.4)
        z = rng.uniform(-0.75, 0.9)
        q = math.sqrt(max(0.05, 1 - z * z)) * rng.uniform(0.55, 0.8)
        lumps.append(np.array([math.cos(a) * q, math.sin(a) * q, z * 0.8]))

    def spot(shell: float):
        while True:
            p = np.array([rng.uniform(-1, 1) for _ in range(3)])
            d = np.linalg.norm(p)
            if d > 0.97 or d < shell:
                continue
            if min(np.linalg.norm(p - l) for l in lumps) > 0.5 and rng.random() < 0.8:
                continue
            up = h - center.z if p[2] > 0 else center.z - (h - 2 * half.z)
            return np.array([p[0] * r * 0.9, p[1] * r * 0.9, center.z + p[2] * up * 0.93])

    if kind != "bush":
        fork = 0.24 * h if kind == "broad" else 0.86 * h
        lean = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * 0.025 * h
        step = 0.05 * h
        trunk = []
        for i in range(int(fork / step) + 1):
            t = i * step / fork
            trunk.append((lean.x * t * t + rng.gauss(0, 0.004 * h) * (i > 0), lean.y * t * t + rng.gauss(0, 0.004 * h) * (i > 0), i * step - 0.15 * (i == 0)))
        targets = np.array([spot(0.25) for _ in range(420 if kind == "broad" else 260)])
        pos, parent = colonize(rng, targets, trunk, step * 0.75, h * 0.34, step * 1.25)
        chains, radius, tips = limbs(pos, parent, 0.0022 * h, 0.02 * h)
        limit, sides = [(0.0034, 9), (0.0062, 5), (0.011, 4)][lod]
        for k, chain in enumerate(chains):
            pts, rad = [], []
            for j, i in enumerate(chain):
                if radius[i] < limit * h and j > 1:
                    break
                pts.append(Vector(pos[i]))
                rad.append(radius[i] if j or not k else radius[chain[1]])
            if len(pts) < 2 or (k and rad[1] < limit * h):
                continue
            if lod:
                keep = [0] + list(range(2, len(pts) - 1, 2 if lod == 1 else 4)) + [len(pts) - 1]
                pts, rad = [pts[i] for i in keep], [rad[i] for i in keep]
            if not k:                              # flare where the trunk meets the ground
                pts.insert(1, pts[0].lerp(pts[1], 0.3))
                rad.insert(1, rad[0] * 1.12)
                rad[0] *= 1.55
            b.bark(pts, rad, sides if not k else max(sides, [12, 7, 4][lod]), (0.0 if not k else 0.1, 0.3),
                   (1.0 if not k else 0.6, 0.45))
        spots = [(pos[i], np.array(pos[i]) - np.array(pos[parent[i]])) for i in tips]
    else:
        spots = []

    def shade(p) -> float:
        depth = min(1.0, inside(p))
        low = (p.z - (h - 2 * half.z)) / (2 * half.z)
        return max(0.12, min(1.0, 0.18 + 0.82 * depth ** 2.2)) * (0.72 + 0.28 * max(0.0, min(1.0, low * 1.5)))

    total = [count, int(count * 0.62), int(count * 0.2)][lod]
    size *= [1.0, 1.18, 1.75][lod]
    rng = random.Random(name + "cards" + str(lod))
    rng.shuffle(spots)
    for i in range(total):
        if i < min(len(spots), total * 0.55):
            p, d = spots[i]
            p = Vector(p)
            d = Vector(d).normalized()
        else:
            p = Vector(spot(0.55 if kind != "bush" else 0.1))
            d = Vector((0, 0, 0))
        out = Vector(((p.x) / r, (p.y) / r, (p.z - center.z) / half.z))
        out = out.normalized() if out.length > 0.01 else Vector((0, 0, 1))
        d = (d * 0.6 + out * 0.9 + Vector((rng.gauss(0, 0.45), rng.gauss(0, 0.45), rng.gauss(0.1, 0.35)))).normalized()
        s = size * rng.uniform(0.75, 1.15)
        root = p - d * s * 0.62
        if kind == "bush":
            root.z = max(root.z, -0.05)
            d.z = abs(d.z) * 0.8 + 0.15
        n = Vector((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0.5, 0.8)))
        b.card(rng, root, d, n, s, center, half, shade, 1.0, [2, 1, 1][lod], 0.03)
    return b


def cone_tree(name: str, lod: int) -> Build:
    _kind, h, r, *_ = SPECIES[name]
    rng = random.Random(name)
    b = Build()
    wobble = [Vector((rng.gauss(0, 0.03), rng.gauss(0, 0.03), h * t - 0.15 * (t == 0))) for t in (0, 0.04, 0.2, 0.45, 0.7, 0.88, 0.99)]
    b.bark(wobble, [0.03 * h, 0.0205 * h, 0.017 * h, 0.012 * h, 0.007 * h, 0.003 * h, 0.001 * h], [10, 6, 4][lod], (0, 0.25), (0.8, 0.4))
    center, half = Vector((0, 0, h * 0.4)), Vector((r, r, h * 0.62))
    z, a = 0.1 * h, 0.0
    gap = [0.34, 0.52, 1.0][lod]
    while z < 0.975 * h:
        t = (z - 0.1 * h) / (0.9 * h)
        reach = r * (1 - t) ** 0.85 * 1.02 + 0.12
        around = max(3, round([7, 5, 4][lod] * (1 - 0.45 * t)))
        for k in range(around):
            a += 2 * math.pi / around + rng.uniform(-0.25, 0.25)
            length = reach * rng.choice((rng.uniform(0.85, 1.05), rng.uniform(0.62, 0.95)))
            droop = -0.32 + 0.75 * t + rng.uniform(-0.12, 0.12)
            d = Vector((math.cos(a), math.sin(a), droop)).normalized()
            up = Vector((-math.cos(a) * droop, -math.sin(a) * droop, 1))
            side = d.cross(up).normalized()
            up = up + side * rng.uniform(-0.75, 0.75)
            shade = lambda p: max(0.12, min(1.0, 0.12 + 0.95 * (math.hypot(p.x, p.y) / (r * (1 - (p.z / h)) + 0.35)) ** 1.5)) * (0.75 + 0.25 * min(1.0, p.z / h * 1.6))
            at = Vector((0, 0, z + rng.uniform(-0.12, 0.12)))
            # Long lower branches need two pictures end to end, or the twigs would look giant.
            wide = max(length, [1.3, 1.6, 2.2][lod] * (1 - 0.6 * t))
            b.card(rng, at, d, up, length, center, half, shade, 0.7, [2, 1, 1][lod], 0.0, 0.16, 0.6, min(1.5, wide / length))
            if length > 1.7 and lod < 2:
                for sign in (-1, 1):
                    dd = (d + side * sign * 0.55).normalized()
                    b.card(rng, at + d * length * 0.38, dd, up + side * sign * rng.uniform(0.1, 0.7), length * 0.62, center, half, shade, 0.8, 1, 0.0, 0.2, 0.6)
        z += gap * (1.15 - 0.55 * t)
    for k in range(3):                             # the leader at the very top
        a = k * 2.1
        b.card(rng, Vector((0, 0, h * 0.93)), Vector((0, 0, 1)), Vector((math.cos(a), math.sin(a), 0)), h * 0.07, center, half, lambda p: 1.0, 0.8, 1, 0.05, 0.0, 0.6)
    return b


def palm_tree(name: str, lod: int) -> Build:
    _kind, h, r, *_ = SPECIES[name]
    rng = random.Random(name)
    b = Build()
    lean = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * 0.05 * h
    top = 0.86 * h
    steps = [14, 7, 4][lod]
    pts = [Vector((lean.x * (i / steps) ** 2, lean.y * (i / steps) ** 2, top * i / steps - 0.15 * (i == 0))) for i in range(steps + 1)]
    rad = [0.02 * h * (1.5 if i == 0 else 1.0 - 0.35 * i / steps) for i in range(steps + 1)]
    b.bark(pts, rad, [11, 7, 4][lod], (0, 0.15), (1.0, 0.7))
    head = pts[-1]
    center, half = head - Vector((0, 0, 0.3)), Vector((r, r, 0.16 * h))
    count = [34, 26, 16][lod]
    for i in range(count):
        t = i / count                              # 0 newest and upright, 1 oldest and hanging
        a = i * 2.39996 + rng.uniform(-0.15, 0.15)
        rise = 1.25 - 1.75 * t ** 0.9
        d = Vector((math.cos(a), math.sin(a), rise)).normalized()
        up = Vector((-d.x * d.z, -d.y * d.z, d.x * d.x + d.y * d.y)) + Vector((-math.sin(a), math.cos(a), 0)) * rng.uniform(-0.35, 0.35)
        length = r * rng.uniform(1.12, 1.3)
        shade = lambda p, t=t: max(0.3, 1.0 - 0.55 * t) * min(1.0, 0.45 + 0.8 * math.hypot(p.x - head.x, p.y - head.y) / r)
        b.card(rng, head + d * 0.05, d, up, length, center, half, shade, 1.0, [7, 4, 2][lod], 0.27, 0.42, 0.35, 1.0)
    return b


def build(name: str, lod: int) -> Build:
    return {"cone": cone_tree, "palm": palm_tree}.get(SPECIES[name][0], leafy_tree)(name, lod)


def export(name: str) -> None:
    reset(64, 64, 1)
    mats = [bpy.data.materials.new("bark"), bpy.data.materials.new("leaves")]
    for lod in range(3):
        o = build(name, lod).mesh(f"lod{lod}", mats)
        o.data.calc_loop_triangles()
        size = o.dimensions
        print(f"{name} lod{lod}: {len(o.data.loop_triangles)} triangles, {size.x:.1f} x {size.y:.1f} x {size.z:.1f} m")
    bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}.glb", export_format="GLB", export_yup=True, export_apply=False,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_tangents=False, export_materials="EXPORT",
                              export_animations=False)


if __name__ == "__main__":
    for n in sys.argv[1:] or SPECIES:
        export(n)
