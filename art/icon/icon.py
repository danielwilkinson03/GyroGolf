"""Draws the app icon into game/assets/icon/: python icon.py (or python icon.py <other folder> to try something).

Android lays the phone over the background itself, shows only the middle two thirds and cuts that to the
phone's own shape, so the camera is aimed at that middle part.
"""
import math
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector
from PIL import Image, ImageDraw
from scipy.spatial import cKDTree

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parents[2] / "game/assets/icon"
SIZE = 432
BACKGROUND = ("bfe8fb", "4aa9e0")  # middle, edge
CHALK = "f5f8f6"
W, H, CORNER = 2.5, 4.3, 0.42  # the phone
HOLE, POLE, FLAG_TURN, BALL = (0.25, 0.75), 2.75, math.radians(-38), (-0.38, -0.95, 0.5)
RNG = np.random.default_rng(3)


def rgb(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1,)


def paint(color, rough=0.45, metal=0.0, coat=0.0):
    m = bpy.data.materials.new("m")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = rgb(color)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Coat Weight"].default_value = coat
    return m


def vertex_paint(rough):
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


def ball(at, r, dimples):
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
    me.materials.append(paint("dde2e1", 0.28, coat=0.5))
    ob.scale, ob.location, ob.rotation_euler = (r, r, r), at, (0.3, 0.2, 0)
    return ob


def ring(radius, width, depth, mat, rot):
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


def rod(a, b, r, mat):
    a, b = Vector(a), Vector(b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=r, depth=(b - a).length, location=(a + b) / 2)
    ob = bpy.context.object
    ob.rotation_euler = (b - a).to_track_quat("Z", "Y").to_euler()
    ob.data.materials.append(mat)
    ob.data.polygons.foreach_set("use_smooth", [len(p.vertices) == 4 for p in ob.data.polygons])
    return ob


def pennant(length, height, mat, wave):
    n, k = 60, 16
    v = []
    for i in range(n + 1):
        u = i / n
        for j in range(k + 1):
            t = j / k - 0.5
            v.append((u * length, wave * math.sin(u * 5.2 + t * 0.8) * u ** 0.6, t * height * (1 - u * 0.94) - 0.05 * u * height))
    f = [(i * (k + 1) + j, (i + 1) * (k + 1) + j, (i + 1) * (k + 1) + j + 1, i * (k + 1) + j + 1) for i in range(n) for j in range(k)]
    ob = mesh(v, f, mat)
    ob.modifiers.new("s", "SOLIDIFY").thickness = 0.03
    return ob


def outline(points, depth, mat, bevel, at):
    c = bpy.data.curves.new("o", "CURVE")
    c.dimensions, c.fill_mode, c.extrude, c.bevel_depth, c.bevel_resolution = "2D", "BOTH", depth / 2, bevel, 5
    s = c.splines.new("POLY")
    s.points.add(len(points) - 1)
    for q, (x, y) in zip(s.points, points):
        q.co = (x, y, 0, 1)
    s.use_cyclic_u = True
    c.materials.append(mat)
    ob = bpy.data.objects.new("o", c)
    bpy.context.collection.objects.link(ob)
    ob.location = at


def rounded(w, h, r, n=16):
    out = []
    for cx, cy, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        out += [(cx + r * math.cos(math.radians(a0 + 90 * i / n)), cy + r * math.sin(math.radians(a0 + 90 * i / n))) for i in range(n + 1)]
    return out


def turf(half, count, tall, hole, stripe, light, dark, inside):
    """Mown grass, blade by blade, in two-tone stripes."""
    xy = RNG.uniform(-half, half, (count, 2))
    xy = xy[(np.hypot(xy[:, 0] - hole[0], xy[:, 1] - hole[1]) > hole[2]) & inside(xy)]
    n = len(xy)
    a = RNG.uniform(0, math.tau, n)
    side = np.stack([np.cos(a), np.sin(a), np.zeros(n)], 1) * 0.012
    h = tall * RNG.uniform(0.6, 1.1, n)
    tip = np.stack([RNG.normal(0, 0.35, n) * h, RNG.normal(0, 0.35, n) * h, h], 1)
    base = np.column_stack([xy, np.full(n, 0.02)])
    v = np.stack([base - side, base + side, base + tip], 1).reshape(-1, 3)
    band = (np.floor(xy[:, 0] / stripe) % 2).astype(bool)
    c = np.where(band[:, None], np.array(rgb(light)), np.array(rgb(dark))) * RNG.uniform(0.72, 1.2, n)[:, None]
    c = np.repeat(c[:, None], 3, 1)
    c[:, :2, :3] *= 0.62
    c[..., 3] = 1
    mesh(v, np.arange(3 * n).reshape(-1, 3), vertex_paint(0.6), False, c.reshape(-1, 4))


def light(at, target, size, power):
    d = bpy.data.lights.new("l", "AREA")
    d.size, d.energy = size, power
    ob = bpy.data.objects.new("l", d)
    ob.location = at
    ob.rotation_euler = (Vector(target) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(ob)


def sun(direction, strength, color, soft):
    d = bpy.data.lights.new("s", "SUN")
    d.energy, d.color, d.angle = strength, rgb(color)[:3], math.radians(soft)
    ob = bpy.data.objects.new("s", d)
    ob.rotation_euler = Vector(direction).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(ob)


def camera(at, target, shown):
    """shown: how many degrees the visible middle spans."""
    d = bpy.data.cameras.new("c")
    d.angle = 2 * math.atan(1.5 * math.tan(math.radians(shown) / 2))
    ob = bpy.data.objects.new("c", d)
    ob.location = at
    ob.rotation_euler = (Vector(target) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(ob)
    bpy.context.scene.camera = ob


def phone():
    """A hole growing out of the phone's own screen."""
    w = bpy.data.worlds.new("w")
    bpy.context.scene.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (*rgb("eef3f5")[:3], 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.75
    r = CORNER
    outline(rounded(W, H, r), 0.3, paint("16232d", 0.25, 0.6, 0.5), 0.05, (0, 0, -0.2))
    outline(rounded(W - 0.16, H - 0.16, r - 0.06), 0.02, paint("3d9a38", 0.9), 0, (0, 0, 0.012))

    def inside(xy):
        q = np.abs(xy) - np.array([W / 2 - 0.1 - r, H / 2 - 0.1 - r])
        return np.hypot(*np.maximum(q, 0).T) + np.minimum(q.max(1), 0) < r - 0.06
    turf(2.2, 260000, 0.07, (*HOLE, 0.3), 0.46, "97d94c", "58b03a", inside)
    bpy.ops.mesh.primitive_circle_add(vertices=64, radius=0.31, fill_type="NGON", location=(*HOLE, 0.05))
    bpy.context.object.data.materials.append(paint("05090c", 1))
    ring(0.31, 0.05, 0.05, paint(CHALK, 0.3), (math.pi / 2, 0, 0)).location = (*HOLE, 0.06)
    rod((*HOLE, 0), (*HOLE, POLE), 0.075, paint(CHALK, 0.3, coat=0.5))
    cloth = pennant(1.65, 1.15, paint("e8402c", 0.5), 0.1)
    cloth.location, cloth.rotation_euler = (HOLE[0] + 0.03, HOLE[1], POLE - 0.63), (0, 0, FLAG_TURN)
    ball(BALL, 0.46, 110)
    sun((0.7, 0.55, -1.2), 2.7, "fff4e0", 6)
    light((-5, -6, 6), (0, 0, 0), 4, 300)
    camera((-7.5, -11, 11), (0.12, 0.1, 0.72), 19)


def one_colour(size):
    """The shape alone, which Android tints to match a themed home screen."""
    scene, k = bpy.context.scene, size * 4
    bpy.context.view_layer.update()
    spot = lambda x, y, z: (lambda p: (p.x * k, (1 - p.y) * k))(world_to_camera_view(scene, scene.camera, Vector((x, y, z))))
    im = Image.new("L", (k, k), 0)
    d = ImageDraw.Draw(im)
    gap = k // 72
    body = rounded(W + 0.1, H + 0.1, CORNER + 0.05)
    for z in np.linspace(-0.4, 0, 40):
        d.polygon([spot(x, y, z) for x, y in body], fill=255)
    d.polygon([spot(HOLE[0] + 0.4 * math.cos(a), HOLE[1] + 0.4 * math.sin(a), 0) for a in np.linspace(0, math.tau, 90)], fill=0)
    foot, top = spot(*HOLE, 0), spot(*HOLE, POLE)
    d.line([foot, top], fill=0, width=k // 54 + 2 * gap)
    d.line([foot, top], fill=255, width=k // 54)
    far = (HOLE[0] + 1.65 * math.cos(FLAG_TURN), HOLE[1] + 1.65 * math.sin(FLAG_TURN))
    d.polygon([spot(*HOLE, POLE - 0.05), spot(*far, POLE - 0.69), spot(*HOLE, POLE - 1.2)], fill=255)
    x, y = spot(*BALL)
    r = abs(spot(BALL[0], BALL[1], BALL[2] + 0.46)[1] - y) * 1.18
    d.ellipse((x - r - gap, y - r - gap, x + r + gap, y + r + gap), fill=0)
    d.ellipse((x - r, y - r, x + r, y + r), fill=255)
    out = Image.new("RGBA", (k, k), (255, 255, 255, 0))
    out.putalpha(im)
    return out.resize((size, size), Image.LANCZOS)


def background(size, middle, edge):
    y, x = np.mgrid[0:size, 0:size] / (size - 1)
    t = np.clip(np.hypot(x - 0.5, y - 0.45) / 0.5, 0, 1)[..., None]
    t = t * t * (3 - 2 * t)
    a, b = (np.array([int(c[i:i + 2], 16) for i in (0, 2, 4)]) for c in (middle, edge))
    noise = RNG.uniform(-0.5, 0.5, (size, size, 1))  # keeps the fade free of steps
    return Image.fromarray(np.uint8(np.clip(a * (1 - t) + b * t + noise, 0, 255).round())).convert("RGBA")


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    phone()
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.samples, s.cycles.use_denoising = 128, True
    s.render.resolution_x = s.render.resolution_y = 2 * SIZE
    s.render.film_transparent = True
    s.render.image_settings.color_mode = "RGBA"
    s.view_settings.view_transform = "Standard"
    with tempfile.TemporaryDirectory() as tmp:
        s.render.filepath = tmp + "/phone.png"
        bpy.ops.render.render(write_still=True)
        front = Image.open(s.render.filepath).convert("RGBA").resize((SIZE, SIZE), Image.LANCZOS)
    back = background(SIZE, *BACKGROUND)
    OUT.mkdir(parents=True, exist_ok=True)
    front.save(OUT / "foreground.png")
    back.convert("RGB").save(OUT / "background.png")
    one_colour(SIZE).save(OUT / "one_colour.png")
    # For anything that shows a plain picture instead of the layers: the visible middle, with rounded corners.
    edge = SIZE // 6
    whole = Image.alpha_composite(back, front).crop((edge, edge, SIZE - edge, SIZE - edge)).resize((192, 192), Image.LANCZOS)
    mask = Image.new("L", (768, 768), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, 767, 767), 170, fill=255)
    whole.putalpha(mask.resize((192, 192), Image.LANCZOS))
    whole.save(OUT / "icon.png")
