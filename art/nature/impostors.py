"""Pictures of every tree from 8 sides for drawing them far away: python art/nature/impostors.py

impostor_albedo.png (with alpha) and impostor_normal.jpg (half the size): one row per tree in LAYERS order, 8 views across,
each 256 x 512. impostors.json holds the width and height in metres that a picture covers.
"""
import json
import math
import sys

import bpy  # must come first: it provides bmesh
import bmesh
import numpy as np
from PIL import Image

from common import *
from trees import SPECIES

# After the trees in leaf come the ones that stand bare in winter. Trees.LEAF_FALL in the game has the same order.
BARE = [name for name, tree in SPECIES.items() if tree[0] in ("broad", "bush")]
LAYERS = list(SPECIES) + [name + "_bare" for name in BARE]

W, H, VIEWS = 256, 512, 8
BARE_CARDS = 0.24                          # as in game/render/shaders/leaves.gdshader
BARK = (0.115, 0.09, 0.07)


def leaf_material(atlas):
    m = data_material("leaves_" + atlas, {"diff": f"{OUT}/{atlas}_albedo.png", "alpha": f"{OUT}/{atlas}_albedo.png"})
    t = m.node_tree
    for n in t.nodes:
        if n.type == "MIX_SHADER":                 # the atlas keeps its cut-out in its alpha channel
            src = n.inputs[0].links[0].from_node
            t.links.new(src.outputs[1], n.inputs[0])
            # the picture must not be read as plain numbers, or the colours go wrong
            src.image.colorspace_settings.name = "sRGB"
    shade_and_flip(m)
    return m


def shade_and_flip(m):
    """Multiplies the crown shading into the colour, and keeps the soft normals on both sides of a leaf."""
    t = m.node_tree
    col = t.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Color"
    sep = t.nodes.new("ShaderNodeSeparateColor")
    t.links.new(col.outputs[0], sep.inputs[0])
    scale = t.nodes.new("ShaderNodeVectorMath")
    scale.operation = "SCALE"
    t.links.new(t.nodes[m["color_from"]].outputs[0], scale.inputs[0])
    t.links.new(sep.outputs[0], scale.inputs["Scale"])
    m["color_from"] = scale.name
    geo = next(n for n in t.nodes if n.type == "NEW_GEOMETRY")
    flip = t.nodes.new("ShaderNodeMapRange")
    flip.inputs["To Min"].default_value = 1
    flip.inputs["To Max"].default_value = -1
    t.links.new(geo.outputs["Backfacing"], flip.inputs["Value"])
    n = t.nodes.new("ShaderNodeVectorMath")
    n.operation = "SCALE"
    t.links.new(geo.outputs["Normal"], n.inputs[0])
    t.links.new(flip.outputs[0], n.inputs["Scale"])
    t.links.new(n.outputs[0], t.nodes["normal"].inputs[0])


def bake(layer: str):
    name = layer.removesuffix("_bare")
    scene = reset(W * 2, H * 2, 6)
    bpy.ops.import_scene.gltf(filepath=f"{OUT}/{name}.glb")
    tree = None
    for o in list(bpy.context.scene.objects):
        if o.name.startswith("lod0"):
            tree = o
        else:
            bpy.data.objects.remove(o)
    co = np.array([tree.matrix_world @ v.co for v in tree.data.vertices])
    width = 2 * float(np.hypot(co[:, 0], co[:, 1]).max()) * 1.01
    height = float(co[:, 2].max()) * 1.01
    if layer != name:                              # the game also drops the denser half of the bare branches
        tone = np.empty(len(tree.data.loops) * 4, np.float32)
        tree.data.color_attributes["Color"].data.foreach_get("color", tone)
        slot = next(i for i, s in enumerate(tree.material_slots) if s.material.name.startswith("leaves"))
        mesh = bmesh.new()
        mesh.from_mesh(tree.data)
        drop = [f for f in mesh.faces if f.material_index == slot and tone[f.loops[0].index * 4 + 2] > BARE_CARDS]
        bmesh.ops.delete(mesh, geom=drop, context="FACES")
        mesh.to_mesh(tree.data)
        mesh.free()
    leaves = leaf_material(SPECIES[name][3] + layer[len(name):])
    bark = data_material("bark_flat", {})
    node = next(n for n in bark.node_tree.nodes if n.type == "VECT_MATH" and n.operation == "MULTIPLY")
    bark.node_tree.links.remove(node.inputs[0].links[0])
    node.inputs[0].default_value = BARK
    shade_and_flip(bark)
    for s in tree.material_slots:
        s.material = leaves if s.material.name.startswith("leaves") else bark
    # Squeeze the picture to fit the cell: pixels need not be square.
    scene.render.pixel_aspect_x = 1.0
    scene.render.pixel_aspect_y = 1.0
    tall = height / width
    scene.render.resolution_x = W * 2
    scene.render.resolution_y = round(W * 2 * tall)
    cam = ortho_camera(scene, (0, 0, 0), (0, 0, 0), max(width, height))
    color, normal = [], []
    for part in (0, 1):
        use_normals(bool(part))
        for i in range(VIEWS):
            a = 2 * math.pi * i / VIEWS            # view i looks at the side facing (sin a, cos a) in game x, z
            d = Vector((math.sin(a), -math.cos(a), 0))
            cam.location = d * 100 + Vector((0, 0, height / 2))
            cam.rotation_euler = (math.pi / 2, 0, a)
            img = render(scene, "imp")
            if part:
                n = img[..., :3] * 2 - 1
                right, up = np.array([math.cos(a), math.sin(a), 0]), np.array([0, 0, 1])
                img = np.dstack([n @ right, n @ up, n @ np.array(d), img[..., 3]])
            size = lambda ch: np.asarray(Image.fromarray(ch.astype(np.float32)).resize((W, H), Image.BOX))
            pre = np.dstack([size(img[..., k] * img[..., 3]) for k in range(3)] + [size(img[..., 3])])
            pre[..., :3] /= np.maximum(pre[..., 3:], 1e-3)
            (normal if part else color).append(pre)
    c, n = np.concatenate(color, 1), np.concatenate(normal, 1)
    rgb = bleed(srgb(c[..., :3]), c[..., 3])
    nn = bleed(n[..., :3], c[..., 3])
    return np.dstack([rgb, c[..., 3]]), nn * 0.5 + 0.5, {"width": round(width, 2), "height": round(height, 2)}


if __name__ == "__main__":
    if len(sys.argv) > 1:
        for name in sys.argv[1:]:
            c, n, size = bake(name)
            np.savez(f"{TMP}/imp_{name}.npz", c=c, n=n, size=json.dumps(size))
            print(name, size, "cover %.2f" % (c[..., 3] > 0.5).mean())
    else:
        old = [np.asarray(Image.open(f"{OUT}/impostor_{end}")) / 255.0 for end in ("albedo.png", "normal.jpg")]
        colors, normals, sizes = [], [], json.load(open(f"{OUT}/impostors.json"))
        for i, name in enumerate(LAYERS):              # what was not baked again stays as it is
            row = slice(i * H, (i + 1) * H)
            new = np.load(f"{TMP}/imp_{name}.npz") if os.path.exists(f"{TMP}/imp_{name}.npz") else None
            colors.append(new["c"] if new else old[0][row])
            half = slice(i * H // 2, (i + 1) * H // 2)    # normals are half as wide and high: nobody sees more on a far tree
            normals.append(new["n"].reshape(H // 2, 2, -1, 2, 3).mean((1, 3)) if new else old[1][half])
            if new and name in SPECIES:
                sizes[name] = json.loads(str(new["size"]))
        save(f"{OUT}/impostor_albedo.png", np.concatenate(colors))
        save(f"{OUT}/impostor_normal.jpg", np.concatenate(normals), 90)
        with open(f"{OUT}/impostors.json", "w") as f:
            json.dump(sizes, f, indent=1)
