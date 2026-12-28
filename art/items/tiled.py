"""For big things (bridge, clubhouse): repeating textures instead of one picture per item, with
soft shade in the corners stored in the vertices."""
import math
import random

import bpy
import bmesh
import numpy as np
from mathutils import Vector
from PIL import Image

import bake
from nodes import poly_haven
from shapes import join

_shift = random.Random(3)


def photo_material(name, asset, tint=(1, 1, 1), fade=0.0, tone=(0.5, 0.5, 0.5)):
    """Poly Haven material; `fade` moves the colour towards `tone` for a calmer look."""
    def load(kind):
        return np.asarray(Image.open(poly_haven(asset, kind)).convert("RGB"), np.float32) / 255
    color = load("Diffuse")
    color = np.clip((color * (1 - fade) + np.asarray(tone) * fade) * np.asarray(tint), 0, 1)
    orm = np.stack([load("AO")[..., 0], load("Rough")[..., 0], np.zeros(color.shape[:2])], -1)
    return bake.atlas_material(name, color, load("nor_gl"), orm)


def siding_material(name, color, boards=8, size=1024):
    """Painted overlapping boards. One repeat covers `boards` boards."""
    rng = np.random.default_rng(5)
    v = (np.arange(size) / size * boards) % 1.0
    # Each board leans out towards its lower edge, which throws a thin shadow line.
    height = np.repeat(v[:, None], size, 1) * 0.012
    # Soft streaks along the boards that join up at the edges of the picture.
    grain = np.fft.irfft(np.fft.rfft(rng.normal(size=(size, size)), axis=1) * np.exp(-np.arange(size // 2 + 1) / 6.0), size, axis=1)
    grain /= grain.std()
    metres = boards * 0.16 / size
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * metres)
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * metres)
    n = np.stack([-dx, dy, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    line = np.clip(1 - np.minimum(v, 1 - v) * 30, 0, 1)[:, None]
    tone = 1 + rng.normal(size=boards)[(np.arange(size) * boards // size)][:, None] * 0.02 + grain * 0.012
    albedo = np.asarray(color)[None, None] * (tone * (1 - 0.45 * line))[..., None]
    orm = np.stack([np.repeat(1 - 0.5 * line, size, 1), 0.55 + 0.03 * grain, np.zeros((size, size))], -1)
    return bake.atlas_material(name, albedo, n * 0.5 + 0.5, orm)


def lay(ob, size, along=None):
    """Texture positions in real size. `along` is the way the wood grain runs; in the photographs
    it runs up the picture."""
    me = ob.data
    uv = me.uv_layers.get("UVMap") or me.uv_layers.new(name="UVMap")
    su, sv = _shift.random() * (along is not None), _shift.random() * (along is not None)
    for p in me.polygons:
        n = p.normal
        if along is not None:
            u = Vector(along) - n * n.dot(Vector(along))
            u = u.normalized() if u.length > 0.2 else n.orthogonal().normalized()
        elif abs(n.z) > 0.97:
            u = Vector((1, 0, 0))
        else:
            u = Vector((0, 0, 1)).cross(n).normalized()
        v = n.cross(u)
        for i in p.loop_indices:
            co = me.vertices[me.loops[i].vertex_index].co
            a, b = co.dot(u) / size + su, co.dot(v) / size + sv
            uv.data[i].uv = (a, b) if along is None else (-b, a)
    return ob


def shaded(parts, name, longest=1.2, distance=1.5, floor=0.42):
    """Join, cut long faces up so they can hold shade, and store the shade as vertex colour."""
    ob = join(parts, name)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    if longest:
        # Slice along a regular grid, which keeps the pieces tidy.
        for axis in range(3):
            values = [v.co[axis] for v in bm.verts]
            for i in range(math.ceil(min(values) / longest), math.floor(max(values) / longest) + 1):
                at = [0.0, 0.0, 0.0]
                at[axis] = i * longest + 0.0007
                normal = [float(k == axis) for k in range(3)]
                bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces], plane_co=at, plane_no=normal)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()
    me = ob.data
    colours = me.color_attributes.new("shade", "FLOAT_COLOR", "CORNER")
    me.color_attributes.active_color = colours
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24 if bake.DRAFT else 128
    if scene.world is None:
        scene.world = bpy.data.worlds.new("w")
    scene.world.light_settings.distance = distance
    scene.render.bake.target = "VERTEX_COLORS"
    scene.render.bake.use_selected_to_active = False
    bake._only(ob)
    bake.alone(ob)
    bpy.ops.object.bake(type="AO")
    ao = np.empty(len(me.loops) * 4, np.float32)
    colours.data.foreach_get("color", ao)
    ao = ao.reshape(-1, 4)
    ao[:, :3] = floor + (1 - floor) * np.clip(ao[:, :3], 0, 1)
    ao[:, 3] = 1
    colours.data.foreach_set("color", ao.ravel())
    return ob
