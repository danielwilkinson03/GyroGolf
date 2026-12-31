"""Shows a course's holes over public aerial photos, to find what the map has wrong or lacks.

    pip install numpy pillow
    python compare.py <course.json> <out-dir> [--holes 1,2] [--tees] [--draw tee:7:220,4:3 ...]

`game/tests/fix_course.gd` writes the course.json. Each hole is drawn straight, with the pin at the top:
the scale on the left is yards to the pin, the ticks at the bottom are 20 yards apart. The orange mark
is the length on the card and the crosses are the tees. `--tees` looks closer, and wider, round the back tee.
`--draw surface:hole:d,x[,r]` prints an outline for `add` in fixes/<id>.json: a circle of r yards at d yards from the
pin and x yards right of the line, or a polygon when more points follow as /d,x. Print before changing the
back tee, because the line starts there. The photos are the U.S. Department of Agriculture's (public domain).
"""
import argparse
import io
import json
import math
import time
import urllib.parse
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

PHOTOS = "https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPImagery/ImageServer/exportImage?"
YARD = 0.9144
EARTH = 6378137.0
MERCATOR_PER_PIXEL = 2 * math.pi * EARTH / (256.0 * 131072.0)
SURFACES = {"fairway": 3, "tee": 4, "green": 6, "bunker": 7, "water": 8, "path": 9}
COLOURS = {3: (255, 235, 0), 4: (0, 255, 255), 6: (120, 255, 60), 7: (255, 40, 40), 8: (60, 120, 255), 9: (255, 150, 255)}


class Course:
    def __init__(self, path):
        self.data = json.loads(Path(path).read_text())

    def mercator(self, p):
        d = self.data
        half = math.pi * EARTH
        return (d["px0"] + p[..., 0] / d["mx"]) * MERCATOR_PER_PIXEL - half, half - (d["py0"] + p[..., 1] / d["mz"]) * MERCATOR_PER_PIXEL

    def lat_lon(self, p):
        x, y = self.mercator(np.asarray(p, float))
        return [round(math.degrees(2 * math.atan(math.exp(y / EARTH)) - math.pi / 2), 7), round(math.degrees(x / EARTH), 7)]


class Hole:
    """Turns (yards to the pin, yards right of the line) into the course's metres."""

    def __init__(self, hole):
        self.hole = hole
        line = [np.array(p[:2], float) for p in hole["line"]]
        line[-1] = np.array(hole["pin"], float)
        points = np.array([a + (b - a) * k / n for a, b in zip(line, line[1:]) for n in [max(1, int(np.linalg.norm(b - a) / 2))] for k in range(n)] + [line[-1]])
        ahead = points[-1] - points[-min(20, len(points))]
        behind = points[min(20, len(points) - 1)] - points[0]
        before = points[0] - behind / np.linalg.norm(behind) * np.arange(180, 0, -2)[:, None]
        after = points[-1] + ahead / np.linalg.norm(ahead) * np.arange(2, 120, 2)[:, None]
        whole = np.vstack([before, points, after])
        weights = np.exp(-0.5 * (np.arange(-24, 25) / 8.0) ** 2)
        weights /= weights.sum()
        smooth = np.stack([np.convolve(np.pad(whole[:, i], 24, mode="edge"), weights, "valid") for i in (0, 1)], 1)
        smooth[:24], smooth[-24:] = whole[:24], whole[-24:]
        self.line = smooth
        run = np.r_[0, np.cumsum(np.linalg.norm(np.diff(smooth, axis=0), axis=1))]
        self.to_pin = (run[len(before) + len(points) - 1] - run) / YARD
        along = np.gradient(smooth, axis=0)
        along /= np.linalg.norm(along, axis=1)[:, None]
        self.right = np.stack([-along[:, 1], along[:, 0]], 1)

    def at(self, d, x):
        pick = lambda v: np.interp(-np.asarray(d, float), -self.to_pin, v)
        side = np.asarray(x, float) * YARD
        return np.stack([pick(self.line[:, i]) + side * pick(self.right[:, i]) for i in (0, 1)], -1)

    def where(self, p):
        away = self.line - np.asarray(p, float)
        k = int(np.argmin((away ** 2).sum(1)))
        return self.to_pin[k], -(away[k] @ self.right[k]) / YARD


def photo(box, size, cache):
    if not cache.exists():
        query = urllib.parse.urlencode({"bbox": ",".join(map(str, box)), "bboxSR": 3857, "imageSR": 3857, "size": f"{size[0]},{size[1]}", "format": "jpg", "bandIds": "0,1,2", "f": "image"})
        for wait in (3, 8, 20, 0):
            try:
                data = urllib.request.urlopen(PHOTOS + query, timeout=110).read()
                Image.open(io.BytesIO(data)).load()
                cache.write_bytes(data)
                break
            except OSError:
                if not wait:
                    raise
                time.sleep(wait)
    return np.asarray(Image.open(cache).convert("RGB"))


def strip(course, hole, out, tees):
    number, length = hole.hole["number"], hole.hole["length_m"] / YARD
    card = hole.hole.get("card", 0)
    step, half = (0.5, 75) if tees else (0.72, 62)
    top, bottom = ((card or length) - 95, (card or length) + 65) if tees else (-38, length + 78)
    d, x = np.meshgrid(np.arange(top, bottom, step), np.arange(-half, half, step), indexing="ij")
    ground = hole.at(d, x)
    east, north = course.mercator(ground)
    box = [east.min() - 2, north.min() - 2, east.max() + 2, north.max() + 2]
    per_pixel = max(0.6, max(box[2] - box[0], box[3] - box[1]) / 1000)
    size = round((box[2] - box[0]) / per_pixel), round((box[3] - box[1]) / per_pixel)
    key = "-".join(str(round(v)) for v in box)
    picture = photo(box, size, out / f"photo-{key}.jpg")
    column = np.clip((east - box[0]) / (box[2] - box[0]) * size[0], 0, size[0] - 1).astype(int)
    row = np.clip((box[3] - north) / (box[3] - box[1]) * size[1], 0, size[1] - 1).astype(int)
    image = np.clip(picture[row, column] * 1.25, 0, 255).astype(np.uint8)

    west, south = ground.min((0, 1)), ground.max((0, 1))
    scale = 2.0
    kinds = Image.new("L", tuple(int(v) for v in (south - west) * scale + 2), 0)
    for area in course.data["areas"]:
        rings = [(np.array(r, float) - west) * scale for r in area["r"] if len(r) > 2]
        if area["s"] not in COLOURS or not rings or (rings[0].max(0) < 0).any() or (rings[0].min(0) > kinds.size).any():
            continue
        mask = Image.new("L", kinds.size, 0)
        for i, ring in enumerate(rings):
            ImageDraw.Draw(mask).polygon([tuple(p) for p in ring], fill=0 if i else 255)
        kinds.paste(area["s"], (0, 0), mask)
    spots = ((ground - west) * scale).astype(int)
    kind = np.asarray(kinds)[spots[..., 1], spots[..., 0]]
    edge = np.zeros(kind.shape, bool)
    edge[1:] |= kind[1:] != kind[:-1]
    edge[:, 1:] |= kind[:, 1:] != kind[:, :-1]
    inner = np.maximum(kind, np.maximum(np.roll(kind, 1, 0), np.roll(kind, 1, 1)))
    for surface, colour in COLOURS.items():
        image[edge & (inner == surface)] = colour

    sheet = Image.new("RGB", (image.shape[1] + 4, image.shape[0] + 16))
    sheet.paste(Image.fromarray(image), (0, 16))
    draw = ImageDraw.Draw(sheet)
    draw.text((1, 2), f"{number}: par {hole.hole['par']}, {length:.0f} yards, card {card:.0f}", fill="white")
    gap = 20 if tees else 50
    for mark in range(math.ceil(top / gap) * gap, int(bottom), gap):
        y = 16 + (mark - top) / step
        draw.line([(0, y), (7, y)], fill="white")
        draw.text((9, y - 5), str(mark), fill="white", stroke_width=1, stroke_fill="black")
    for tee in hole.hole["tees"]:
        away, aside = hole.where(tee)
        cx, cy = (aside + half) / step, 16 + (away - top) / step
        draw.line([(cx - 3, cy), (cx + 3, cy)], fill="magenta")
        draw.line([(cx, cy - 3), (cx, cy + 3)], fill="magenta")
    if card:
        draw.line([(sheet.width - 18, 16 + (card - top) / step), (sheet.width, 16 + (card - top) / step)], fill="orange", width=3)
    for mark in range(-60, 61, 20):
        draw.line([((mark + half) / step, sheet.height - 5), ((mark + half) / step, sheet.height)], fill="white")
    return sheet


def outline(course, holes, text):
    surface, number, points = text.split(":")
    points = [[float(v) for v in p.split(",")] for p in points.split("/")]
    if len(points) == 1:
        d, x, r = points[0]
        points = [(d + r * math.sin(k * math.pi / 5), x + r * math.cos(k * math.pi / 5)) for k in range(10)]
    return json.dumps({"surface": SURFACES[surface], "ring": [course.lat_lon(holes[int(number)].at(d, x)) for d, x in points]})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("course")
    parser.add_argument("out", type=Path)
    parser.add_argument("--holes", default="")
    parser.add_argument("--tees", action="store_true")
    parser.add_argument("--draw", nargs="+", default=[])
    args = parser.parse_args()
    course = Course(args.course)
    holes = {h["number"]: Hole(h) for h in course.data["holes"]}
    for text in args.draw:
        print(outline(course, holes, text))
    if args.draw:
        return
    args.out.mkdir(parents=True, exist_ok=True)
    wanted = [int(n) for n in args.holes.split(",")] if args.holes else sorted(holes)
    for start in range(0, len(wanted), 9):
        sheets = [strip(course, holes[n], args.out, args.tees) for n in wanted[start:start + 9]]
        page = Image.new("RGB", (sum(s.width for s in sheets), max(s.height for s in sheets)))
        x = 0
        for s in sheets:
            page.paste(s, (x, 0))
            x += s.width
        name = args.out / f"{course.data['id']}-{'tees' if args.tees else 'holes'}-{wanted[start]}.png"
        page.save(name)
        print(name)


main()
