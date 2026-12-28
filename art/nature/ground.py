"""Models turf blade by blade in Blender, photographs it from above as seamless ground tiles, and exports
the 3D grass patches drawn near the camera.

    python art/nature/ground.py turf fairway|green|rough     # renders one tile
    python art/nature/ground.py pack                         # all layers -> ground_albedo.jpg, ground_detail.jpg
    python art/nature/ground.py patches                      # grass_near.glb, grass_mid.glb, grass_far.glb
Layers, in order: fairway, green, rough, sand, woods, path, dry. They are stacked top to bottom and imported as
a texture array. ground_detail holds the normal in red and green and the height in blue.
"""
import sys

import bpy
import numpy as np
from PIL import Image

from common import *

SIZE = 1024
LAYERS = ["fairway", "green", "rough", "sand", "woods", "path", "dry"]
# tile metres, blades, blade length, blade width, lean, share of straw
TURF = {
    "fairway": (1.1, 90000, 0.020, 0.0030, 0.9, 0.05),
    "green": (0.55, 90000, 0.007, 0.0016, 1.0, 0.03),
    "rough": (1.8, 60000, 0.075, 0.0055, 1.1, 0.09),
}


def blades(rng, roots, length, width, lean, segments):
    """Curved tapering blades as arrays: vertices, triangles, position along the blade, blade index."""
    n = len(roots)
    heading = rng.uniform(0, 2 * np.pi, n)
    d = np.stack([np.cos(heading), np.sin(heading), np.zeros(n)], 1)
    side = np.stack([-d[:, 1], d[:, 0], np.zeros(n)], 1)
    size = length * rng.uniform(0.6, 1.25, n)
    tilt = lean * rng.uniform(0.25, 1.0, n)
    verts, along, faces = [], [], []
    for s in range(segments + 1):
        t = s / segments
        out = np.sin(tilt * t) * t * size
        up = np.cos(tilt * t * 0.9) * t * size
        p = roots + d * out[:, None] + np.array([0, 0, 1]) * up[:, None]
        w = width * (1 - t) ** 0.6 * 0.5 * rng.uniform(0.7, 1.2, n)
        if s < segments:
            verts += [p - side * w[:, None], p + side * w[:, None]]
            along += [np.full(n, t)] * 2
        else:
            verts.append(p)
            along.append(np.full(n, t))
    v = np.stack(verts, 1)                         # blade, vertex, xyz
    k = v.shape[1]
    base = np.arange(n)[:, None] * k
    for s in range(segments):
        a = 2 * s
        if s < segments - 1:
            faces += [base + [a, a + 1, a + 3], base + [a, a + 3, a + 2]]
        else:
            faces.append(base + [a, a + 1, a + 2])
    f = np.stack(faces, 1).reshape(-1, 3)
    return v.reshape(-1, 3), f, np.stack(along, 1).ravel(), np.repeat(np.arange(n), k)


def mesh(name, v, f, colors):
    me = bpy.data.meshes.new(name)
    me.vertices.add(len(v))
    me.vertices.foreach_set("co", v.astype(np.float32).ravel())
    me.loops.add(len(f) * 3)
    me.loops.foreach_set("vertex_index", f.astype(np.int32).ravel())
    me.polygons.add(len(f))
    me.polygons.foreach_set("loop_start", np.arange(0, len(f) * 3, 3, dtype=np.int32))
    me.update(calc_edges=True)
    c = np.ones((len(v), 4), np.float32)
    c[:, :3] = colors
    me.color_attributes.new("Col", "FLOAT_COLOR", "POINT").data.foreach_set("color", c.ravel())
    return me


def turf(name: str) -> None:
    tile, count, length, width, lean, straw = TURF[name]
    rng = np.random.default_rng(3)
    scene = reset(SIZE, SIZE, 20)
    roots = np.concatenate([rng.uniform(0, tile, (count, 2)), np.zeros((count, 1))], 1)
    v, f, along, blade = blades(rng, roots, length, width, lean, 3)
    # Linear colours measured from photographed turf: dark sheath, brighter leaf, a little straw.
    green = np.array([0.075, 0.135, 0.028]) * rng.uniform(0.7, 1.3, (count, 1)) + rng.normal(0, 0.008, (count, 3)) * [1, 1, 0.3]
    dry = np.array([0.30, 0.24, 0.10]) * rng.uniform(0.6, 1.1, (count, 1))
    c = np.where(rng.random((count, 1)) < straw, dry, green)[blade] * (0.45 + 0.75 * along[:, None])
    me = mesh("turf", v, f, np.clip(c, 0.005, 1))
    me.materials.append(data_material("blade", {}, (1, 1, 1), 0.75, length * 0.7))
    for dx in (-1, 0, 1):                          # the neighbours make the edges match
        for dy in (-1, 0, 1):
            o = bpy.data.objects.new("turf", me)
            o.location = (dx * tile, dy * tile, 0)
            scene.collection.objects.link(o)
    q = 2 * tile
    soil = mesh("soil", np.array([[-q, -q, 0], [q, -q, 0], [q, q, 0], [-q, q, 0]]), np.array([[0, 1, 2], [0, 2, 3]]), [0.05, 0.05, 0.02])
    soil.materials.append(data_material("soil", {}, (1, 1, 1), 0.6, length))
    scene.collection.objects.link(bpy.data.objects.new("soil", soil))
    ortho_camera(scene, (tile / 2, tile / 2, 5), (0, 0, 0), tile)
    albedo = render(scene, name)[..., :3]
    use_normals(True)
    n = render(scene, name + "_n")[..., :3] * 2 - 1
    n[..., 2] = np.abs(n[..., 2]) + 0.35           # soften: single blades are too fine to light one by one
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    for m in bpy.data.materials:                   # height
        if "color_from" in m:
            t = m.node_tree
            geo = next(x for x in t.nodes if x.type == "NEW_GEOMETRY")
            t.links.new(geo.outputs["Position"], t.nodes["normal"].inputs[0])
            t.nodes["normal"].inputs[1].default_value = (0, 0, 1 / length)
            t.nodes["normal"].inputs[2].default_value = (0, 0, 0)
    h = np.clip(render(scene, name + "_h")[..., 2], 0, 1)
    np.savez_compressed(f"{TMP}/{name}.npz", albedo=albedo, n=n, h=h)
    print(name, "mean albedo", albedo.mean((0, 1)).round(3))


def photo(asset: str, tint, contrast=1.0):
    """A photo-scanned tile, recoloured to a mean linear colour of `tint`."""
    load = lambda f, mode: np.asarray(Image.open(f"{SRC}/{asset}/{f}.jpg").convert(mode).resize((SIZE, SIZE), Image.LANCZOS), np.float32) / 255
    a = load("Diffuse", "RGB")
    a = np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)
    mean = a.mean((0, 1))
    if tint is not None:
        a = np.clip((a / mean - 1) * contrast + 1, 0.05, 4) * np.array(tint)
    n = load("nor_gl", "RGB") * 2 - 1
    h = load("Displacement", "L")
    h = (h - h.min()) / (np.ptp(h) + 1e-6)
    return a, n, h


def pack() -> None:
    albedo, detail = [], []
    for name in LAYERS:
        if name in TURF:
            z = np.load(f"{TMP}/{name}.npz")
            a, n, h = z["albedo"], z["n"], z["h"]
        else:
            a, n, h = {
                "sand": lambda: photo("sand_01", (0.62, 0.52, 0.37), 0.35),
                "woods": lambda: photo("forest_leaves_03", (0.085, 0.066, 0.036), 0.9),
                "path": lambda: photo("gravel_concrete", (0.30, 0.28, 0.25), 0.8),
                "dry": lambda: photo("forrest_ground_01", (0.17, 0.15, 0.06), 0.8),
            }[name]()
        albedo.append(srgb(a))
        detail.append(np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, h]))
    save(f"{OUT}/ground_albedo.jpg", np.concatenate(albedo), 91)
    save(f"{OUT}/ground_detail.jpg", np.concatenate(detail), 91)


def patches() -> None:
    """One square metre of grass each. Colour r = along the blade, g = random; UV = where the blade stands."""
    for name, count, length, width, segments, lean in (("grass_near", 620, 1.0, 0.0065, 2, 0.8), ("grass_mid", 170, 1.0, 0.015, 2, 0.7),
                                                 ("grass_far", 80, 1.0, 0.035, 1, 0.6)):
        reset(64, 64, 1)
        rng = np.random.default_rng(5)
        side = int(np.ceil(np.sqrt(count)))
        g = (np.stack(np.meshgrid(np.arange(side), np.arange(side)), -1).reshape(-1, 2) + rng.uniform(0, 1, (side * side, 2))) / side - 0.5
        roots = np.concatenate([g, np.zeros((len(g), 1))], 1)
        spine, f, along, blade = blades(np.random.default_rng(6), roots, length, 0.0, lean, segments)
        full, *_ = blades(np.random.default_rng(6), roots, length, width, lean, segments)
        side = (full - spine)[:, :2]
        # Length 1 here: the game scales a blade by what grows there. The mesh holds only the blade's curve;
        # UV says where it stands and UV2 how far each edge is from its middle, both offset by a half.
        me = mesh("grass", spine - roots[blade], f, np.stack([along, rng.random(len(g))[blade], np.zeros(len(spine))], 1))
        for layer, xy in (("UVMap", roots[blade][:, :2]), ("UV2", side)):
            me.uv_layers.new(name=layer).data.foreach_set("uv", (xy + 0.5)[f.ravel()].astype(np.float32).ravel())
        me.materials.append(bpy.data.materials.new("grass"))
        bpy.context.scene.collection.objects.link(bpy.data.objects.new(name, me))
        bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}.glb", export_format="GLB", export_yup=True, export_vertex_color="ACTIVE",
                                  export_all_vertex_colors=False, export_normals=False, export_animations=False)
        print(name, len(f), "triangles")


if __name__ == "__main__":
    {"turf": lambda: turf(sys.argv[2]), "pack": pack, "patches": patches}[sys.argv[1]]()
