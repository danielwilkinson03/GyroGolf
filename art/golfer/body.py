"""The golfer's shape and skeleton, as plain numbers (no Blender needed).

Space: metres, +Y up, facing +X with the target at -Z, standing on y = 0. This is the
space of the finished file, with the ball at the origin.
"""
import os

import numpy as np

from sources import Body, Proxy

SIDES = ("l", "r")
FINGERS = ("thumb", "index", "middle", "ring", "pinky")

# name: (parent, head joint, tail joint, MakeHuman bones whose weights it takes).
# "@" stands for l or r in names and L or R in MakeHuman bones.
_CORE = {
    "hips": (None, "root", "spine05", ["root", "pelvis.L", "pelvis.R"]),
    "spine_1": ("hips", "spine05", "spine04", ["spine05"]),
    "spine_2": ("spine_1", "spine04", "spine03", ["spine04"]),
    "spine_3": ("spine_2", "spine03", "spine02", ["spine03"]),
    "spine_4": ("spine_3", "spine02", "spine01", ["spine02", "breast.L", "breast.R"]),
    "chest": ("spine_4", "spine01", "neck01", ["spine01"]),
    "neck_1": ("chest", "neck01", "neck02", ["neck01"]),
    "neck_2": ("neck_1", "neck02", "head", ["neck02", "neck03"]),
    "head": ("neck_2", "head", None, ["head"]),
}
_SIDE = {
    "clavicle_@": ("chest", "clavicle.@", "upperarm01.@", ["clavicle.@", "shoulder01.@"]),
    "upperarm_@": ("clavicle_@", "upperarm01.@", "upperarm02.@", ["upperarm01.@"]),
    "upperarm_twist_@": ("upperarm_@", "upperarm02.@", "lowerarm01.@", ["upperarm02.@"]),
    "forearm_@": ("upperarm_twist_@", "lowerarm01.@", "lowerarm02.@", ["lowerarm01.@"]),
    "forearm_twist_@": ("forearm_@", "lowerarm02.@", "wrist.@", ["lowerarm02.@"]),
    "hand_@": ("forearm_twist_@", "wrist.@", "finger3-1.@", ["wrist.@"] + [f"metacarpal{i}.@" for i in range(1, 5)]),
    "thigh_@": ("hips", "upperleg01.@", "lowerleg01.@", ["upperleg01.@", "upperleg02.@"]),
    "shin_@": ("thigh_@", "lowerleg01.@", "foot.@", ["lowerleg01.@", "lowerleg02.@"]),
    "foot_@": ("shin_@", "foot.@", "toe2-1.@", ["foot.@"]),
    "toes_@": ("foot_@", "toe2-1.@", None, [f"toe{i}-{j}.@" for i in range(1, 6) for j in range(1, 4)]),
}


def _bones() -> dict:
    out = dict(_CORE)
    for side in SIDES:
        fill = lambda s: s and s.replace("_@", "_" + side).replace("@", side.upper())
        for name, (parent, head, tail, sources) in _SIDE.items():
            out[fill(name)] = (fill(parent), fill(head), fill(tail), [fill(s) for s in sources])
        for i, finger in enumerate(FINGERS, 1):
            for j in range(1, 4):
                parent = f"{finger}_{j - 1}_{side}" if j > 1 else f"hand_{side}"
                key = f"finger{i}-{j}.{side.upper()}"
                out[f"{finger}_{j}_{side}"] = (parent, key, None, [key])
    return out


BONES = _bones()
NAMES = list(BONES)

# The people to choose from. GOLFER_BODY picks the one the scripts work on.
PEOPLE = {
  "a": {
    "shape": dict(gender=1.0, old=0.22, muscle=0.66, weight=0.5, height=0.556, proportions=0.75,
        race={"caucasian": 0.5, "african": 0.25, "asian": 0.25}),
    # Small changes that give an open, friendly face and a slightly stronger neck and jaw.
    "targets": {"head/head-oval": 0.35, "chin/chin-width-incr": 0.2, "nose/nose-scale-horiz-decr": 0.15,
        "mouth/mouth-angles-up": 0.25, "eyebrows/eyebrows-trans-up": 0.2, "neck/neck-scale-horiz-incr": 0.2},
  },
  "b": {
    "shape": dict(gender=0.0, old=0.2, muscle=0.62, weight=0.48, height=0.60, proportions=0.75,
        race={"caucasian": 0.4, "african": 0.3, "asian": 0.3}),
    "targets": {"head/head-oval": 0.3, "mouth/mouth-angles-up": 0.25, "eyebrows/eyebrows-trans-up": 0.15,
        "nose/nose-scale-horiz-decr": 0.1},
  },
}
BODY = os.environ.get("GOLFER_BODY", "a")
SUFFIX = "" if BODY == "a" else "_" + BODY      # on this person's folder and files
SHOES = "shoes_shoes01"


class Golfer:
    def __init__(self, look: dict = PEOPLE[BODY]) -> None:
        self.mh = Body()
        self.mh.shape(**look["shape"])
        for name, amount in look["targets"].items():
            self.mh.target(name, amount)
        self.shoes = Proxy(SHOES)
        self._ground = self.shoes.fit(self.mh.verts)[:, 1].min()
        self.verts = self.place(self.mh.verts)
        self._rig()

    def place(self, points: np.ndarray) -> np.ndarray:
        """MakeHuman space (decimetres, facing +Z) to golfer space."""
        p = (np.asarray(points) - [0, self._ground, 0]) * 0.1
        return np.stack([p[..., 2], p[..., 1], -p[..., 0]], axis=-1)

    def fit(self, proxy: Proxy) -> np.ndarray:
        return self.place(proxy.fit(self.mh.verts))

    def _rig(self) -> None:
        rig, weights = self.mh.rig("default")

        def joint(spec: dict) -> np.ndarray:
            if spec["strategy"] == "CUBE":
                return self.place(self.mh.group_mean(spec["cube_name"]))
            used = spec["vertex_indices"] if spec["strategy"] == "MEAN" else [spec["vertex_index"]]
            return self.verts[used].mean(axis=0)
        self.parent, self.rest_head, self.rest_tail = {}, {}, {}
        for name, (parent, head, tail, _) in BONES.items():
            self.parent[name] = parent
            self.rest_head[name] = joint(rig[head]["head"])
            self.rest_tail[name] = joint(rig[tail]["head"]) if tail else joint(rig[head]["tail"])
        # The hips turn about the point between the hip joints.
        self.rest_head["hips"] = (self.rest_head["thigh_l"] + self.rest_head["thigh_r"]) / 2
        owner = {}
        for name, (_, _, _, sources) in BONES.items():
            owner.update({s: name for s in sources})
        self.weights = np.zeros((len(self.verts), len(BONES)))
        for bone, rows in weights.items():
            name = bone
            while name not in owner:          # face bones and the like move with their parent
                name = rig[name]["parent"]
            index = np.array([r[0] for r in rows], int)
            np.add.at(self.weights[:, NAMES.index(owner[name])], index, [r[1] for r in rows])
        self.weights = tidy(self.weights)

    def proxy_weights(self, proxy: Proxy) -> np.ndarray:
        mix = (self.weights[proxy.refs] * proxy.weights[:, :, None]).sum(axis=1)
        return tidy(np.clip(mix, 0, None))


def tidy(weights: np.ndarray) -> np.ndarray:
    """At most four bones for each vertex, adding up to 1."""
    out = weights.copy()
    out[out < np.sort(out, axis=1)[:, -4:-3]] = 0
    total = out.sum(axis=1, keepdims=True)
    return np.divide(out, total, out=np.zeros_like(out), where=total > 0)


if __name__ == "__main__":
    golfer = Golfer()
    body = sorted({v for f in golfer.mh.groups["body"] for v in golfer.mh.faces[f]})
    print("height", golfer.verts[body][:, 1].max(), "lowest", golfer.verts[body][:, 1].min())
    print("unweighted", (golfer.weights[body].sum(axis=1) == 0).sum())
    for n in NAMES:
        if not n.endswith("_r"):
            print(n, golfer.rest_head[n].round(3), golfer.rest_tail[n].round(3))
