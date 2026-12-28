"""Downloads the CC0 Poly Haven sources the nature scripts build from (about 1.8 GB, never committed).

    python art/nature/fetch.py [names...]      # into $GYROGOLF_ART_SRC, default art/.src
"""
import concurrent.futures as cf
import json
import os
import sys
import urllib.request

SRC = os.environ.get("GYROGOLF_ART_SRC", os.path.join(os.path.dirname(__file__), "..", ".src"))
MODELS = ["fir_tree_01", "pine_tree_01", "tree_small_02", "island_tree_01", "shrub_01", "searsia_lucida"]
TEXTURES = ["sand_01", "leaves_forest_ground", "forrest_ground_03", "pine_bark", "jolcham_oak_bark_01",
            "bark_brown_02", "bark_platanus", "tree_bark_03", "palm_tree_bark", "clean_asphalt"]
HEADERS = {"User-Agent": "game-asset-fetch/1.0"}


def get(url: str) -> bytes:
    return urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS), timeout=180).read()


def fetch(name: str) -> str:
    files = json.loads(get("https://api.polyhaven.com/files/" + name))
    folder = os.path.realpath(os.path.join(SRC, name))
    if "blend" in files and name in MODELS:
        blend = files["blend"]["1k"]["blend"]
        jobs = [(blend["url"], name + ".blend")] + [(v["url"], k) for k, v in blend["include"].items()]
    else:
        jobs = [(files[m]["1k"]["jpg"]["url"], m + ".jpg")
                for m in ("Diffuse", "nor_gl", "Rough", "AO", "Displacement") if m in files]
    for url, rel in jobs:
        path = os.path.realpath(os.path.join(folder, rel))
        if not path.startswith(folder + os.sep):
            raise ValueError("unsafe path in download: " + rel)
        if not os.path.exists(path):
            os.makedirs(os.path.dirname(path), exist_ok=True)
            data = get(url)
            with open(path, "wb") as f:
                f.write(data)
    return name


if __name__ == "__main__":
    with cf.ThreadPoolExecutor(6) as pool:
        for done in pool.map(fetch, sys.argv[1:] or MODELS + TEXTURES):
            print("ok", done)
