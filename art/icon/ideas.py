"""Draws the app icon ideas: python ideas.py out-dir [name ...] [size=864] [samples=96]

Android shows only the middle two thirds of an icon and cuts it to the phone's own shape, so every
camera here is aimed at that middle part and the picture runs on past it on all sides.
"""
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from scipy.spatial import cKDTree

INK, CHALK, FLAG = "0b1a26", "f5f8f6", "ffc928"
RNG = np.random.default_rng(3)


def rgb(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1,)


def paint(color, rough=0.45, metal=0.0, coat=0.0, glow=0.0):
    m = bpy.data.materials.new("m")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = rgb(color)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Coat Weight"].default_value = coat
    if glow:
        b.inputs["Emission Color"].default_value = rgb(color)
        b.inputs["Emission Strength"].default_value = glow
    return m


def vertex_paint(rough=0.8):
    m = paint(CHALK, rough)
    n = m.node_tree.nodes.new("ShaderNodeVertexColor")
    n.layer_name = "col"
    m.node_tree.links.new(n.outputs[0], m.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    return m


def mesh(verts, faces, mat, smooth=True, colors=None):
    me = bpy.data.meshes.new("x")
    me.from_pydata(np.asarray(verts).tolist(), [], [list(map(int, f)) for f in faces])
    me.polygons.foreach_set("use_smooth", [smooth] * len(me.polygons))
    if colors is not None:
        me.color_attributes.new("col", "FLOAT_COLOR", "POINT").data.foreach_set("color", np.asarray(colors, np.float32).ravel())
    me.materials.append(mat)
    ob = bpy.data.objects.new("x", me)
    bpy.context.collection.objects.link(ob)
    return ob


def ball(at=(0, 0, 0), r=1.0, dimples=180, turn=(0.3, 0.2, 0), mat=None):
    """Fewer, larger dimples than a real ball, so they still show on a phone's home screen."""
    i = np.arange(dimples) + 0.5
    z, a = 1 - 2 * i / dimples, math.pi * (1 + 5 ** 0.5) * i
    p = np.stack([np.sqrt(1 - z * z) * np.cos(a), np.sqrt(1 - z * z) * np.sin(a), z], 1)
    for _ in range(80):
        d = p[:, None] - p[None]
        s = np.linalg.norm(d, axis=2) + np.eye(dimples)
        p += 0.00003 * (d / s[..., None] ** 5).sum(1).clip(-800, 800)
        p /= np.linalg.norm(p, axis=1, keepdims=True)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=8, radius=1)
    ob = bpy.context.object
    me = ob.data
    v = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", v)
    v = v.reshape(-1, 3)
    size = 1.62 / math.sqrt(dimples)
    t = np.clip(cKDTree(p).query(v)[0] / size, 0, 1)
    me.vertices.foreach_set("co", (v * (1 - 0.036 * (1 - t * t) ** 1.3)[:, None]).ravel())
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.materials.append(mat or paint("f7f9f8", 0.28, coat=0.5))
    ob.scale, ob.location, ob.rotation_euler = (r, r, r), at, turn
    return ob


def ring(radius, width, depth, mat, rot=(0, 0, 0)):
    """A flat band with rounded edges, standing around the y axis."""
    bevel = min(width, depth) * 0.3
    w, d = width / 2, depth / 2
    prof = [(-w + bevel, -d), (w - bevel, -d), (w, -d + bevel), (w, d - bevel), (w - bevel, d), (-w + bevel, d), (-w, d - bevel), (-w, -d + bevel)]
    n = 256
    v = [((radius + x) * math.cos(2 * math.pi * i / n), y, (radius + x) * math.sin(2 * math.pi * i / n)) for i in range(n) for x, y in prof]
    k = len(prof)
    f = [(i * k + j, i * k + (j + 1) % k, ((i + 1) % n) * k + (j + 1) % k, ((i + 1) % n) * k + j) for i in range(n) for j in range(k)]
    ob = mesh(v, f, mat)
    ob.rotation_euler = rot
    m = ob.modifiers.new("b", "BEVEL")
    m.width, m.segments = bevel * 0.4, 3
    return ob


def rod(a, b, r, mat, r2=None):
    a, b = Vector(a), Vector(b)
    bpy.ops.mesh.primitive_cone_add(vertices=64, radius1=r, radius2=r if r2 is None else r2, depth=(b - a).length, location=(a + b) / 2)
    ob = bpy.context.object
    ob.rotation_euler = (b - a).to_track_quat("Z", "Y").to_euler()
    ob.data.materials.append(mat)
    ob.data.polygons.foreach_set("use_smooth", [len(p.vertices) == 4 for p in ob.data.polygons])
    return ob


def pennant(at, length, height, mat, wave=0.16, thick=0.03):
    n, k = 60, 16
    v = []
    for i in range(n + 1):
        u = i / n
        for j in range(k + 1):
            t = j / k - 0.5
            v.append((at[0] + u * length, at[1] + wave * math.sin(u * 5.2 + t * 0.8) * u ** 0.6, at[2] + t * height * (1 - u * 0.94) - 0.05 * u * height))
    f = [(i * (k + 1) + j, (i + 1) * (k + 1) + j, (i + 1) * (k + 1) + j + 1, i * (k + 1) + j + 1) for i in range(n) for j in range(k)]
    ob = mesh(v, f, mat)
    ob.modifiers.new("s", "SOLIDIFY").thickness = thick
    return ob


def outline(points, depth, mat, bevel=0.03, at=(0, 0, 0), rot=(0, 0, 0), holes=()):
    c = bpy.data.curves.new("o", "CURVE")
    c.dimensions, c.fill_mode, c.extrude, c.bevel_depth, c.bevel_resolution = "2D", "BOTH", depth / 2, bevel, 5
    for pts in (points, *holes):
        s = c.splines.new("POLY")
        s.points.add(len(pts) - 1)
        for q, (x, y) in zip(s.points, pts):
            q.co = (x, y, 0, 1)
        s.use_cyclic_u = True
    c.materials.append(mat)
    ob = bpy.data.objects.new("o", c)
    bpy.context.collection.objects.link(ob)
    ob.location, ob.rotation_euler = at, rot
    return ob


def rounded(w, h, r, n=16):
    out = []
    for cx, cy, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        out += [(cx + r * math.cos(math.radians(a0 + 90 * i / n)), cy + r * math.sin(math.radians(a0 + 90 * i / n))) for i in range(n + 1)]
    return out


def turf(half, count, tall, hole=None, stripe=1.0, light="8fd14a", dark="4fa335", inside=None, height=None, lean=0.35, width=0.018):
    """Mown grass, blade by blade, in two-tone stripes."""
    xy = RNG.uniform(-half, half, (count, 2))
    if hole:
        xy = xy[np.hypot(xy[:, 0] - hole[0], xy[:, 1] - hole[1]) > hole[2]]
    if inside is not None:
        xy = xy[inside(xy)]
    n = len(xy)
    z = height(xy) if height else np.zeros(n)
    a = RNG.uniform(0, math.tau, n)
    side = np.stack([np.cos(a), np.sin(a), np.zeros(n)], 1) * width
    h = tall * RNG.uniform(0.6, 1.1, n)
    tip = np.stack([RNG.normal(0, lean, n) * h, RNG.normal(0, lean, n) * h, h], 1)
    base = np.column_stack([xy, z])
    v = np.stack([base - side, base + side, base + tip], 1).reshape(-1, 3)
    band = (np.floor(xy[:, 0] / stripe) % 2).astype(bool)
    c = np.where(band[:, None], np.array(rgb(light)), np.array(rgb(dark))) * RNG.uniform(0.72, 1.2, n)[:, None]
    c = np.repeat(c[:, None], 3, 1)
    c[:, :2, :3] *= 0.62
    c[..., 3] = 1
    return mesh(v, np.arange(3 * n).reshape(-1, 3), vertex_paint(0.6), False, c.reshape(-1, 4))


def light(at, target, size, power, color=CHALK):
    d = bpy.data.lights.new("l", "AREA")
    d.size, d.energy, d.color = size, power, rgb(color)[:3]
    ob = bpy.data.objects.new("l", d)
    ob.location = at
    ob.rotation_euler = (Vector(target) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(ob)


def sun(direction, strength, color="fff1d6", soft=3):
    d = bpy.data.lights.new("s", "SUN")
    d.energy, d.color, d.angle = strength, rgb(color)[:3], math.radians(soft)
    ob = bpy.data.objects.new("s", d)
    ob.rotation_euler = Vector(direction).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(ob)


def camera(at, target, shown, ortho=False):
    """shown: what the visible middle spans, in degrees (or scene units when flat)."""
    d = bpy.data.cameras.new("c")
    if ortho:
        d.type, d.ortho_scale = "ORTHO", shown * 1.5
    else:
        d.angle = 2 * math.atan(1.5 * math.tan(math.radians(shown) / 2))
    ob = bpy.data.objects.new("c", d)
    ob.location = at
    ob.rotation_euler = (Vector(target) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(ob)
    bpy.context.scene.camera = ob


def backdrop(stops, glow=0.5, glow_color=CHALK, radial=None):
    """Only the camera sees the gradient (bottom to top, or outwards from `radial`); things are lit by a plain glow."""
    w = bpy.data.worlds.new("w")
    bpy.context.scene.world = w
    w.use_nodes = True
    t = w.node_tree
    t.nodes.clear()
    new, link = t.nodes.new, t.links.new
    coord, ramp = new("ShaderNodeTexCoord"), new("ShaderNodeValToRGB")
    if radial:
        dist = new("ShaderNodeVectorMath")
        dist.operation = "DISTANCE"
        dist.inputs[1].default_value = (*radial, 0)
        link(coord.outputs["Window"], dist.inputs[0])
        link(dist.outputs["Value"], ramp.inputs[0])
    else:
        split = new("ShaderNodeSeparateXYZ")
        link(coord.outputs["Window"], split.inputs[0])
        link(split.outputs["Y"], ramp.inputs[0])
    el = ramp.color_ramp.elements
    while len(el) < len(stops):
        el.new(0.5)
    for e, (pos, c) in zip(el, stops):
        e.position, e.color = pos, rgb(c)
    seen, lit, mix, path, out = new("ShaderNodeBackground"), new("ShaderNodeBackground"), new("ShaderNodeMixShader"), new("ShaderNodeLightPath"), new("ShaderNodeOutputWorld")
    lit.inputs[0].default_value, lit.inputs[1].default_value = rgb(glow_color), glow
    link(ramp.outputs[0], seen.inputs[0])
    link(path.outputs["Is Camera Ray"], mix.inputs[0])
    link(lit.outputs[0], mix.inputs[1])
    link(seen.outputs[0], mix.inputs[2])
    link(mix.outputs[0], out.inputs[0])


def gyro():
    """The ball floating inside a gyroscope's rings."""
    backdrop([(0, "2c6f86"), (0.28, "15405a"), (0.6, INK)], 0.35, "bcd8e6", radial=(0.5, 0.52))
    ball(r=1.14, turn=(0.5, 0.9, 0))
    gold, white = paint(FLAG, 0.25, 0.55, 0.6), paint("e9f0f2", 0.2, 0.75, 0.5)
    ring(1.47, 0.11, 0.26, white, (math.radians(74), 0, math.radians(38)))
    ring(1.84, 0.15, 0.36, gold, (math.radians(-30), 0, math.radians(-34)))
    light((-3, -9, 6), (0, 0, 0), 3, 1900)
    light((5, -3, 1), (0, 0, 0), 3, 260, "7fc4ff")
    light((1, 4, 4), (0, 0, 0), 3, 500, FLAG)
    camera((0, -12, 0), (0, 0, 0), 20.5)


def sunrise():
    """The ball on its tee against a huge rising sun."""
    backdrop([(0.3, "ff8a4a"), (0.55, "e14b62"), (0.85, "4a2a6b")], 0.75, "ffd9bd")
    ball((0, 0, 0.42), 1.0)
    tee = paint(FLAG, 0.35, coat=0.4)
    rod((0, 0, -0.95), (0, 0, -0.5), 0.2, tee, 0.46)
    rod((0, 0, -2.4), (0, 0, -0.95), 0.17, tee, 0.2)
    bpy.ops.mesh.primitive_circle_add(vertices=128, radius=7.6, fill_type="NGON", location=(0, 40, 2.6), rotation=(math.pi / 2, 0, 0))
    bpy.context.object.data.materials.append(paint("000000", 1))
    sun_face = bpy.context.object.active_material.node_tree.nodes["Principled BSDF"]
    sun_face.inputs["Emission Color"].default_value, sun_face.inputs["Emission Strength"].default_value = rgb("ffc13d"), 1
    for y, top, c, bump in ((34, -0.6, "8c3560", 1.0), (26, -2.0, "4b2453", 0.6)):
        x = np.linspace(-30, 30, 240)
        z = top + bump * (np.sin(x * 0.42 + y) + 0.5 * np.sin(x * 0.9 + 1.3 * y))
        v = np.concatenate([np.column_stack([x, x * 0 + y, z]), np.column_stack([x, x * 0 + y, z - 30])])
        mesh(v, [(i, i + 1, i + 241, i + 240) for i in range(239)], paint(c, 1, glow=0.35))
    bpy.ops.mesh.primitive_plane_add(size=22, location=(0, 0, -2.3))
    bpy.context.object.data.materials.append(paint("2f7a33", 1))
    turf(8, 210000, 0.5, light="86c943", dark="58a636", stripe=1.3)
    for o in list(bpy.data.objects)[-1:]:
        o.location.z = -2.3
    sun((0.6, 1.0, -0.75), 2.6, "fff0dc", 8)
    light((-3, 5, 3.5), (0, 0, 0.4), 3, 900, "ffb35c")
    light((4, 5, 2), (0, 0, 0.4), 3, 500, "ff8a5c")
    camera((0, -12, -0.5), (0, 0, -0.12), 19)


def drop():
    """From above: the ball tipping into the cup on a striped green."""
    backdrop([(0, "2f7a33"), (1, "2f7a33")], 0.55, "d8ecff")
    hole = (0.42, 0.36, 1.3)
    sq = [(-9, -9), (9, -9), (9, 9), (-9, 9)]
    circle = lambda r: [(hole[0] + r * math.cos(i * math.tau / 128), hole[1] + r * math.sin(i * math.tau / 128)) for i in range(128)]
    outline(sq, 0.02, paint("3d8f35", 1), 0, (0, 0, -0.02), holes=[circle(hole[2])])
    turf(4.2, 420000, 0.13, hole, 1.05, "b2ea5a", "4fa838", width=0.02)
    outline(circle(1.31), 0.3, paint(CHALK, 0.3, coat=0.5), 0.0, (0, 0, -0.33), holes=[circle(1.19)])
    outline(circle(1.31), 2.4, paint("0a1014", 0.9), 0.0, (0, 0, -1.75), holes=[circle(1.19)])
    outline(circle(1.3), 0.02, paint("05090c", 1), 0, (0, 0, -2.9))
    ball((-0.62, -0.58, 0.55), 0.98)
    sun((1, -0.75, -1.25), 4.2, "fff2d8", 4)
    camera((0, 0, 20), (0, 0, 0), 4.5, True)


def phone():
    """A hole growing out of the phone's own screen."""
    backdrop([(0, "ffe08a"), (0.3, FLAG), (0.75, "f09a1a")], 0.75, "fff0d0", radial=(0.5, 0.55))
    w, h, r = 2.5, 4.3, 0.42
    outline(rounded(w, h, r), 0.3, paint("16232d", 0.25, 0.6, 0.5), 0.05, (0, 0, -0.2))
    outline(rounded(w - 0.16, h - 0.16, r - 0.06), 0.02, paint("3d9a38", 0.9), 0, (0, 0, 0.012))

    def inside(xy):
        q = np.abs(xy) - np.array([w / 2 - 0.1 - r, h / 2 - 0.1 - r])
        return np.hypot(*np.maximum(q, 0).T) + np.minimum(q.max(1), 0) < r - 0.06
    turf(2.2, 260000, 0.07, (0.25, 0.75, 0.3), 0.46, "97d94c", "58b03a", inside, lambda xy: xy[:, 0] * 0 + 0.02, width=0.012)
    bpy.ops.mesh.primitive_circle_add(vertices=64, radius=0.31, fill_type="NGON", location=(0.25, 0.75, 0.05))
    bpy.context.object.data.materials.append(paint("05090c", 1))
    ring(0.31, 0.05, 0.05, paint(CHALK, 0.3), (math.pi / 2, 0, 0)).location = (0.25, 0.75, 0.06)
    rod((0.25, 0.75, 0), (0.25, 0.75, 2.75), 0.075, paint(CHALK, 0.3, coat=0.5))
    flag = pennant((0, 0, 0), 1.65, 1.15, paint("e8402c", 0.5), 0.1)
    flag.location, flag.rotation_euler = (0.28, 0.75, 2.12), (0, 0, math.radians(-38))
    ball((-0.38, -0.95, 0.5), 0.46, 110)
    sun((0.7, 0.55, -1.2), 2.7, "fff4e0", 6)
    light((-5, -6, 6), (0, 0, 0), 4, 300)
    camera((-7.5, -11, 11), (0.12, 0.1, 0.72), 19)


def letter():
    """A G whose crossbar ends in the ball."""
    backdrop([(0, "62c04a"), (0.35, "2f9a48"), (0.75, "0f5c3a")], 0.6, "e2f5ea", radial=(0.42, 0.62))
    out, inn = 1.78, 1.06
    a0, a1 = math.radians(42), math.radians(360)
    arc = lambda r, a, b: [(r * math.cos(a + (b - a) * i / 120), r * math.sin(a + (b - a) * i / 120)) for i in range(121)]
    cap = [((out + inn) / 2 * math.cos(a0) + 0.36 * math.cos(a0 + math.pi + math.pi * i / 24) , (out + inn) / 2 * math.sin(a0) + 0.36 * math.sin(a0 + math.pi + math.pi * i / 24)) for i in range(1, 24)]
    pts = arc(out, a0, a1) + [(out, 0.36), (0.4, 0.36), (0.4, -0.45)] + arc(inn, math.radians(330), a0) + cap
    outline(pts, 0.5, paint(CHALK, 0.35, coat=0.6), 0.05, (0, 0, 0), (math.pi / 2, 0, 0))
    ball((0.25, -0.1, 0), 0.72, 110, mat=paint(FLAG, 0.3, coat=0.6))
    bpy.ops.mesh.primitive_plane_add(size=60, location=(0, 1.1, 0), rotation=(math.pi / 2, 0, 0))
    bpy.context.object.is_shadow_catcher = True
    light((-5, -8, 8), (0, 0, 0), 2.5, 1150)
    light((6, -6, -2), (0, 0, 0), 4, 250, "bfe8ff")
    camera((0, -14, 0), (0, 0, 0), 18.6)


def flag():
    """The pin on a curved green at dusk, in the colours of the game's menus."""
    backdrop([(0.18, "3f93a8"), (0.5, "1d5470"), (0.9, INK)], 0.55, "cfe4ee")
    top = lambda xy: -1.45 - 0.07 * (xy ** 2).sum(1)
    g = np.linspace(-7, 7, 120)
    X, Y = np.meshgrid(g, g, indexing="ij")
    xy = np.column_stack([X.ravel(), Y.ravel()])
    k = np.arange(119 * 120).reshape(119, 120)[:, :119].ravel()
    mesh(np.column_stack([xy, top(xy) - 0.02]), np.stack([k, k + 120, k + 121, k + 1], 1), paint("3d8f35", 1))
    turf(7, 420000, 0.14, None, 0.95, "a2e052", "5fb53c", height=top, width=0.022)
    rod((-0.55, 0, -1.6), (-0.55, 0, 2.0), 0.085, paint(CHALK, 0.3, coat=0.5))
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.13, location=(-0.55, 0, 2.02))
    bpy.context.object.data.materials.append(paint(CHALK, 0.3))
    pennant((-0.5, 0, 1.15), 2.2, 1.55, paint(FLAG, 0.45), 0.34)
    ball((0.62, -1.5, -1.05), 0.52, 110)
    sun((0.75, 0.7, -0.8), 3.8, "fff0d2", 4)
    light((4, 5, 3), (0, 0, 0.5), 3, 500, "8fd0ff")
    camera((0, -14, 0.6), (0.08, 0, 0.1), 19.2)


IDEAS = {f.__name__: f for f in (gyro, sunrise, drop, phone, letter, flag)}

if __name__ == "__main__":
    out = Path(sys.argv[1])
    opts = dict(a.split("=") for a in sys.argv[2:] if "=" in a)
    for name in [a for a in sys.argv[2:] if "=" not in a] or IDEAS:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        IDEAS[name]()
        s = bpy.context.scene
        s.render.engine = "CYCLES"
        s.cycles.samples, s.cycles.use_denoising = int(opts.get("samples", 96)), True
        s.render.resolution_x = s.render.resolution_y = int(opts.get("size", 864))
        s.view_settings.view_transform = "Standard"
        s.render.filepath = str(out / f"{name}.png")
        bpy.ops.render.render(write_still=True)
