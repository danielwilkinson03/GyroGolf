"""Shared helpers for the nature scripts. Blender is z-up; the glTF exporter turns that into y-up."""
import os

import bpy
import numpy as np
from mathutils import Matrix, Vector
from PIL import Image

ROOT = os.path.realpath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.realpath(os.environ.get("GYROGOLF_ART_SRC", os.path.join(ROOT, "art", ".src")))
OUT = os.path.join(ROOT, "game", "assets", "nature")
TMP = os.environ.get("GYROGOLF_ART_TMP", "/tmp/gyrogolf-art")
os.makedirs(OUT, exist_ok=True)
os.makedirs(TMP, exist_ok=True)


def reset(res_x: int, res_y: int, samples: int) -> bpy.types.Scene:
    """Empty scene set up to bake flat data (no tone mapping, transparent film)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.cycles.transparent_max_bounces = 32
    scene.cycles.max_bounces = 2
    scene.render.film_transparent = True
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.view_settings.view_transform = "Raw"
    scene.render.image_settings.file_format = "OPEN_EXR"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "32"
    scene.world = bpy.data.worlds.new("w")
    return scene


def ortho_camera(scene, location, rotation, width: float) -> bpy.types.Object:
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = width
    cam.data.clip_end = 1000
    cam.location = location
    cam.rotation_euler = rotation
    scene.collection.objects.link(cam)
    scene.camera = cam
    return cam


def render(scene, name: str) -> np.ndarray:
    """Renders and returns linear float RGBA, top row first, with straight (not premultiplied) alpha."""
    path = os.path.join(TMP, f"{name}_{os.getpid()}.exr")
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path, check_existing=False)
    w, h = img.size
    a = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    a = a.reshape(h, w, 4)[::-1].copy()
    a[..., :3] /= np.maximum(a[..., 3:], 1e-4)
    a[a[..., 3] < 1e-3, :3] = 0
    return a


def srgb(a: np.ndarray) -> np.ndarray:
    a = np.clip(a, 0, 1)
    return np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055)


def bleed(rgb: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    """Fills transparent pixels with the nearest leaf colour, so edges never show a dark or bright rim."""
    from scipy import ndimage
    idx = ndimage.distance_transform_edt(alpha < 0.5, return_distances=False, return_indices=True)
    return rgb[tuple(idx)]


def save(path: str, a: np.ndarray, quality=90) -> None:
    img = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))
    img.save(path, quality=quality) if path.endswith(".jpg") else img.save(path)
    print("saved", path, img.size, os.path.getsize(path) // 1024, "KB")


def append(asset: str, names: list) -> list:
    with bpy.data.libraries.load(os.path.join(SRC, asset, asset + ".blend"), link=False) as (have, want):
        want.objects = [n for n in names if n in have.objects]
    return [o for o in want.objects if o]


def data_material(name: str, images: dict, tint=(1, 1, 1), ao: float = 0.0, ao_dist: float = 0.3):
    """Material whose emission is the albedo. `use_normals()` flips it to camera-facing normals."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    out = t.nodes.new("ShaderNodeOutputMaterial")
    emit = t.nodes.new("ShaderNodeEmission")
    surface = emit.outputs[0]
    if "diff" in images:
        tex = t.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(images["diff"], check_existing=True)
        color = tex.outputs[0]
    else:
        attr = t.nodes.new("ShaderNodeVertexColor")
        attr.layer_name = "Col"
        color = attr.outputs[0]
    mul = t.nodes.new("ShaderNodeVectorMath")
    mul.operation = "MULTIPLY"
    mul.inputs[1].default_value = tint
    t.links.new(color, mul.inputs[0])
    color = mul.outputs[0]
    if ao > 0:
        node = t.nodes.new("ShaderNodeAmbientOcclusion")
        node.inputs["Distance"].default_value = ao_dist
        node.samples = 4
        ramp = t.nodes.new("ShaderNodeMapRange")
        ramp.inputs["To Min"].default_value = 1 - ao
        t.links.new(node.outputs["AO"], ramp.inputs["Value"])
        scale = t.nodes.new("ShaderNodeVectorMath")
        scale.operation = "SCALE"
        t.links.new(color, scale.inputs[0])
        t.links.new(ramp.outputs[0], scale.inputs["Scale"])
        color = scale.outputs[0]
    t.links.new(color, emit.inputs[0])
    m["color_from"] = color.node.name
    geo = t.nodes.new("ShaderNodeNewGeometry")
    face = t.nodes.new("ShaderNodeVectorMath")
    face.operation = "MULTIPLY_ADD"
    face.inputs[1].default_value = (0.5, 0.5, 0.5)
    face.inputs[2].default_value = (0.5, 0.5, 0.5)
    face.name = "normal"
    t.links.new(geo.outputs["Normal"], face.inputs[0])
    if "alpha" in images:
        tex = t.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(images["alpha"], check_existing=True)
        tex.image.colorspace_settings.name = "Non-Color"
        clear = t.nodes.new("ShaderNodeBsdfTransparent")
        mix = t.nodes.new("ShaderNodeMixShader")
        t.links.new(tex.outputs[0], mix.inputs[0])
        t.links.new(clear.outputs[0], mix.inputs[1])
        t.links.new(surface, mix.inputs[2])
        surface = mix.outputs[0]
    t.links.new(surface, out.inputs[0])
    return m


def use_normals(on: bool) -> None:
    for m in bpy.data.materials:
        if "color_from" in m:
            t = m.node_tree
            emit = next(n for n in t.nodes if n.type == "EMISSION")
            t.links.new(t.nodes["normal" if on else m["color_from"]].outputs[0], emit.inputs[0])


def frame(direction: Vector, normal: Vector) -> Matrix:
    """Rotation whose y axis is `direction` and whose z axis is as close to `normal` as possible."""
    y = direction.normalized()
    x = y.cross(normal).normalized()
    return Matrix((x, y, x.cross(y))).transposed()


def tube(points: list, radii: list, sides: int, color=(0.2, 0.15, 0.1)):
    """Vertices, faces and side/length coordinates of a tapering tube along the points."""
    verts, faces, uvs = [], [], []
    up = Vector((0.31, 0.17, 0.93))
    length = 0.0
    for i, p in enumerate(points):
        d = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
        m = frame(d, up if abs(d.dot(up)) < 0.95 else Vector((1, 0, 0)))
        up = m.col[2].copy()
        if i:
            length += (p - points[i - 1]).length
        for s in range(sides + 1):
            a = 2 * np.pi * s / sides
            verts.append(p + (m.col[0] * float(np.cos(a)) + m.col[2] * float(np.sin(a))) * radii[i])
            uvs.append((s / sides, length))
    n = sides + 1
    for i in range(len(points) - 1):
        for s in range(sides):
            a = i * n + s
            faces.append((a, a + 1, a + 1 + n, a + n))
    return verts, faces, uvs
