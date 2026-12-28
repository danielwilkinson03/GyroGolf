"""Turn modelled parts into game assets: one atlas per item, three detail levels, one .glb."""
import math
import os
import shutil
from pathlib import Path

import bpy  # must come first: it provides bmesh
import bmesh
import numpy as np
from PIL import Image

from shapes import copy, join

OUT = Path(__file__).resolve().parents[2] / "game" / "assets" / "items"
WORK = Path("/tmp/gyrogolf-items")
DRAFT = bool(os.environ.get("DRAFT"))  # small, grainy pictures for a quick look


def _only(*obs):
    bpy.context.view_layer.update()
    for o in bpy.context.view_layer.objects:
        o.select_set(o in obs)
    bpy.context.view_layer.objects.active = obs[-1]


def alone(*obs):
    """Leave only these in the scene's light, so other detail levels in the same place cast no shade."""
    for o in bpy.context.scene.objects:
        o.hide_render = o not in obs


def unwrap(ob, box=(0.0, 0.0, 1.0, 1.0), margin=0.006, angle=55.0):
    """Lay the surface out flat inside `box` (left, bottom, width, height) of the texture."""
    _only(ob)
    if not ob.data.uv_layers:
        ob.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=0.002)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode="OBJECT")
    me = ob.data
    if "uv_scale" in me.attributes:
        scale = np.empty(len(me.polygons), np.float32)
        me.attributes["uv_scale"].data.foreach_get("value", scale)
        loops = np.empty(len(me.polygons), np.int32)
        me.polygons.foreach_get("loop_total", loops)
        uv = _uvs(me)
        _set_uvs(me, uv * np.repeat(scale, loops)[:, None])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin_method="FRACTION", margin=margin, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    _set_uvs(me, _uvs(me) * (box[2], box[3]) + (box[0], box[1]))


def unroll(ob, box):
    """Unroll a turned part: length along u, around along v."""
    me = ob.data
    uv = me.uv_layers.new(name="UVMap")
    zs = [v.co.z for v in me.vertices]
    z0, z1 = min(zs), max(zs)
    for p in me.polygons:
        angles = [math.atan2(me.vertices[me.loops[i].vertex_index].co.y, me.vertices[me.loops[i].vertex_index].co.x) / (2 * math.pi) % 1.0 for i in p.loop_indices]
        middle = p.center
        around = math.atan2(middle.y, middle.x) / (2 * math.pi) % 1.0
        for i, a in zip(p.loop_indices, angles):
            co = me.vertices[me.loops[i].vertex_index].co
            if math.hypot(co.x, co.y) < 1e-6:
                a = around
            a += round(around - a)
            uv.data[i].uv = (box[0] + box[2] * (co.z - z0) / (z1 - z0), box[1] + box[3] * min(max(a, 0), 1))


def _uvs(me):
    uv = np.empty(len(me.loops) * 2, np.float32)
    me.uv_layers.active.data.foreach_get("uv", uv)
    return uv.reshape(-1, 2)


def _set_uvs(me, uv):
    me.uv_layers.active.data.foreach_set("uv", uv.astype(np.float32).ravel())


def bake(ob, name, size=1024, source=None, reach=0.0015, ao_distance=0.0, casters=()):
    """Bake every material on `ob`, or on the finer `source` mesh, into one glTF material.
    `casters` are other objects that shade it."""
    if DRAFT:
        size //= 2
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.bake.margin = 12
    scene.render.bake.margin_type = "EXTEND"
    src = source or ob
    alone(ob, src, *casters)
    _only(ob) if src is ob else _only(src, ob)
    scene.render.bake.use_selected_to_active = src is not ob
    scene.render.bake.cage_extrusion = reach
    scene.render.bake.max_ray_distance = reach * 2.5
    if scene.world is None:
        scene.world = bpy.data.worlds.new("w")
    scene.world.light_settings.distance = ao_distance or max(ob.dimensions) * 0.25

    if src is not ob:
        ob.data.materials.clear()
        blank = bpy.data.materials.new("blank")
        blank.use_nodes = True
        ob.data.materials.append(blank)
    targets = {s.material for s in ob.material_slots}
    sources = {s.material for s in src.material_slots}

    def run(label, kind, samples, emission=None, colour=False):
        img = bpy.data.images.new(f"{name}_{label}", size, size, alpha=False, float_buffer=not colour)
        img.colorspace_settings.name = "sRGB" if colour else "Non-Color"
        if label == "normal":
            img.generated_color = (0.5, 0.5, 1.0, 1.0)
        nodes = []
        for m in targets:
            n = m.node_tree.nodes.new("ShaderNodeTexImage")
            n.image = img
            m.node_tree.nodes.active = n
            nodes.append((m, n))
        for m in sources:
            t = m.node_tree
            t.links.new(t.nodes[emission or "shader"].outputs[0], t.nodes["out"].inputs[0])
        scene.cycles.samples = samples // 8 if DRAFT else samples
        bpy.ops.object.bake(type=kind)
        for m, n in nodes:
            m.node_tree.nodes.remove(n)
        px = np.empty(size * size * 4, np.float32)
        img.pixels.foreach_get(px)
        bpy.data.images.remove(img)
        return px.reshape(size, size, 4)[::-1, :, :3]

    color = run("albedo", "EMIT", 8, "bake_color", True)
    rm = run("rm", "EMIT", 8, "bake_rm")
    normal = run("normal", "NORMAL", 16)
    ao = run("ao", "AO", 64)
    orm = np.stack([ao[..., 0], rm[..., 1], rm[..., 2]], -1)
    return atlas_material(name, color, normal, orm)


def save(px, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((np.clip(px, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path, quality=93, subsampling=0)
    return path


def atlas_material(name, color, normal, orm, double_sided=False):
    """glTF material from three pictures (arrays from 0 to 1, or files)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = not double_sided
    t = m.node_tree
    shader = t.nodes["Principled BSDF"]

    def image(label, px, srgb=False):
        path = px if isinstance(px, Path) else save(px, WORK / f"{name}_{label}.jpg")
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(str(path), check_existing=False)
        n.image.name = f"{name}_{label}"
        n.image.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
        return n.outputs["Color"]

    t.links.new(image("albedo", color, True), shader.inputs["Base Color"])
    nm = t.nodes.new("ShaderNodeNormalMap")
    t.links.new(image("normal", normal), nm.inputs["Color"])
    t.links.new(nm.outputs[0], shader.inputs["Normal"])
    sep = t.nodes.new("ShaderNodeSeparateColor")
    t.links.new(image("orm", orm), sep.inputs[0])
    t.links.new(sep.outputs[1], shader.inputs["Roughness"])
    t.links.new(sep.outputs[2], shader.inputs["Metallic"])
    group = bpy.data.node_groups.get("glTF Material Output")
    if group is None:
        group = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        group.interface.new_socket("Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    g = t.nodes.new("ShaderNodeGroup")
    g.node_tree = group
    t.links.new(sep.outputs[0], g.inputs["Occlusion"])
    return m


def plain_material(name, color, rough, metal=0.0, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = True
    s = m.node_tree.nodes["Principled BSDF"]
    s.inputs["Base Color"].default_value = (*color, 1.0)
    s.inputs["Roughness"].default_value = rough
    s.inputs["Metallic"].default_value = metal
    s.inputs["Alpha"].default_value = alpha
    if alpha < 1.0:
        m.surface_render_method = "BLENDED"
    return m


def use(ob, *materials):
    """Swap the modelling materials for the finished ones."""
    index = [0] * len(ob.data.polygons)
    ob.data.materials.clear()
    for m in materials:
        ob.data.materials.append(m)
    ob.data.polygons.foreach_set("material_index", index)


def triangles(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def simplify(ob, target, name):
    """A copy with about `target` triangles that keeps the same texture."""
    c = ob.copy()
    c.data = ob.data.copy()
    c.name = name
    bpy.context.collection.objects.link(c)
    n = triangles(ob)
    if n > target:
        mod = c.modifiers.new("d", "DECIMATE")
        mod.ratio = target / n
        mod.use_collapse_triangulate = True
        _only(c)
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return c


def export(name, lods, extra=()):
    """Write lod0, lod1, lod2 and any extra nodes. Drops everything only modelling needed."""
    for i, ob in enumerate(lods):
        ob.name = f"lod{i}"
    for ob in (*lods, *extra):
        me = ob.data
        for a in ("part_pos", "part_random", "uv_scale"):
            if a in me.attributes:
                me.attributes.remove(me.attributes[a])
        me.name = f"{name}_{ob.name}"
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        bm.to_mesh(me)
        bm.free()
    # Godot saves each picture as <item>_<file name>.jpg, so don't say the item twice.
    for image in bpy.data.images:
        old = Path(image.filepath)
        if old.parent == WORK and old.name.startswith(f"{name}_"):
            new = WORK / name / old.name.removeprefix(f"{name}_")
            new.parent.mkdir(exist_ok=True)
            image.filepath = str(shutil.copy(old, new))
    _only(*lods, *extra)
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"{name}.glb"
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_yup=True,
        export_apply=True, export_animations=False, export_image_format="AUTO",
        export_vertex_color="ACTIVE" if lods[0].data.color_attributes else "NONE")
    print(f"ITEM {name}: triangles {[triangles(o) for o in lods]} extra {[triangles(o) for o in extra]}, {path.stat().st_size / 1e6:.2f} MB")


def item(name, parts, size=1024, lods=(0.35, 0.08), copies=(), extra=(), **kw):
    """The usual route: join parts, unwrap, bake, simplify, export.

    `copies` is a list of (parts, matrices): those parts are baked once and then repeated, so
    four wheels share one patch of the texture."""
    for ob in parts:
        _tag(ob, 0)
    for i, (group, _) in enumerate(copies):
        for ob in group:
            _tag(ob, i + 1)
    ob = join([*parts, *(o for group, _ in copies for o in group)], name)
    unwrap(ob)
    repeats = [_copy_tagged(ob, i + 1, m) for i, (_, matrices) in enumerate(copies) for m in matrices]
    done = bake(ob, name, size, casters=repeats, **kw)
    for piece in (ob, *repeats):
        use(piece, done)
    ob = join([ob, *repeats], name)
    ob.data.attributes.remove(ob.data.attributes["copy_id"])
    n = triangles(ob)
    export(name, [ob] + [simplify(ob, n * r, f"s{i}") for i, r in enumerate(lods)], extra)


def _tag(ob, value):
    a = ob.data.attributes.new("copy_id", "INT", "FACE")
    a.data.foreach_set("value", [value] * len(ob.data.polygons))


def _copy_tagged(ob, tag, matrix):
    c = copy(ob, matrix)
    bm = bmesh.new()
    bm.from_mesh(c.data)
    layer = bm.faces.layers.int["copy_id"]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[layer] != tag], context="FACES")
    bm.to_mesh(c.data)
    bm.free()
    return c
