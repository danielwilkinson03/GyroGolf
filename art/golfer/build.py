"""Builds the golfer's meshes and textures in Blender and saves them for animate.py.

Run: python build.py [work-folder]
"""
import json
import sys
from pathlib import Path

import bpy  # must come before the other Blender modules
import bmesh
import numpy as np
from mathutils import Vector
from mathutils.kdtree import KDTree
from PIL import Image

import cap as cap_model
from body import NAMES, Golfer, tidy
from sources import Proxy, folder

WORK = Path(sys.argv[1] if len(sys.argv) > 1 else "/tmp/golfer")
TEX = Path(__file__).resolve().parents[2] / "game/assets/golfer/textures"
PHOTO = folder("ara") / "textures"
SIZE = 1024

SKINS = {                                # photo behind each skin tone
    "a": "skin_young_caucasian_male.jpg",
    "b": "skin_young_asian_male.jpg",
    "c": ("skin_young_asian_male.jpg", "skin_middleage_african_male.jpg"),     # a mix of the two
    "d": "skin_young_african_male.jpg",
}
# Triangles for each part at each detail level; None keeps every triangle, 0 leaves the part out.
DETAIL = {
    "skin": (11000, 4000, 900), "glove": (3000, 900, 200), "shirt": (6500, 2300, 700),
    "trousers": (6000, 2100, 650), "shoes": (2900, 900, 260), "cap": (1500, 700, 200), "belt": (None, 180, 0),
    "hair_cap": (1500, 700, 160), "hair": (None, 700, 300), "eyes": (None, 90, 0),
    "brows": (None, 0, 0), "lashes": (None, 0, 0),
}
FACES = {
    "blink": {"eye-left-closure": 1.0, "eye-right-closure": 1.0},
    "smile": {"mouth-corner-puller": 0.75, "mouth-open": 0.12, "eye-left-slit": 0.3, "eye-right-slit": 0.3},
    "grimace": {"mouth-depression": 0.5, "mouth-compression": 0.4, "eyebrows-left-down": 0.7,
        "eyebrows-right-down": 0.7, "eye-left-slit": 0.35, "eye-right-slit": 0.35},
}


def to_blender(p: np.ndarray) -> np.ndarray:
    return np.stack([p[..., 0], -p[..., 2], p[..., 1]], axis=-1)


def from_blender(p: np.ndarray) -> np.ndarray:
    return np.stack([p[..., 0], p[..., 2], -p[..., 1]], axis=-1)


class Part:
    """One mesh being built: points, faces, texture coordinates, bone weights, face shapes."""

    def __init__(self, name: str, verts, faces, face_uvs, weights, shapes=None) -> None:
        used = sorted({v for f in faces for v in f})
        index = {v: i for i, v in enumerate(used)}
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([Vector(v) for v in to_blender(np.asarray(verts)[used])], [],
            [[index[v] for v in f] for f in faces])
        layer = mesh.uv_layers.new(name="source")
        layer.data.foreach_set("uv", np.array([uv for f in face_uvs for uv in f], dtype=np.float32).ravel())
        for polygon in mesh.polygons:
            polygon.use_smooth = True
        self.object = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(self.object)
        rows = np.asarray(weights)[used]
        for b, bone in enumerate(NAMES):
            if rows[:, b].any():
                group = self.object.vertex_groups.new(name=bone)
                for v in np.nonzero(rows[:, b])[0]:
                    group.add([int(v)], float(rows[v, b]), "REPLACE")
        self.shapes = {k: d[used] for k, d in (shapes or {}).items()}
        self.start = np.asarray(verts)[used]


def activate(ob) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def triangles(ob) -> int:
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


# ---------------------------------------------------------------- shapes

def rigid(count: int, bone: str) -> np.ndarray:
    out = np.zeros((count, len(NAMES)))
    out[:, NAMES.index(bone)] = 1
    return out


def vertex_normals(verts: np.ndarray, faces: list) -> np.ndarray:
    normal = np.zeros_like(verts)
    for f in faces:
        n = np.cross(verts[f[2]] - verts[f[0]], verts[f[-1]] - verts[f[1]])
        normal[f] += n
    return normal / np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)


def smoothed(values: np.ndarray, faces: list, times: int, amount: np.ndarray | float = 1.0) -> np.ndarray:
    """Averages each vertex's values with its neighbours'."""
    pairs = np.array([(f[i], f[i - 1]) for f in faces for i in range(len(f))])
    pairs = np.unique(np.sort(pairs, axis=1), axis=0)
    count = np.maximum(np.bincount(pairs.ravel(), minlength=len(values)), 1)[:, None]
    mix = 0.5 * np.broadcast_to(np.asarray(amount, float).reshape(-1, 1), (len(values), 1))
    for _ in range(times):
        total = np.zeros_like(values)
        np.add.at(total, pairs[:, 0], values[pairs[:, 1]])
        np.add.at(total, pairs[:, 1], values[pairs[:, 0]])
        values = values * (1 - mix) + total / count * mix
    return values


def make_parts(g: Golfer) -> dict:
    mh, verts = g.mh, g.verts
    parts = {}
    suit = Proxy("outfit_male_casualsuit01")
    suit_verts, suit_weights = g.fit(suit), g.proxy_weights(suit)
    shapes = {}
    for name, mix in FACES.items():
        before = mh.verts.copy()
        for target, amount in mix.items():
            mh.target(f"expression/units/caucasian/{target}", amount)
        shapes[name] = (g.place(mh.verts) - verts)
        mh.verts = before

    # How far along the upper arm a point is: 0 at the shoulder, 1 at the elbow.
    def along(points: np.ndarray, side: str) -> np.ndarray:
        a, b = g.rest_head["upperarm_" + side], g.rest_head["forearm_" + side]
        return (points - a) @ (b - a) / ((b - a) @ (b - a))
    hem = 0.66

    # Skin: only what the clothes leave bare.
    hidden = set(suit.a["deleteVerts"].tolist()) | set(g.shoes.a["deleteVerts"].tolist())
    arm = np.zeros(len(verts), bool)
    for side in "lr":
        names = [n for n in NAMES if n.endswith("_" + side) and not n.startswith(("clav", "thigh", "shin", "foot", "toes"))]
        mine = g.weights[:, [NAMES.index(n) for n in names]].sum(axis=1) > 0.5
        arm |= mine & (along(verts, side) > hem - 0.16)
    # The glove ends on a clean line just above the lead wrist, and the skin starts just inside it.
    wrist, elbow = g.rest_head["hand_l"], g.rest_head["forearm_l"]
    up_arm = (elbow - wrist) / np.linalg.norm(elbow - wrist)
    above_wrist = np.where(verts[:, 2] < -0.3, (verts - wrist) @ up_arm, 1.0)
    skin, glove = [], []
    low = g.rest_head["chest"][1]
    for f in mh.groups["body"]:
        face = mh.faces[f]
        inside_arm = arm[face].all()
        if not inside_arm and (any(v in hidden for v in face) or verts[face][:, 1].mean() < low):
            continue
        if above_wrist[face].min() < 0.03:
            glove.append(f)
        if above_wrist[face].max() > 0.012:
            skin.append(f)
    parts["skin"] = Part("skin", verts, [mh.faces[f] for f in skin],
        [mh.uvs[mh.face_uvs[f]] for f in skin], g.weights, shapes)
    glove_faces = [mh.faces[f] for f in glove]
    normal = vertex_normals(verts, glove_faces)
    parts["glove"] = Part("glove", verts + normal * 0.0016, glove_faces,
        [mh.uvs[mh.face_uvs[f]] for f in glove], g.weights)
    cut(parts["glove"].object, wrist + up_arm * 0.025, up_arm)
    rim(parts["glove"].object, 0.0025)

    # Shirt and trousers come as one mesh; its texture layout tells them apart.
    kinds = {"shirt": [], "trousers": []}
    for f, uv in zip(range(len(suit.faces)), suit.face_uvs):
        u, v = suit.uvs[uv].mean(axis=0)
        if (u < 0.33 and v > 0.7) or (u > 0.715 and 0.8 < v < 0.89):
            continue                          # its shoes
        kinds["trousers" if 0.355 < u < 0.715 else "shirt"].append(f)
    for name, chosen in kinds.items():
        points = suit_verts.copy()
        faces = [suit.faces[f] for f in chosen]
        weights = tidy(smoothed(suit_weights, faces, 12))      # cloth bends more gently than skin
        if name == "shirt":
            waist = np.clip((g.rest_head["spine_4"][1] - points[:, 1]) / 0.08, 0, 1)
            points = smoothed(points, faces, 6, waist)        # the photo's sharpest tucks fold badly
            points += vertex_normals(points, faces) * 0.0015
            for side in "lr":                 # a short sleeve is loose around the arm
                a, b = g.rest_head["upperarm_" + side], g.rest_head["forearm_" + side]
                t = along(points, side)
                sleeve = suit_weights[:, [NAMES.index(n + side) for n in
                    ("upperarm_", "upperarm_twist_", "forearm_", "forearm_twist_", "hand_")]].sum(axis=1)
                out = points - (a + t[:, None] * (b - a))
                out /= np.linalg.norm(out, axis=1, keepdims=True)
                loose = 0.013 * np.clip((t - 0.15) / 0.5, 0, 1) * np.clip(sleeve * 1.5 - 0.5, 0, 1)
                points += out * loose[:, None]
        parts[name] = Part(name, points, faces, [suit.uvs[suit.face_uvs[f]] for f in chosen], weights)
    shirt = parts["shirt"].object
    ends = []
    for side in "lr":
        a, b = g.rest_head["upperarm_" + side], g.rest_head["forearm_" + side]
        ends.append(a + (b - a) * hem)
        cut(shirt, ends[-1], b - a)
    rim(shirt, 0.004, ends)

    parts["belt"] = make_belt(g, parts["trousers"].object)
    shoe_verts = g.fit(g.shoes)
    for side in (-1, 1):                      # slimmer socks stay inside the trousers
        sock = (np.sign(shoe_verts[:, 2]) == side) & (shoe_verts[:, 1] > 0.112)
        ankle = shoe_verts[sock][:, [0, 2]].mean(axis=0)
        shoe_verts[np.ix_(sock, [0, 2])] = ankle + (shoe_verts[np.ix_(sock, [0, 2])] - ankle) * 0.75
    parts["shoes"] = Part("shoes", shoe_verts, g.shoes.faces,
        [g.shoes.uvs[u] for u in g.shoes.face_uvs], g.proxy_weights(g.shoes))

    head = NAMES.index("head")
    skull = verts[[v for v in {v for f in mh.groups["body"] for v in mh.faces[f]} if g.weights[v, head] > 0.5]]
    eye = Proxy("eyes_high-poly")
    eye_verts = g.fit(eye)
    cap = cap_model.build(skull, float(eye_verts[:, 1].mean()))
    parts["cap"] = Part("cap", cap["verts"], cap["faces"], cap["face_uvs"], rigid(len(cap["verts"]), "head"))
    # The model has a clear outer shell over each eye, which a game doesn't need.
    seen = [i for i, u in enumerate(eye.face_uvs) if not (eye.uvs[u].mean(axis=0) @ [1, -1] > 0.7)]
    parts["eyes"] = Part("eyes", eye_verts, [eye.faces[i] for i in seen], [eye.uvs[eye.face_uvs[i]] for i in seen], rigid(len(eye_verts), "head"))
    for name, proxy, fix in (("hair", "hair_short04", None), ("hair_cap", "hair_short02", cap["tuck"]),
            ("brows", "eyebrows_eyebrow001", None), ("lashes", "eyelashes_eyelashes01", None)):
        p = Proxy(proxy)
        points, faces, face_uvs = g.fit(p), p.faces, p.face_uvs
        if fix:                               # no fringe under the cap
            front = points[:, 0] > skull[:, 0].max() - 0.045
            high = points[:, 1] > eye_verts[:, 1].mean() + 0.015
            seen = [i for i, f in enumerate(faces) if not (front & high)[f].any()]
            faces, face_uvs = [faces[i] for i in seen], [face_uvs[i] for i in seen]
            points = fix(points)
        moved = {k: (d[p.refs] * p.weights[:, :, None]).sum(axis=1) for k, d in shapes.items()}
        parts[name] = Part(name, points, faces, [p.uvs[u] for u in face_uvs], rigid(len(points), "head"),
            moved if name in ("brows", "lashes") else None)
    return parts


def make_belt(g: Golfer, trousers) -> Part:
    """A belt over the one printed on the trousers' photo, with a plain metal buckle."""
    points = from_blender(np.array([v.co for v in trousers.data.vertices]))
    around, half = 56, 0.0165
    centre = np.array([-0.005, 0, 0])
    waist = points[points[:, 1] > g.rest_head["hips"][1] - 0.02]
    low = lambda a: g.rest_head["hips"][1] + 0.062 - 0.024 * np.cos(a)     # lower at the front
    angle = np.arctan2(waist[:, 2], waist[:, 0] - centre[0])
    far = np.hypot(waist[:, 0] - centre[0], waist[:, 2])
    radius = []
    for a in np.linspace(0, 2 * np.pi, around, endpoint=False):
        close = (np.abs((angle - a + np.pi) % (2 * np.pi) - np.pi) < 0.12) & (np.abs(waist[:, 1] - low(a)) < 0.02)
        radius.append(np.percentile(far[close], 90))
    radius = np.convolve(np.r_[radius[-2:], radius, radius[:2]], [0.1, 0.25, 0.3, 0.25, 0.1], "valid") + 0.0015
    verts, faces, uvs = [], [], []
    for j in range(around + 1):
        a = j / around * 2 * np.pi
        r = radius[j % around]
        for high, out in ((half, -0.004), (half, 0.002), (-half, 0.002), (-half, -0.004)):
            verts.append(centre + [(r + out) * np.cos(a), low(a) + high, (r + out) * np.sin(a)])
    for j in range(around):
        for i in range(3):
            q = [j * 4 + i, j * 4 + i + 1, j * 4 + i + 5, j * 4 + i + 4]
            faces.append(q)
            v0, v1 = (0.0, 0.05, 0.40, 0.45)[i:i + 2]
            uvs.append([(j / 14, v0), (j / 14, v1), ((j + 1) / 14, v1), ((j + 1) / 14, v0)])
    front = centre + [radius[0] + 0.002, low(0), 0]
    lean = np.array([0.10, 0.995, 0])

    def box(y0: float, y1: float, z0: float, z1: float, thick: float) -> None:
        start = len(verts)
        for x in (-0.004, thick):
            for y, z in ((y0, z0), (y0, z1), (y1, z1), (y1, z0)):
                verts.append(front + [x - 9 * z * z, 0, z] + lean * y)
        for q in ((4, 7, 6, 5), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
            faces.append([start + i for i in q])
            uvs.append([(0.2, 0.6), (0.8, 0.6), (0.8, 0.9), (0.2, 0.9)])
    box(0.016, 0.0205, -0.024, 0.024, 0.0045)
    box(-0.0205, -0.016, -0.024, 0.024, 0.0045)
    box(-0.0205, 0.0205, 0.020, 0.0245, 0.0045)
    box(-0.0205, 0.0205, -0.0245, -0.020, 0.0045)
    box(-0.002, 0.002, -0.020, 0.024, 0.006)
    verts = np.array(verts)
    names = [v.name for v in trousers.vertex_groups]
    tree = KDTree(len(points))
    for i, p in enumerate(points):
        tree.insert(p, i)
    tree.balance()
    weights = np.zeros((len(verts), len(NAMES)))
    for i, p in enumerate(verts):
        for _, near, d in tree.find_n(p if i < (around + 1) * 4 else front, 4):
            for e in trousers.data.vertices[near].groups:
                weights[i, NAMES.index(names[e.group])] += e.weight / (d + 0.002)
    return Part("belt", verts, faces, uvs, tidy(weights))


def cut(ob, point: np.ndarray, direction: np.ndarray) -> None:
    """Cuts a sleeve and drops everything beyond the cut."""
    where, along = Vector(to_blender(point)), Vector(to_blender(direction)).normalized()
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    side = np.sign(where.y)
    # The plane also passes through the body, so keep to the arm's side.
    geom = [x for x in bm.verts[:] + bm.edges[:] + bm.faces[:] if all(v.co.y * side > abs(where.y) - 0.13
        for v in ([x] if isinstance(x, bmesh.types.BMVert) else x.verts))]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=where, plane_no=along, clear_outer=False, clear_inner=False)
    gone = [v for v in bm.verts if (v.co - where).dot(along) > 1e-5 and v.co.y * side > abs(where.y) - 0.13]
    bmesh.ops.delete(bm, geom=gone, context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()


def rim(ob, depth: float, near: list | None = None) -> None:
    """Folds open cloth edges inward so the cloth looks thick. near: only edges close to these points."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    layer = bm.loops.layers.uv.active
    normal = {v: v.normal.copy() for v in bm.verts}
    edges = [e for e in bm.edges if e.is_boundary and (near is None
        or min((e.verts[0].co - Vector(to_blender(p))).length for p in near) < 0.12)]
    into = {}
    for e in edges:                           # direction from the edge into the cloth
        middle = e.link_faces[0].calc_center_median() - (e.verts[0].co + e.verts[1].co) / 2
        for v in e.verts:
            into[v] = into.get(v, Vector()) + middle.normalized()
    for step in range(2):
        made = bmesh.ops.extrude_edge_only(bm, edges=edges)["geom"]
        fresh = [x for x in made if isinstance(x, bmesh.types.BMVert)]
        origin = {}
        for v in fresh:
            for e in v.link_edges:
                other = e.other_vert(v)
                if other in normal and other not in fresh:
                    origin[v] = other
        for v, o in origin.items():
            v.co = o.co + (-normal[o] * depth if step == 0 else into[o].normalized() * 0.012 - normal[o] * depth * 0.3)
            normal[v], into[v] = normal[o], into[o]
        for face in {f for v in fresh for f in v.link_faces}:   # reuse the edge's texture
            for loop in face.loops:
                if loop.vert in origin:
                    source = next((l for l in origin[loop.vert].link_loops if l.face is not face), None)
                    if source:
                        loop[layer].uv = source[layer].uv
            face.smooth = True
        edges = [e for e in made if isinstance(e, bmesh.types.BMEdge) and e.is_boundary
            and all(v in origin for v in e.verts)]
    bm.to_mesh(ob.data)
    bm.free()


# ---------------------------------------------------------------- textures

def pack(part: Part, enlarge=None) -> None:
    """Lays the part's texture islands out again so they fill one image."""
    ob = part.object
    layer = ob.data.uv_layers.new(name="UVMap")
    ob.data.uv_layers.active = layer
    if enlarge:
        for loop in layer.data:
            if enlarge(loop.uv):
                loop.uv = loop.uv * 1.7
    activate(ob)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin=0.006)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake(ob, build, kind: str = "EMIT", size: int = SIZE, samples: int = 1) -> np.ndarray:
    """Renders a value into the part's texture. build(tree, output) sets up the material."""
    material = bpy.data.materials.new("bake")
    material.use_nodes = True
    tree = material.node_tree
    tree.nodes.clear()
    output = tree.nodes.new("ShaderNodeOutputMaterial")
    build(tree, output)
    image = bpy.data.images.new("bake", size, size, float_buffer=True, is_data=True)
    target = tree.nodes.new("ShaderNodeTexImage")
    target.image = image
    tree.nodes.active = target
    ob.data.materials.clear()
    ob.data.materials.append(material)
    activate(ob)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.render.bake.margin = 12
    bpy.ops.object.bake(type=kind)
    out = np.empty(size * size * 4, dtype=np.float32)
    image.pixels.foreach_get(out)
    bpy.data.images.remove(image)
    ob.data.materials.clear()
    bpy.data.materials.remove(material)
    return out.reshape(size, size, 4)[..., :3]       # first row is the bottom of the image


def photo_node(tree, name: str, color: bool):
    image = tree.nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(str(PHOTO / name), check_existing=True)
    image.image.colorspace_settings.name = "sRGB" if color else "Non-Color"
    uv = tree.nodes.new("ShaderNodeUVMap")
    uv.uv_map = "source"
    tree.links.new(uv.outputs[0], image.inputs[0])
    return image


def bake_photo(ob, name: str, size: int = SIZE) -> np.ndarray:
    def build(tree, output) -> None:
        emit = tree.nodes.new("ShaderNodeEmission")
        tree.links.new(photo_node(tree, name, True).outputs[0], emit.inputs[0])
        tree.links.new(emit.outputs[0], output.inputs[0])
    return bake(ob, build, size=size)


def bake_normal(ob, name: str, strength: float, size: int = SIZE) -> np.ndarray:
    def build(tree, output) -> None:
        shader = tree.nodes.new("ShaderNodeBsdfDiffuse")
        bump = tree.nodes.new("ShaderNodeNormalMap")
        bump.uv_map = "source"
        bump.inputs["Strength"].default_value = strength
        tree.links.new(photo_node(tree, name, False).outputs[0], bump.inputs["Color"])
        tree.links.new(bump.outputs[0], shader.inputs["Normal"])
        tree.links.new(shader.outputs[0], output.inputs[0])
    return bake(ob, build, "NORMAL", size)


def bake_place(ob, size: int = SIZE) -> np.ndarray:
    """The golfer-space position of every texel, so patterns can follow the body."""
    def build(tree, output) -> None:
        emit = tree.nodes.new("ShaderNodeEmission")
        place = tree.nodes.new("ShaderNodeNewGeometry")
        shift = tree.nodes.new("ShaderNodeVectorMath")      # colours can't be negative
        shift.inputs[1].default_value = (5, 5, 5)
        tree.links.new(place.outputs["Position"], shift.inputs[0])
        tree.links.new(shift.outputs[0], emit.inputs[0])
        tree.links.new(emit.outputs[0], output.inputs[0])
    return from_blender(bake(ob, build, size=size) - 5)


def bake_shade(ob, distance: float, size: int = SIZE) -> np.ndarray:
    def build(tree, output) -> None:
        emit = tree.nodes.new("ShaderNodeEmission")
        shade = tree.nodes.new("ShaderNodeAmbientOcclusion")
        shade.inputs["Distance"].default_value = distance
        shade.samples = 16
        tree.links.new(shade.outputs["AO"], emit.inputs[1])
        tree.links.new(emit.outputs[0], output.inputs[0])
    return blur(bake(ob, build, size=size, samples=16)[..., 0], 1)


def blur(a: np.ndarray, radius: float) -> np.ndarray:
    from scipy.ndimage import gaussian_filter
    return gaussian_filter(a, (radius, radius) + (0,) * (a.ndim - 2))


def srgb(a: np.ndarray) -> np.ndarray:
    a = np.clip(a, 0, 1)
    return np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055)


def grey(a: np.ndarray) -> np.ndarray:
    return a @ np.array([0.2126, 0.7152, 0.0722], dtype=a.dtype)


def save(name: str, a: np.ndarray, color: bool = False) -> None:
    a = srgb(a) if color else np.clip(a, 0, 1)
    if a.ndim == 2:
        a = np.repeat(a[..., None], 3, axis=2)
    Image.fromarray((a[::-1] * 255 + 0.5).astype(np.uint8)).save(TEX / name, quality=93, subsampling=0)


def save_surface(name: str, shade: np.ndarray, rough: np.ndarray) -> None:
    """Occlusion in red, roughness in green, metal (none) in blue."""
    save(name, np.stack([shade, np.broadcast_to(rough, shade.shape), np.zeros_like(shade)], axis=-1))


def relief(height: np.ndarray, strength: float) -> np.ndarray:
    dy, dx = np.gradient(height)
    n = np.stack([-dx * strength, -dy * strength, np.ones_like(height)], axis=-1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True) * 0.5 + 0.5


def combine(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    n = np.concatenate([(a[..., :2] + b[..., :2] - 1) * 2, a[..., 2:] * 2 - 1], axis=-1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True) * 0.5 + 0.5


def step(a: np.ndarray, edge: float, soft: float) -> np.ndarray:
    return np.clip((a - edge) / soft + 0.5, 0, 1)


def make_textures(g: Golfer, parts: dict) -> None:
    rng = np.random.default_rng(7)
    weave = blur(rng.normal(size=(SIZE, SIZE)).astype(np.float32), 0.7)
    for p in parts.values():
        p.object.hide_render = p.object.name in ("hair", "lashes")

    # Skin: four tones in the same layout, with pores and creases taken from the photo.
    ob = parts["skin"].object
    pack(parts["skin"], lambda uv: uv.x > 0.63 and uv.y > 0.14)
    shade = bake_shade(ob, 0.04)
    for key, photo in SKINS.items():
        names = photo if isinstance(photo, tuple) else (photo,)
        color = np.exp(np.mean([np.log(bake_photo(ob, n) + 0.01) for n in names], axis=0)) - 0.01
        if key == "a":
            tone = grey(color)
            save("skin_normal.png", relief(tone - blur(tone, 4), 5.0))
        save(f"skin_{key}.jpg", np.clip(color * 0.92, 0.012, 0.75), True)
    save_surface("skin_surface.png", shade, 0.5)

    ob = parts["glove"].object
    pack(parts["glove"])
    crease = grey(bake_photo(ob, SKINS["a"], 512))
    crease = crease / np.maximum(blur(crease, 12), 1e-3)
    fine = blur(crease, 1)
    white = 0.66 * np.clip(fine, 0.6, 1.1) * (1 + 0.02 * weave[:512, :512])
    save("glove.jpg", white[..., None] * np.array([1, 0.985, 0.95]), True)
    save("glove_normal.png", relief(fine, 6.0))
    save_surface("glove_surface.png", bake_shade(ob, 0.03, 512), 0.7)

    # Shirt: light grey, so the game can tint it to any colour.
    ob = parts["shirt"].object
    pack(parts["shirt"])
    shade = bake_shade(ob, 0.07)
    place = bake_place(ob)
    folds = bake_normal(ob, "outfit_male_casualsuit01_normal.jpg", 0.8)
    # A polo opens only at the top, so the photo's long button strip is smoothed away below that.
    front = (place[..., 0] > 0) & (np.abs(place[..., 2]) < 0.03)
    neck = place[..., 1][front & (np.abs(place[..., 2]) < 0.012)].max()
    strip = blur((front & (place[..., 1] < neck - 0.10)).astype(np.float32), 5)[..., None]
    folds = folds * (1 - strip) + blur(folds, 14) * strip
    button = np.zeros_like(shade)
    for drop in (0.028, 0.078):
        away = np.hypot(place[..., 1] - (neck - drop), place[..., 2])
        button = np.maximum(button, step(-away, -0.0052, 0.001) * front)
    seam = np.exp(-((np.abs(place[..., 2]) - 0.015) / 0.0012) ** 2) * (place[..., 1] > neck - 0.115)
    seam = np.maximum(seam, np.exp(-((place[..., 1] - neck + 0.115) / 0.0012) ** 2) * (np.abs(place[..., 2]) < 0.015)) * front
    save("shirt_normal.png", combine(folds, relief(weave * 0.12 + blur(button * 2 - seam, 1), 1.0)))
    save_surface("shirt_surface.png", shade, 0.86)
    cloth = 0.72 * (0.55 + 0.45 * shade) * (1 + 0.025 * weave)
    trim = np.ones_like(cloth)
    for side in "lr":
        a, b = g.rest_head["upperarm_" + side], g.rest_head["forearm_" + side]
        t = (place - a) @ (b - a) / np.linalg.norm(b - a)
        end = 0.66 * np.linalg.norm(b - a)
        outer = np.abs(place[..., 2]) > abs(a[2]) - 0.02
        line = np.exp(-((t - (end - 0.022)) / 0.0012) ** 2) * outer
        trim *= 1 - 0.3 * line
    trim *= (1 - 0.25 * seam) * (1 - 0.35 * button)
    y = place[..., 1]
    chest = g.rest_head["chest"][1]
    save("shirt_plain.jpg", cloth * trim, True)
    stripe = np.abs((y / 0.034) % 1 - 0.5) < 0.09
    save("shirt_stripe.jpg", cloth * trim * (1 - 0.55 * blur(stripe.astype(np.float32), 0.7)), True)
    block = step(y, chest + 0.045, 0.002)
    thin = np.exp(-((y - (chest + 0.030)) / 0.0035) ** 2)
    save("shirt_block.jpg", cloth * trim * (1 - 0.6 * np.maximum(block, thin)), True)

    # Trousers. The photo's belt is dark, so its shading is held back; make_belt() covers it.
    ob = parts["trousers"].object
    pack(parts["trousers"])
    shade = bake_shade(ob, 0.07)
    tone = grey(bake_photo(ob, "outfit_male_casualsuit01.jpg"))
    folds = bake_normal(ob, "outfit_male_casualsuit01_normal.jpg", 0.8)
    save("trousers_normal.png", combine(folds, relief(weave, 0.10)))
    save_surface("trousers_surface.png", shade, 0.88)
    detail = tone / np.maximum(blur(tone, 6), 1e-3)
    cloth = (0.6 + 0.4 * shade) * np.clip(0.75 + 0.25 * detail, 0.88, 1.1) * (1 + 0.02 * weave)
    for key, color in (("stone", (0.50, 0.44, 0.34)), ("navy", (0.050, 0.062, 0.095)),
            ("grey", (0.235, 0.24, 0.25)), ("white", (0.70, 0.69, 0.66))):
        save(f"trousers_{key}.jpg", cloth[..., None] * np.array(color), True)

    # Belt: leather in the lower half of the image, metal in the upper half.
    parts["belt"].object.data.uv_layers.active.name = "UVMap"
    v, u = np.mgrid[0:128, 0:128] / 128
    grain = blur(rng.normal(size=(128, 128)), 1.2)
    edge = np.exp(-((np.abs(v - 0.225) - 0.15) / 0.008) ** 2)
    metal = v > 0.5
    leather = 0.62 * (1 + 0.12 * grain) * (1 - 0.45 * edge)
    save("belt.jpg", np.where(metal, 0.62, leather), True)
    save("belt_normal.png", relief(np.where(metal, 0, grain * 0.5 - edge), 0.5))
    save("belt_surface.png", np.stack([np.ones_like(v), np.where(metal, 0.32, 0.55), metal * 1.0], axis=-1))

    # Shoes: the photo's leather detail on white uppers, over a pale rubber sole.
    ob = parts["shoes"].object
    ob.data.uv_layers.active.name = "UVMap"
    photo = np.asarray(Image.open(PHOTO / "outfit_shoes01.jpg").convert("RGB"), np.float32)[::-1] / 255
    photo = photo ** 2.2
    tone = grey(photo)
    near = np.clip(tone / np.maximum(blur(tone, 10), 1e-3), 0.25, 1.35)
    v, u = np.mgrid[0:SIZE, 0:SIZE] / SIZE
    white = near[..., None] ** 0.8 * np.array([0.62, 0.62, 0.60])
    sole = (v > 0.69) & (u < 0.835)
    opening = np.hypot((u - 0.645) / 0.125, (v - 0.36) / 0.10) < 1.0
    sock = (v > 0.735) & (u > 0.835)
    white[sole] = near[sole][:, None] * np.array([0.10, 0.10, 0.11])
    white[opening] = near[opening][:, None] * np.array([0.09, 0.09, 0.1])
    white[sock] = photo[sock] * 0.8
    save("shoes.jpg", white, True)
    normal = np.asarray(Image.open(PHOTO / "outfit_shoes01_normal.jpg").convert("RGB"), np.float32)[::-1] / 255
    save("shoes_normal.png", normal)
    save_surface("shoes_surface.png", np.clip(near, 0.5, 1), np.where(sole | sock, 0.85, 0.5))

    parts["cap"].object.data.uv_layers.active.name = "UVMap"
    height, darker = cap_model.height_map(512)
    save("cap.jpg", 0.72 * darker * (1 + 0.03 * weave[:512, :512]), True)
    save("cap_normal.png", relief(blur(height, 0.6) + 0.10 * weave[:512, :512], 1.2))

    for name in ("hair", "hair_cap", "eyes", "brows", "lashes"):
        parts[name].object.data.uv_layers.active.name = "UVMap"
    under = Image.open(PHOTO / "hair_short02_dye.png").convert("RGBA").resize((512, 512), Image.LANCZOS)
    under.putalpha(mask(under, (420, 480, 512, 512)))      # a caption is printed in that corner
    under.save(TEX / "hair_cap.png")
    Image.open(PHOTO / "hair_short04_dye.png").convert("RGBA").save(TEX / "hair.png")
    Image.open(PHOTO / "eyes_brown.png").convert("RGB").resize((512, 512), Image.LANCZOS).save(TEX / "eyes.jpg")
    Image.open(PHOTO / "eyebrows_eyebrow001.png").convert("RGBA").resize((256, 256), Image.LANCZOS).save(TEX / "brows.png")
    Image.open(PHOTO / "eyelashes_eyelashes01.png").convert("RGBA").resize((256, 256), Image.LANCZOS).save(TEX / "lashes.png")


def mask(image: Image.Image, blank: tuple) -> Image.Image:
    """The image's transparency, without the caption printed in one corner."""
    alpha = image.getchannel("A")
    alpha.paste(0, blank)
    return alpha


# ---------------------------------------------------------------- detail levels

def finish(parts: dict) -> dict:
    count = {}
    for name, part in parts.items():
        ob = part.object
        for layer in [l.name for l in ob.data.uv_layers if l.name != "UVMap"]:
            ob.data.uv_layers.remove(ob.data.uv_layers[layer])
        material = bpy.data.materials.new(name)
        full = ob.data
        for level, wanted in enumerate(DETAIL[name]):
            if wanted == 0:
                continue
            copy = bpy.data.objects.new(f"{name}_{level}", full.copy())
            bpy.context.collection.objects.link(copy)
            for group in ob.vertex_groups:
                copy.vertex_groups.new(name=group.name)
            copy.data.materials.clear()
            copy.data.materials.append(material)
            if wanted and triangles(copy) > wanted:
                activate(copy)
                shrink = copy.modifiers.new("shrink", "DECIMATE")
                shrink.ratio = wanted / triangles(copy)
                shrink.use_collapse_triangulate = True
                bpy.ops.object.modifier_apply(modifier="shrink")
            limit_weights(copy)
            if part.shapes and level == 0:
                add_shapes(copy, part)
            count[copy.name] = triangles(copy)
        bpy.data.objects.remove(ob)
    return count


def limit_weights(ob) -> None:
    names = [g.name for g in ob.vertex_groups]
    rows = np.zeros((len(ob.data.vertices), len(names)))
    for v in ob.data.vertices:
        for e in v.groups:
            rows[v.index, e.group] = e.weight
    rows = tidy(rows) if len(names) > 4 else rows / rows.sum(axis=1, keepdims=True)
    for v in ob.data.vertices:
        for e in list(v.groups):
            weight = float(rows[v.index, e.group])
            if weight > 0:
                e.weight = weight
            else:
                ob.vertex_groups[e.group].remove([v.index])


def add_shapes(ob, part: Part) -> None:
    tree = KDTree(len(part.start))
    for i, p in enumerate(to_blender(part.start)):
        tree.insert(p, i)
    tree.balance()
    ob.shape_key_add(name="Basis")
    near = [tree.find_n(v.co, 3) for v in ob.data.vertices]
    for name, move in part.shapes.items():
        key = ob.shape_key_add(name=name)
        key.value = 0
        shift = to_blender(move)
        for i, found in enumerate(near):
            w = np.array([1 / (d + 1e-5) for _, _, d in found])
            key.data[i].co = ob.data.vertices[i].co + Vector((shift[[f[1] for f in found]] * w[:, None]).sum(0) / w.sum())


def main() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    TEX.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    golfer = Golfer()
    parts = make_parts(golfer)
    make_textures(golfer, parts)
    count = finish(parts)
    for level in range(3):
        print(f"level {level}:", {k[:-2]: n for k, n in count.items() if k.endswith(f"_{level}")},
            sum(n for k, n in count.items() if k.endswith(f"_{level}") and k != f"hair_{level}"))
    (WORK / "count.json").write_text(json.dumps(count))
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "model.blend"))


if __name__ == "__main__":
    main()
