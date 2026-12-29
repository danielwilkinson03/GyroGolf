"""Models the spectators and writes game/assets/crowd/person_<n>.glb and people.png.

    python art/crowd/people.py

Bodies, clothes and hair come from the same CC0 MakeHuman data as the golfer (art/golfer/sources.py). A crowd is far
too many people for skeletons, so each point of a person carries how far it moves in four poses, and the game's
shader mixes them (game/render/shaders/crowd.gdshader):
  TEXCOORD_2 to 7, read by Godot as CUSTOM0 to 2: seated, clapping with hands apart, hands together, arms in the air.
Vertex colour: r = layer of people.png / 32, g = what it is / 8 (0 as it is, 1 skin, 2 shirt, 3 trousers, 4 hair,
5 cap), b = how much it turns with the head.
Keep "Generate LODs" off in the .import files: Godot would then count a whole group as one person in its drawing cost.
Each file has four detail levels, lod0 to lod3. The origin is the ground under the hips; people look towards -z.
"""
import sys
from pathlib import Path

import bpy
import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "golfer"))
sys.argv = sys.argv[:1]                       # build.py would read our arguments
import cap as cap_model
from body import LOOK, NAMES, Golfer
from build import PHOTO, Part, activate, rigid, triangles
from sources import Proxy

OUT = Path(__file__).resolve().parents[2] / "game/assets/crowd"
CELL = 512
SKIN, SHIRT, TROUSERS, HAIR, CAP, PLAIN = 1, 2, 3, 4, 5, 0
SKINS = {"male": ["young_caucasian", "middleage_caucasian", "young_asian", "young_african"],
    "female": ["young_caucasian", "middleage_caucasian", "young_asian", "young_african"]}
HAIRS = ["short04", "short02", "ponytail01", "bob01", "long01"]
SUITS = ["male", "female"]
# people.png from top to bottom. The game adds 0 to 3 to a skin's layer.
LAYERS = [f"skin_{s}_{k}" for s in SUITS for k in SKINS[s]] + [f"suit_{s}" for s in SUITS] + ["shoes", "cap"] + [f"hair_{h}" for h in HAIRS]

PEOPLE = [
    dict(sex="male", old=0.2, muscle=0.6, weight=0.5, height=0.55, hair="short04", cap=False, sleeve=0.66),
    dict(sex="male", old=0.6, muscle=0.45, weight=0.8, height=0.5, hair="short02", cap=True, sleeve=0.66),
    dict(sex="male", old=0.4, muscle=0.5, weight=0.6, height=0.62, hair="short04", cap=False, sleeve=9.0),
    dict(sex="female", old=0.15, muscle=0.5, weight=0.45, height=0.5, hair="ponytail01", cap=False, sleeve=9.0),
    dict(sex="female", old=0.6, muscle=0.4, weight=0.65, height=0.45, hair="bob01", cap=False, sleeve=9.0),
    dict(sex="female", old=0.3, muscle=0.5, weight=0.5, height=0.55, hair="long01", cap=False, sleeve=9.0),
]
# Triangles of each part at each detail level.
DETAIL = {"skin": (1000, 330, 70, 16), "suit": (900, 320, 80, 28), "shoes": (150, 50, 12, 4), "hair": (520, 170, 40, 10), "cap": (180, 70, 24, 8)}


def unit(v):
    return v / np.linalg.norm(v)


def between(a, b):
    """The smallest turn that takes direction a to direction b."""
    a, b = unit(a), unit(b)
    v, c = np.cross(a, b), a @ b
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + k + k @ k / (1 + c)


class Poser:
    """Bends a body into a pose and moves points along with it. Space as in body.py: +x ahead, +y up, right is +z."""

    def __init__(self, g: Golfer) -> None:
        self.g = g

    def pose(self, hands: str, seated: bool) -> dict:
        g = self.g
        head = g.rest_head
        turns = {}
        down = np.zeros(3)
        if seated:
            down[1] = 0.53 - head["hips"][1]
            for s, z in (("l", -1), ("r", 1)):
                turns["thigh_" + s] = between(head["shin_" + s] - head["thigh_" + s], np.array([1, -0.06, 0.16 * z]))
                turns["shin_" + s] = between(head["foot_" + s] - head["shin_" + s], np.array([-0.04, -1, 0.02 * z]))
                turns["foot_" + s] = np.eye(3)
        for s, z in (("l", -1), ("r", 1)):
            a, b, c = (head[n + s] for n in ("upperarm_", "forearm_", "hand_"))
            chest = head["spine_4"]
            wrist, elbow = {
                "held": ([0.21, head["hips"][1] + 0.14, 0.045 * z], [-0.4, -0.6, 0.8 * z]),
                "apart": ([0.33, chest[1] + 0.10, 0.17 * z], [-0.2, -1, 0.7 * z]),
                "together": ([0.35, chest[1] + 0.12, 0.035 * z], [-0.2, -1, 0.7 * z]),
                "up": ([a[0] + 0.12, a[1] + 0.46, a[2] + 0.11 * z], [0.3, 0.1, 1.0 * z]),
            }[hands]
            wrist, elbow = np.array(wrist, float), np.array(elbow, float)
            upper, lower = np.linalg.norm(b - a), np.linalg.norm(c - b)
            way = wrist - a
            far = min(np.linalg.norm(way), (upper + lower) * 0.985)
            way = unit(way)
            along = (upper ** 2 - lower ** 2 + far ** 2) / (2 * far)
            side = unit(elbow - way * (elbow @ way))
            bend = a + way * along + side * np.sqrt(max(upper ** 2 - along ** 2, 0))
            turns["upperarm_" + s] = between(b - a, bend - a)
            turns["forearm_" + s] = between(c - b, a + way * far - bend)
            fingers = g.rest_tail["hand_" + s] - c
            aim = {"held": [0.5, -0.8, -0.5 * z], "apart": [0.7, 0.7, 0], "together": [0.7, 0.7, 0], "up": [0.1, 1, 0.05 * z]}[hands]
            turns["hand_" + s] = between(fingers, np.array(aim, float))
        places, full = {}, {}
        for n in NAMES:
            up = g.parent[n]
            full[n] = turns.get(n, full[up] if up else np.eye(3))
            places[n] = places[up] + full[up] @ (head[n] - head[up]) if up else head[n] + down
        return {n: (full[n], places[n]) for n in NAMES}

    def move(self, points, weights, pose) -> np.ndarray:
        out = np.zeros_like(points)
        for i, n in enumerate(NAMES):
            turn, place = pose[n]
            out += weights[:, i:i + 1] * ((points - self.g.rest_head[n]) @ turn.T + place)
        return out


def make(look: dict) -> dict:
    """Parts at full detail: name -> (Part, layer, [what each face is])."""
    female = look["sex"] == "female"
    shape = dict(LOOK["shape"], gender=0.0 if female else 1.0, old=look["old"], muscle=look["muscle"], weight=look["weight"], height=look["height"])
    g = Golfer(dict(LOOK, shape=shape))
    mh, parts = g.mh, {}
    suit = Proxy("outfit_female_casualsuit01" if female else "outfit_male_casualsuit01")
    points, weights = g.fit(suit), g.proxy_weights(suit)

    def along(p):
        t = np.full(len(p), -1.0)
        for s, z in (("l", -1), ("r", 1)):
            a, b = g.rest_head["upperarm_" + s], g.rest_head["forearm_" + s]
            here = p[:, 2] * z > abs(a[2]) - 0.02
            t[here] = ((p[here] - a) @ (b - a)) / ((b - a) @ (b - a))
        return t

    reach = along(points)
    kinds, faces, uvs = [], [], []
    for f, uv in zip(suit.faces, suit.face_uvs):
        u, v = suit.uvs[uv].mean(axis=0)
        if female:
            trousers = v < 0.56 and u < 0.73
        else:
            if (u < 0.33 and v > 0.7) or (u > 0.715 and 0.8 < v < 0.89):
                continue                       # its shoes
            trousers = 0.355 < u < 0.715
        if not trousers and reach[f].min() > look["sleeve"]:
            continue
        faces.append(f)
        uvs.append(suit.uvs[uv])
        kinds.append(TROUSERS if trousers else SHIRT)
    parts["suit"] = (Part("suit", points, faces, uvs, weights), f"suit_{look['sex']}", kinds)

    hidden = np.zeros(len(g.verts), bool)
    hidden[suit.a["deleteVerts"].astype(int)] = True
    hidden[g.shoes.a["deleteVerts"].astype(int)] = True
    hidden &= ~(along(g.verts) > look["sleeve"] - 0.12)
    keep = [f for f in mh.groups["body"] if not hidden[mh.faces[f]].any()]
    parts["skin"] = (Part("skin", g.verts, [mh.faces[f] for f in keep], [mh.uvs[mh.face_uvs[f]] for f in keep], g.weights),
        f"skin_{look['sex']}_{SKINS['male'][0]}", SKIN)
    parts["shoes"] = (Part("shoes", g.fit(g.shoes), g.shoes.faces, [g.shoes.uvs[u] for u in g.shoes.face_uvs], g.proxy_weights(g.shoes)), "shoes", PLAIN)
    skull = g.verts[[v for v in {v for f in mh.groups["body"] for v in mh.faces[f]} if g.weights[v, NAMES.index("head")] > 0.5]]
    hair = Proxy("hair_" + look["hair"])
    p = g.fit(hair)
    if look["cap"]:
        eyes = float(g.fit(Proxy("eyes_high-poly"))[:, 1].mean())
        cap = cap_model.build(skull, eyes)
        parts["cap"] = (Part("cap", cap["verts"], cap["faces"], cap["face_uvs"], rigid(len(cap["verts"]), "head")), "cap", CAP)
        p = cap["tuck"](p)
        front = (p[:, 0] > skull[:, 0].max() - 0.045) & (p[:, 1] > eyes + 0.015)
        hair.faces, hair.face_uvs = zip(*[(f, u) for f, u in zip(hair.faces, hair.face_uvs) if not front[f].any()])
    parts["hair"] = (Part("hair", p, hair.faces, [hair.uvs[u] for u in hair.face_uvs], rigid(len(p), "head")), "hair_" + look["hair"], HAIR)
    return g, parts


def level(g: Golfer, parts: dict, lod: int, name: str):
    poser = Poser(g)
    stand = poser.pose("held", False)
    poses = [poser.pose("held", True), poser.pose("apart", False), poser.pose("together", False), poser.pose("up", False)]
    verts, faces, uvs, colors, moves = [], [], [], [], [[] for _ in poses]
    base = 0
    for key, (part, layer, kind) in parts.items():
        source = part.object
        ob = bpy.data.objects.new("work", source.data.copy())
        bpy.context.collection.objects.link(ob)
        kinds = kind if isinstance(kind, list) else [kind] * len(ob.data.polygons)
        ob.data.materials.clear()
        for i in range(8):                     # the material slot carries what a face is through the thinning
            ob.data.materials.append(bpy.data.materials.get(str(i)) or bpy.data.materials.new(str(i)))
        ob.data.polygons.foreach_set("material_index", kinds)
        activate(ob)
        shrink = ob.modifiers.new("shrink", "DECIMATE")
        shrink.ratio = min(1.0, DETAIL[key][lod] / triangles(ob))
        shrink.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier="shrink")
        me = ob.data
        co = np.array([v.co for v in me.vertices])
        co = np.stack([co[:, 0], co[:, 2], -co[:, 1]], 1)      # back to the golfer's space
        w = np.zeros((len(co), len(NAMES)))
        names = [NAMES.index(x.name) for x in ob.vertex_groups]
        for v in me.vertices:
            for e in v.groups:
                w[v.index, names[e.group]] = e.weight
        w /= np.maximum(w.sum(1, keepdims=True), 1e-6)
        still = poser.move(co, w, stand)
        verts.append(still)
        for out, pose in zip(moves, poses):
            out.append(poser.move(co, w, pose) - still)
        head = w[:, NAMES.index("head")] + 0.6 * w[:, NAMES.index("neck_2")] + 0.3 * w[:, NAMES.index("neck_1")]
        layer_uv = me.uv_layers.active.data
        for p in me.polygons:
            faces.append([base + v for v in p.vertices])
            for li in p.loop_indices:
                uvs.append(tuple(layer_uv[li].uv))
                colors.append((LAYERS.index(layer) / 32, p.material_index / 8, head[me.loops[li].vertex_index], 1))
        base += len(co)
        bpy.data.objects.remove(ob)
    v = np.concatenate(verts)
    middle = np.array([g.rest_head["hips"][0], 0, 0])
    v = v - middle
    me = bpy.data.meshes.new(name)
    me.from_pydata(np.stack([v[:, 2], v[:, 0], v[:, 1]], 1).tolist(), [], faces)
    me.polygons.foreach_set("use_smooth", [True] * len(faces))
    loops = np.array([i for f in faces for i in f])
    me.uv_layers.new(name="UVMap").data.foreach_set("uv", np.array(uvs, np.float32).ravel())
    me.uv_layers.new(name="unused").data.foreach_set("uv", np.zeros(len(loops) * 2, np.float32))
    # In Godot's axes, four poses of three numbers in six pairs. The exporter turns the second of a pair upside down.
    rows = np.concatenate([np.stack([m[:, 2], m[:, 1], -m[:, 0]], 1) for m in (np.concatenate(x) for x in moves)], 1)
    for k in range(6):
        pair = np.stack([rows[:, k * 2], 1 - rows[:, k * 2 + 1]], 1)
        me.uv_layers.new(name=f"move{k}").data.foreach_set("uv", pair[loops].astype(np.float32).ravel())
    me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER").data.foreach_set("color", np.array(colors, np.float32).ravel())
    me.materials.append(bpy.data.materials.get("person") or bpy.data.materials.new("person"))
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    print(name, len(faces), "triangles", "height %.2f" % v[:, 1].max())
    return ob


def picture() -> None:
    def load(name, mode="RGB"):
        return Image.open(PHOTO / name).convert(mode)

    sheet = Image.new("RGBA", (CELL, CELL * len(LAYERS)))
    for i, name in enumerate(LAYERS):
        kind, rest = name.split("_", 1) if "_" in name else (name, "")
        if kind == "skin":
            sex, tone = rest.split("_", 1)
            img = load(f"skin_{tone}_{sex}.jpg")
        elif kind == "suit":
            img = load(f"outfit_{rest}_casualsuit01_dye.jpg")
            if rest == "female":               # no emblem on the chest
                w, h = img.size
                box = (int(w * 0.68), int(h * 0.12), int(w * 0.90), int(h * 0.36))
                img.paste(load("outfit_female_sportsuit01_dye.jpg").resize(img.size).crop(box), box)
        elif kind == "shoes":
            img = load("outfit_shoes01.jpg")
        elif kind == "cap":
            img = Image.new("RGB", (8, 8), (225, 225, 225))
        else:
            img = load(f"hair_{rest}_dye.png", "RGBA")
        sheet.paste(img.convert("RGBA").resize((CELL, CELL), Image.LANCZOS), (0, i * CELL))
    sheet.save(OUT / "people.png")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    picture()
    for i, look in enumerate(PEOPLE):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        g, parts = make(look)
        lods = [level(g, parts, k, f"lod{k}") for k in range(4)]
        for ob in list(bpy.data.objects):
            if ob not in lods:
                bpy.data.objects.remove(ob)
        bpy.ops.export_scene.gltf(filepath=str(OUT / f"person_{i}.glb"), export_format="GLB", export_yup=True, export_apply=False,
            export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_tangents=False, export_materials="EXPORT", export_animations=False)
    print(len(LAYERS), "layers")


if __name__ == "__main__":
    main()
