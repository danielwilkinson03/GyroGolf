"""Renders a line-up of the exported trees to check them by eye: python art/nature/preview.py out.png lod name..."""
import sys

import bpy

from common import *
from trees import SPECIES

out, lod, names = sys.argv[1], sys.argv[2], sys.argv[3:] or list(SPECIES)
scene = reset(1600, 640, 24)
scene.cycles.use_denoising = False
scene.cycles.max_bounces = 4
scene.view_settings.view_transform = "AgX"
scene.view_settings.exposure = 0.4
scene.render.image_settings.file_format = "PNG"
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.62, 0.9, 1)
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 4
sun.rotation_euler = (0.8, 0.25, 0.4)
scene.collection.objects.link(sun)
x = 0.0
tall = 0.0
for name in names:
    bpy.ops.import_scene.gltf(filepath=f"{OUT}/{name}.glb")
    _k, h, r, atlas, *_ = SPECIES[name]
    x += r + 0.6
    tall = max(tall, h)
    for o in bpy.context.selected_objects:
        if not o.name.startswith("lod" + lod):
            o.hide_render = True
            continue
        o.location.x = x
        for s in o.material_slots:
            m = s.material = s.material.copy()
            m.use_nodes = True
            t = m.node_tree
            t.nodes.clear()
            end = t.nodes.new("ShaderNodeOutputMaterial")
            p = t.nodes.new("ShaderNodeBsdfPrincipled")
            p.inputs["Roughness"].default_value = 0.7
            t.links.new(p.outputs[0], end.inputs[0])
            p.inputs["Base Color"].default_value = (0.13, 0.1, 0.075, 1)
            if m.name.startswith("leaves"):
                tex = t.nodes.new("ShaderNodeTexImage")
                tex.image = bpy.data.images.load(f"{OUT}/{atlas}_albedo.png", check_existing=True)
                t.links.new(tex.outputs[0], p.inputs["Base Color"])
                t.links.new(tex.outputs[1], p.inputs["Alpha"])
    x += r + 0.6
bpy.ops.mesh.primitive_plane_add(size=400)
ground = bpy.data.materials.new("g")
ground.use_nodes = True
ground.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.07, 0.11, 0.03, 1)
bpy.context.object.data.materials.append(ground)
width = max(x, tall * 2.6)
ortho_camera(scene, (x / 2, -100, width * 0.2 - 1), (1.5708, 0, 0), width)
scene.render.filepath = out
bpy.ops.render.render(write_still=True)
