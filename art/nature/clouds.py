"""Models fair-weather clouds in Blender and renders them for the drifting clouds in the game.

    python art/nature/clouds.py [cloud numbers...]
Writes clouds.png, 2 across and 4 down. The colour channels are not a colour but the same cloud lit three ways:
red by a sun on its left, green by a sun behind the viewer, blue by a sun behind the cloud. The game mixes them for
wherever the sun is, so one picture is right all day. Alpha is how much sky the cloud hides.
"""
import math
import random
import sys

import bpy
import numpy as np
from mathutils import Vector
from scipy import ndimage

from common import *

WIDE, HIGH = 1024, 512
SHOW = 0.5                          # rendered at this share of the size: clouds have no hard edges
SUNS = {"left": (-0.85, -0.25, 0.65), "front": (0.15, -0.85, 0.65), "behind": (-0.1, 0.9, 0.5)}
# Width, depth and height of each cloud, and how many heaps it is made of.
CLOUDS = [(1.6, 0.8, 0.62, 13), (1.75, 0.7, 0.45, 15), (1.2, 0.8, 0.70, 11), (1.7, 0.7, 0.34, 14),
          (1.0, 0.6, 0.42, 8), (1.8, 0.8, 0.55, 18), (0.8, 0.5, 0.30, 6), (1.5, 0.6, 0.26, 12)]


def heaps(seed: int) -> list:
    """Round heaps on a flat base, biggest in the middle: the shape of a cumulus."""
    wide, deep, high, count = CLOUDS[seed]
    rng = random.Random(seed * 7 + 3)
    out = []
    for i in range(count):
        x = rng.uniform(-1, 1) if i else rng.uniform(-0.25, 0.25)
        room = (1 - x * x) ** 0.6
        r = high * rng.uniform(0.28, 0.46) * (0.45 + 0.65 * room)
        z = rng.uniform(0.0, max(high * room - r, 0.02)) + r * 0.45
        out.append((Vector((x * (wide / 2 - r * 0.6), rng.uniform(-0.5, 0.5) * deep * room, z)), r))
    return out


def cloud(seed: int) -> bpy.types.Object:
    """A volume whose density is worked out by geometry nodes: the heaps, eaten into by noise at the edges."""
    tree = bpy.data.node_groups.new("cloud", "GeometryNodeTree")
    tree.interface.new_socket("Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry")
    node = tree.nodes.new
    link = tree.links.new

    def math_node(op, a, b=None, clamp=False):
        n = node("ShaderNodeMath")
        n.operation = op
        n.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            elif v is not None:
                link(v, n.inputs[i])
        return n.outputs[0]

    def noise(scale, detail, rough, offset):
        n = node("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        move = node("ShaderNodeVectorMath")
        move.inputs[1].default_value = (offset, offset * 1.7, offset * 0.3)
        link(position, move.inputs[0])
        link(move.outputs[0], n.inputs["Vector"])
        return n

    position = node("GeometryNodeInputPosition").outputs[0]
    # Push the point about first, so the heaps get lobes instead of staying balls.
    warp = noise(3.2, 3.0, 0.55, seed * 3.1)
    centred = node("ShaderNodeVectorMath")
    centred.operation = "MULTIPLY_ADD"
    link(warp.outputs["Color"], centred.inputs[0])
    centred.inputs[1].default_value = (0.24, 0.24, 0.20)
    centred.inputs[2].default_value = (-0.12, -0.12, -0.10)
    warped = node("ShaderNodeVectorMath")
    link(position, warped.inputs[0])
    link(centred.outputs[0], warped.inputs[1])
    inside = None
    for at, r in heaps(seed):
        d = node("ShaderNodeVectorMath")
        d.operation = "DISTANCE"
        link(warped.outputs[0], d.inputs[0])
        d.inputs[1].default_value = at
        depth = math_node("SUBTRACT", r, d.outputs["Value"])
        if inside is None:
            inside = depth
        else:
            n = node("ShaderNodeMath")
            n.operation = "SMOOTH_MAX"
            link(inside, n.inputs[0])
            link(depth, n.inputs[1])
            n.inputs[2].default_value = 0.07
            inside = n.outputs[0]
    split = node("ShaderNodeSeparateXYZ")
    link(position, split.inputs[0])
    z = split.outputs["Z"]
    # Crisp cauliflower on top, ragged wisps under the flat base.
    eat = math_node("MULTIPLY", math_node("SUBTRACT", noise(9.0, 7.0, 0.62, seed * 1.3 + 9).outputs[0], 0.40), 0.32)
    base = math_node("MULTIPLY", math_node("SUBTRACT", z, math_node("MULTIPLY", noise(4.0, 4.0, 0.6, seed + 20.0).outputs[0], 0.10)), 0.9)
    n = node("ShaderNodeMath")
    n.operation = "SMOOTH_MIN"
    link(inside, n.inputs[0])
    link(base, n.inputs[1])
    n.inputs[2].default_value = 0.06
    density = math_node("MULTIPLY", math_node("SUBTRACT", n.outputs[0], eat), 15.0, clamp=True)
    cube = node("GeometryNodeVolumeCube")
    link(density, cube.inputs["Density"])
    wide, deep, high, _ = CLOUDS[seed]
    cube.inputs["Min"].default_value = (-1.05, -deep * 0.75, -0.08)
    cube.inputs["Max"].default_value = (1.05, deep * 0.75, 1.0)
    for axis, count in zip("XYZ", (300, 150, 155)):
        cube.inputs["Resolution " + axis].default_value = count
    paint = node("GeometryNodeSetMaterial")
    m = bpy.data.materials.new("cloud")
    m.use_nodes = True
    m.node_tree.nodes.clear()
    vol = m.node_tree.nodes.new("ShaderNodeVolumePrincipled")
    vol.inputs["Color"].default_value = (1, 1, 1, 1)
    vol.inputs["Density"].default_value = 60.0
    vol.inputs["Anisotropy"].default_value = 0.35
    end = m.node_tree.nodes.new("ShaderNodeOutputMaterial")
    m.node_tree.links.new(vol.outputs[0], end.inputs["Volume"])
    paint.inputs["Material"].default_value = m
    link(cube.outputs[0], paint.inputs[0])
    link(paint.outputs[0], node("NodeGroupOutput").inputs[0])
    o = bpy.data.objects.new("cloud", bpy.data.meshes.new("cloud"))
    o.modifiers.new("cloud", "NODES").node_group = tree
    bpy.context.scene.collection.objects.link(o)
    return o


def picture(seed: int) -> np.ndarray:
    scene = reset(int(WIDE * SHOW), int(HIGH * SHOW), 32)
    scene.cycles.volume_bounces = 10
    scene.cycles.max_bounces = 12
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    ortho_camera(scene, (0, -5, 0.42), (math.pi / 2, 0, 0), 2.1)
    cloud(seed)
    light = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    light.data.energy = 3.0
    scene.collection.objects.link(light)
    scene.world.use_nodes = True
    back = scene.world.node_tree.nodes.get("Background") or scene.world.node_tree.nodes.new("ShaderNodeBackground")
    end = next((n for n in scene.world.node_tree.nodes if n.type == "OUTPUT_WORLD"), None) or scene.world.node_tree.nodes.new("ShaderNodeOutputWorld")
    scene.world.node_tree.links.new(back.outputs[0], end.inputs[0])
    back.inputs[0].default_value = (1, 1, 1, 1)
    back.inputs[1].default_value = 0.16
    out = np.zeros((HIGH, WIDE, 4), np.float32)
    for i, to_sun in enumerate(SUNS.values()):
        light.rotation_euler = Vector(to_sun).to_track_quat("Z", "Y").to_euler()
        a = render(scene, f"cloud{seed}")
        a[..., 3] = ndimage.gaussian_filter(a[..., 3], 0.8)          # the denoiser leaves alpha grainy
        for c, values in ((i, a[..., :3].mean(2)), (3, a[..., 3])):
            big = Image.fromarray(values).resize((WIDE, HIGH), Image.BICUBIC)
            out[..., c] = np.asarray(big) if c < 3 else np.maximum(out[..., 3], np.asarray(big)) if i == 0 else out[..., 3]
    return out


if __name__ == "__main__":
    which = [int(a) for a in sys.argv[1:]] or range(len(CLOUDS))
    for seed in which:
        np.save(f"{TMP}/cloud{seed}.npy", picture(seed))
    cells = [np.load(f"{TMP}/cloud{i}.npy") if os.path.exists(f"{TMP}/cloud{i}.npy") else np.zeros((HIGH, WIDE, 4), np.float32) for i in range(len(CLOUDS))]
    sheet = np.concatenate([np.concatenate(cells[i:i + 2], 1) for i in range(0, len(cells), 2)], 0)
    thick = sheet[..., 3] > 0.5
    print("brightest", [round(float(np.percentile(sheet[..., c][thick], 99.5)), 2) for c in range(3)])
    rgb = bleed(sheet[..., :3] / 1.25, sheet[..., 3] * 2.4)
    save(f"{OUT}/clouds.png", np.dstack([np.sqrt(np.clip(rgb, 0, 1)), sheet[..., 3]]))
