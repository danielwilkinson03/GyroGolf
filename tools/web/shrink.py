#!/usr/bin/env python3
"""Makes the pictures in a copy of the game small enough for a phone's browser, which has far less memory
to give than an app does. Usage: shrink.py <copy of game/>. Never run it on game/ itself.
Needs pillow."""
import pathlib
import re
import sys

from PIL import Image

# First match wins: longest side in pixels. A picture of several layers counts one layer.
LIMITS = [
    (r"assets/nature/ground_detail", 512),
    (r"assets/nature/(impostor|ground_albedo|clouds)", 1024),
    (r"assets/nature/noise", 0),
    (r"assets/nature/sky/", 2048),
    (r"assets/nature/", 512),
    (r"assets/items/clubhouse.*_(orm|normal)", 128),
    (r"assets/items/.*_albedo", 512),
    (r"assets/items/", 256),
    (r"assets/golfer/", 512),
    (r"ui/backdrop/", 1600),
]
Image.MAX_IMAGE_PIXELS = None


def main() -> None:
    game = pathlib.Path(sys.argv[1]).resolve()
    if game == pathlib.Path(__file__).resolve().parents[2] / "game":
        sys.exit("shrink.py: give it a copy, not the game itself")
    for path in sorted(p for e in ("jpg", "png") for p in game.rglob(f"*.{e}") if ".godot" not in p.parts):
        name = path.relative_to(game).as_posix()
        limit = next((size for pattern, size in LIMITS if re.match(pattern, name)), 0)
        settings = path.with_name(path.name + ".import").read_text()
        layers = re.search(r"^slices/vertical=(\d+)", settings, re.M)
        rows = int(layers[1]) if layers else 1
        with Image.open(path) as picture:
            picture.load()
            w, h = picture.size
            h //= rows
            if not limit or max(w, h) <= limit:
                continue
            k = limit / max(w, h)
            size = (round(w * k), round(h * k))
            # Layer by layer, or neighbours would bleed into each other.
            small = Image.new(picture.mode, (size[0], size[1] * rows))
            for i in range(rows):
                small.paste(picture.crop((0, i * h, w, (i + 1) * h)).resize(size, Image.LANCZOS), (0, i * size[1]))
        small.save(path, **({"quality": 94, "subsampling": 0} if path.suffix == ".jpg" else {}))


main()
