"""Downloads and reads the CC0 MakeHuman data the golfer starts from.

Only data files are used (body mesh, shape targets, rig, skins, hair, shoes); all of
them were released as CC0. They come from two packages on public registries because
those give a fixed version and a checksum.
"""
import gzip
import hashlib
import io
import json
import os
import tarfile
import urllib.request
import zipfile
from pathlib import Path

import numpy as np

CACHE = Path(os.environ.get("GOLFER_CACHE", Path.home() / ".cache/gyrogolf-golfer"))
PACKAGES = {
    "anny": ("https://pypi.org/pypi/anny/0.6.2/json", "anny/data/mpfb2/"),
    "ara": ("https://registry.npmjs.org/ara3d-data/-/ara3d-data-1.4.0.tgz", "package/assets/"),
}
SHA256 = {
    "anny": "bad70bdc2be0dfa9880d60129c3a1339678f08f493184f637dc2825c3e27b8d2",
    "ara": "31493adf286a733f5c066eef152b1ce3c6e616f2e6a99041e69ab7a33caabb1e",
}


def _get(url: str) -> bytes:
    with urllib.request.urlopen(url) as reply:
        return reply.read()


def folder(name: str) -> Path:
    """The unpacked data of one package, downloaded on first use."""
    out = CACHE / name
    if (out / ".done").exists():
        return out
    url, prefix = PACKAGES[name]
    if name == "anny":
        url = next(f["url"] for f in json.loads(_get(url))["urls"] if f["filename"].endswith(".whl"))
    data = _get(url)
    digest = hashlib.sha256(data).hexdigest()
    if digest != SHA256[name]:
        raise RuntimeError(f"{name}: unexpected checksum {digest}")
    if name == "anny":
        archive = zipfile.ZipFile(io.BytesIO(data))
        files = ((n, archive.read(n)) for n in archive.namelist() if not n.endswith("/"))
    else:
        tar = tarfile.open(fileobj=io.BytesIO(data))
        files = ((m.name, tar.extractfile(m).read()) for m in tar.getmembers() if m.isfile())
    for path, content in files:
        if path.startswith(prefix) and ".." not in path:
            target = out / path[len(prefix):]
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(content)
    (out / ".done").touch()
    return out


class Body:
    """The MakeHuman base mesh. Metres, +Y up, facing +Z, until placed by the caller."""

    def __init__(self) -> None:
        root = folder("anny")
        self.root = root
        verts, uvs, self.faces, self.face_uvs, self.groups = [], [], [], [], {}
        group = ""
        for line in (root / "3dobjs/base.obj").read_text().splitlines():
            part = line.split()
            if not part:
                continue
            if part[0] == "v":
                verts.append([float(x) for x in part[1:4]])
            elif part[0] == "vt":
                uvs.append([float(x) for x in part[1:3]])
            elif part[0] == "g":
                group = part[1]
            elif part[0] == "f":
                corners = [c.split("/") for c in part[1:]]
                self.groups.setdefault(group, []).append(len(self.faces))
                self.faces.append([int(c[0]) - 1 for c in corners])
                self.face_uvs.append([int(c[1]) - 1 for c in corners])
        self.verts = np.array(verts)
        self.uvs = np.array(uvs)

    def target(self, name: str, amount: float) -> None:
        """Adds one MakeHuman shape target."""
        if abs(amount) < 1e-5:
            return
        text = gzip.decompress((self.root / "targets" / f"{name}.target.gz").read_bytes()).decode()
        rows = np.array([[float(x) for x in l.split()] for l in text.splitlines() if l and l[0] != "#"])
        if len(rows):
            self.verts[rows[:, 0].astype(int)] += rows[:, 1:4] * amount

    def shape(self, gender: float, old: float, muscle: float, weight: float, height: float,
            proportions: float, race: dict) -> None:
        """Mixes the "macro" targets the way MakeHuman does. All values are 0 to 1."""
        def split(value: float, low: str, mid: str, high: str) -> list:
            if value < 0.5:
                return [(low, 1 - value * 2), (mid, value * 2)]
            return [(mid, 2 - value * 2), (high, value * 2 - 1)]
        genders = [("male", gender), ("female", 1 - gender)]
        ages = [("young", 1 - old), ("old", old)]
        muscles = split(muscle, "minmuscle", "averagemuscle", "maxmuscle")
        weights = split(weight, "minweight", "averageweight", "maxweight")
        for g, a in genders:
            for y, b in ages:
                for r, amount in race.items():
                    self.target(f"macrodetails/{r}-{g}-{y}", a * b * amount)
                for m, c in muscles:
                    for w, d in weights:
                        mix = a * b * c * d
                        self.target(f"macrodetails/universal-{g}-{y}-{m}-{w}", mix)
                        for folder_, value, low, high in (
                                ("height", height, "minheight", "maxheight"),
                                ("proportions", proportions, "uncommonproportions", "idealproportions")):
                            kind = high if value > 0.5 else low
                            self.target(f"macrodetails/{folder_}/{g}-{y}-{m}-{w}-{kind}",
                                mix * abs(value * 2 - 1))

    def group_mean(self, name: str) -> np.ndarray:
        used = sorted({v for f in self.groups[name] for v in self.faces[f]})
        return self.verts[used].mean(axis=0)

    def rig(self, name: str) -> tuple[dict, dict]:
        """A MakeHuman rig: {bone: definition}, and {bone: [[vertex, weight], ...]}."""
        base = self.root / "rigs/standard"
        rig = json.loads((base / f"rig.{name}.json").read_text())
        weights = json.loads((base / f"weights.{name}.json").read_text())
        return rig, weights["weights"]


class Proxy:
    """Hair, shoes or clothes that follow the body: each vertex hangs on three body vertices."""

    TYPES = {"Uint8Array": "u1", "Uint16Array": "<u2", "Int16Array": "<i2",
        "Uint32Array": "<u4", "Float32Array": "<f4"}

    def __init__(self, name: str) -> None:
        data = gzip.decompress((folder("ara") / "proxies" / f"{name}.pack").read_bytes())
        head = int.from_bytes(data[4:8], "little")
        info = json.loads(data[8:8 + head])
        self.meta = info["meta"]
        self.a = {x["name"]: np.frombuffer(data, self.TYPES[x["type"]], x["length"], 8 + head + x["offset"])
            for x in info["arrays"]}
        self.refs = self.a["refs"].reshape(-1, 3).astype(int)
        self.weights = self.a["weights"].reshape(-1, 3)
        ends = np.cumsum(self.a["faceSizes"].astype(int))
        self.faces = [list(map(int, x)) for x in np.split(self.a["faceVerts"], ends[:-1])]
        self.face_uvs = [list(map(int, x)) for x in np.split(self.a["faceUVs"], ends[:-1])]
        self.uvs = self.a["uvs"].reshape(-1, 2)

    def fit(self, body_verts: np.ndarray) -> np.ndarray:
        scale = np.ones(3)
        for axis, (a, b, size) in enumerate(self.meta.get("scale") or []):
            scale[axis] = abs(body_verts[int(a)][axis] - body_verts[int(b)][axis]) / size
        spots = (body_verts[self.refs] * self.weights[:, :, None]).sum(axis=1)
        return spots + self.a["offsets"].reshape(-1, 3) * scale
