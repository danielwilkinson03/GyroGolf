"""Materials and a small studio for looking at the golfer in Blender. Pictures only; the game has its own materials."""
import math
from pathlib import Path

import bpy
from mathutils import Vector

from body import SUFFIX

TEX = Path(__file__).resolve().parents[2] / "game/assets/golfer/textures"
FITTED = TEX.parent / ("textures" + SUFFIX)
TINTS = {"shirt": (0.10, 0.22, 0.42), "trousers": (0.69, 0.61, 0.47), "cap": (0.9, 0.9, 0.9), "belt": (0.09, 0.055, 0.035),
    "hair": (0.10, 0.06, 0.035)}
ROUGH = {"skin": 0.5, "glove": 0.7, "shirt": 0.86, "trousers": 0.88, "cap": 0.85, "hair": 0.6, "eyes": 0.12, "brows": 0.8, "lashes": 0.8}
SHARED = {"legs": "skin", "shorts": "trousers", "socks": "shoes", "bucket": "cap"}      # parts that use another's pictures


def picture(name: str) -> Path | None:
    """A texture of this person's, or one that fits everybody."""
    return next((f for f in (FITTED / name, TEX / name) if f.exists()), None)


def dress() -> None:
    for m in list(bpy.data.materials):
        part = SHARED.get(m.name, m.name.replace("under_", "hair_"))
        kind = part.split("_")[0]
        color = next((f for e in (".jpg", ".png", "_a.jpg", "_plain.jpg") if (f := picture(part + e))), None)
        if not color:
            continue
        name, tint, clear = kind, TINTS.get(kind), color.suffix == ".png"
        normal, surface = picture(part + "_normal.png"), picture(part + "_surface.png")
        m.use_nodes = True
        t, link = m.node_tree, m.node_tree.links.new
        t.nodes.clear()
        out, bsdf = t.nodes.new("ShaderNodeOutputMaterial"), t.nodes.new("ShaderNodeBsdfPrincipled")
        link(bsdf.outputs[0], out.inputs[0])
        bsdf.inputs["Roughness"].default_value = ROUGH.get(kind, 0.5)

        def image(file: Path, is_color: bool):
            n = t.nodes.new("ShaderNodeTexImage")
            n.image = bpy.data.images.load(str(file), check_existing=True)
            n.image.colorspace_settings.name = "sRGB" if is_color else "Non-Color"
            return n
        base = image(color, True)
        source = base.outputs[0]
        if tint:
            mix = t.nodes.new("ShaderNodeVectorMath")
            mix.operation = "MULTIPLY"
            mix.inputs[1].default_value = tint
            link(source, mix.inputs[0])
            source = mix.outputs[0]
        link(source, bsdf.inputs["Base Color"])
        if clear:
            link(base.outputs[1], bsdf.inputs["Alpha"])
        if normal:
            bump = t.nodes.new("ShaderNodeNormalMap")
            link(image(normal, False).outputs[0], bump.inputs["Color"])
            link(bump.outputs[0], bsdf.inputs["Normal"])
        if surface:
            split = t.nodes.new("ShaderNodeSeparateColor")
            link(image(surface, False).outputs[0], split.inputs[0])
            link(split.outputs[1], bsdf.inputs["Roughness"])
            link(split.outputs[2], bsdf.inputs["Metallic"])
        if name == "skin":
            bsdf.inputs["Subsurface Weight"].default_value = 0.12
            bsdf.inputs["Subsurface Scale"].default_value = 0.01


def show(level: int = 0, hair: str = "short", hat: str = "cap", shorts: bool = False) -> None:
    worn = {"cap": hat == "cap", "bucket": hat == "bucket", "trousers": not shorts, "shorts": shorts, "legs": shorts, "socks": shorts}
    for ob in bpy.data.objects:
        if ob.type == "MESH" and ob.name[-2] == "_" and ob.name[-1].isdigit():
            part = ob.name[:-2]
            on = worn.get(part, True)
            if part.startswith(("hair_", "under_")):
                on = part == ("under_" if hat else "hair_") + hair
            ob.hide_render = ob.name[-1] != str(level) or not on


def studio(width: int, height: int, samples: int = 24) -> None:
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.samples = samples
    s.cycles.use_denoising = True
    s.render.resolution_x, s.render.resolution_y = width, height
    s.view_settings.view_transform = "AgX"
    s.view_settings.look = "AgX - Medium High Contrast"
    s.render.use_persistent_data = True
    world = bpy.data.worlds.new("sky")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.68, 0.9, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.7
    s.world = world
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.angle = 4.0, 0.01
    sun.rotation_euler = (math.radians(42), math.radians(18), 0)
    ground = bpy.data.objects.new("ground", bpy.data.meshes.new("ground"))
    ground.data.from_pydata([(-20, -20, 0), (20, -20, 0), (20, 20, 0), (-20, 20, 0)], [], [(0, 1, 2, 3)])
    green = bpy.data.materials.new("ground")
    green.use_nodes = True
    green.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.09, 0.15, 0.045, 1)
    ground.data.materials.append(green)
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    for ob in (sun, ground, camera):
        s.collection.objects.link(ob)
    s.camera = camera


def shoot(path: str, eye: tuple, at: tuple, lens: float = 60) -> None:
    """Takes a picture. Places are in golfer space (+Y up, target -Z)."""
    s = bpy.context.scene
    eye_b, at_b = Vector((eye[0], -eye[2], eye[1])), Vector((at[0], -at[2], at[1]))
    s.camera.location = eye_b
    s.camera.rotation_euler = (at_b - eye_b).to_track_quat("-Z", "Y").to_euler()
    s.camera.data.lens = lens
    s.camera.data.clip_start = 0.02
    s.render.filepath = path
    bpy.ops.render.render(write_still=True)
