"""Materials and a small studio for looking at the golfer in Blender. Pictures only; the game has its own materials."""
import math
from pathlib import Path

import bpy
from mathutils import Vector

TEX = Path(__file__).resolve().parents[2] / "game/assets/golfer/textures"
LOOKS = {   # part: (colour, tint, normal, surface, roughness, see-through)
    "skin": ("skin_a.jpg", None, "skin_normal.png", "skin_surface.png", 0.5, False),
    "glove": ("glove.jpg", None, "glove_normal.png", "glove_surface.png", 0.7, False),
    "shirt": ("shirt_plain.jpg", (0.10, 0.22, 0.42), "shirt_normal.png", "shirt_surface.png", 0.86, False),
    "trousers": ("trousers_stone.jpg", None, "trousers_normal.png", "trousers_surface.png", 0.88, False),
    "shoes": ("shoes.jpg", None, "shoes_normal.png", "shoes_surface.png", 0.5, False),
    "cap": ("cap.jpg", (0.9, 0.9, 0.9), "cap_normal.png", None, 0.85, False),
    "hair": ("hair.png", (0.10, 0.06, 0.035), None, None, 0.6, True),
    "hair_cap": ("hair_cap.png", (0.10, 0.06, 0.035), None, None, 0.6, True),
    "belt": ("belt.jpg", (0.09, 0.055, 0.035), "belt_normal.png", "belt_surface.png", 0.5, False),
    "eyes": ("eyes.jpg", None, None, None, 0.12, False),
    "brows": ("brows.png", None, None, None, 0.8, True),
    "lashes": ("lashes.png", None, None, None, 0.8, True),
}


def dress(changes: dict | None = None) -> None:
    for name, look in (LOOKS | (changes or {})).items():
        color, tint, normal, surface, rough, clear = look
        m = bpy.data.materials.get(name)
        if not m:
            continue
        m.use_nodes = True
        t, link = m.node_tree, m.node_tree.links.new
        t.nodes.clear()
        out, bsdf = t.nodes.new("ShaderNodeOutputMaterial"), t.nodes.new("ShaderNodeBsdfPrincipled")
        link(bsdf.outputs[0], out.inputs[0])
        bsdf.inputs["Roughness"].default_value = rough

        def image(file: str, is_color: bool):
            n = t.nodes.new("ShaderNodeTexImage")
            n.image = bpy.data.images.load(str(TEX / file), check_existing=True)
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


def show(level: int = 0, cap: bool = True) -> None:
    for ob in bpy.data.objects:
        if ob.type == "MESH" and ob.name[-2] == "_" and ob.name[:-2] in LOOKS:
            part, own = ob.name[:-2], int(ob.name[-1])
            worn = {"cap": cap, "hair_cap": cap, "hair": not cap}.get(part, True)
            ob.hide_render = own != level or not worn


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
