"""Turns CC0 photographed skies into the game's sky pictures: python art/nature/skies.py [names...]

Each is turned so the sun is in the middle, cut off 8 degrees below the horizon, scaled to the same average
brightness and squeezed into 8 bits as (x / (x + 1)) ^ (1 / 2.2). The sun's disc is removed: the game draws it.
"""
import json
import sys
import urllib.request

import bpy
import numpy as np

from common import *
from fetch import get

SKIES = {
    "clear": "kloofendal_43d_clear_puresky",
    "partly": "kloofendal_48d_partly_cloudy_puresky",
    "overcast": "kloofendal_overcast_puresky",
    "storm": "overcast_soil_puresky",
    "low_clear": "syferfontein_18d_clear_puresky",
    "low_partly": "table_mountain_1_puresky",
    "sunset": "qwantani_sunset_puresky",
    "sunset_cloudy": "kloppenheim_06_puresky",
    "dusk": "qwantani_dusk_2_puresky",
    "night": "qwantani_moonrise_puresky",
}

if __name__ == "__main__":
    os.makedirs(f"{OUT}/sky", exist_ok=True)
    for name in sys.argv[1:] or SKIES:
        asset = SKIES[name]
        path = f"{SRC}/{asset}/{asset}_4k.hdr"
        if not os.path.exists(path):
            os.makedirs(os.path.dirname(path), exist_ok=True)
            url = json.loads(get("https://api.polyhaven.com/files/" + asset))["hdri"]["4k"]["hdr"]["url"]
            data = get(url)
            with open(path, "wb") as f:
                f.write(data)
        img = bpy.data.images.load(path)
        w, h = img.size
        a = np.empty(w * h * 4, np.float32)
        img.pixels.foreach_get(a)
        bpy.data.images.remove(img)
        a = a.reshape(h, w, 4)[::-1, :, :3]
        lum = a[: h // 2].mean(2)
        small = lum.reshape(h // 16, 8, w // 8, 8).mean((1, 3))
        y, x = np.unravel_index(small.argmax(), small.shape)
        sun_height = 90 - 180 * (y * 8 + 4) / h
        a = np.roll(a, w // 2 - (x * 8 + 4), 1)[: round(h * 98 / 180)]
        weight = np.cos(np.linspace(np.pi / 2, 0, h // 2))[:, None]
        mean = np.average(np.minimum(lum, np.median(lum) * 8), weights=np.broadcast_to(weight, lum.shape))
        a = np.minimum(a / mean * 0.5, 12.0)
        save(f"{OUT}/sky/{name}.jpg", (a / (a + 1)) ** (1 / 2.2), 88)
        print(name, "sun height %.0f" % sun_height, "average colour", (a[: h // 2] * weight[..., None]).mean((0, 1)).round(2))
