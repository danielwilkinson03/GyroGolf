"""Traces a course that OpenStreetMap only has an outline of, from public laser surveys.

    pip install numpy scipy pillow scikit-image pyproj "laspy[lazrs]"
    python trace.py stagg-hill wildcat-creek indian-hill [--pictures DIR] [--photo]

`<course>.points.json` says where things are, in survey grid cells (x right, y down): a person or
Claude reads them off the picture and the printed scorecard. This finds each one's real edge in the
survey and writes `<course>.json`, in the same form as OpenStreetMap's own data. Outlines under
`drawn` were read off a public aerial photo instead (`--photo` puts it behind the pictures), for
edges the survey is too old or too faint to show. `retag` corrects OpenStreetMap's own tags, by id
(w for way, r for relation). A course that OpenStreetMap has already mapped needs only those two.
`game/tests/bake_course.gd` then builds the course file from that and OpenStreetMap's surroundings.
"""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd
from skimage import measure
from skimage.graph import route_through_array

from survey import Sheet, Survey

HERE = Path(__file__).parent


def disk(r):
    y, x = np.ogrid[-r : r + 1, -r : r + 1]
    return x * x + y * y <= r * r


def outline(mask, tolerance=1.0):
    smooth = np.pad(nd.gaussian_filter(mask.astype(float), 1.2), 1)
    ring = max(measure.find_contours(smooth, 0.5), key=len) - 1
    return [(float(x), float(y)) for y, x in measure.approximate_polygon(ring, tolerance)]


def rounded(line, closed):
    """Cuts the corners off a hand-drawn line, keeping the ends of an open one."""
    p = np.array(line, float)
    for _ in range(2):
        a, b = (p, np.roll(p, -1, axis=0)) if closed else (p[:-1], p[1:])
        cut = np.stack([0.75 * a + 0.25 * b, 0.25 * a + 0.75 * b], axis=1).reshape(-1, 2)
        p = cut if closed else np.vstack([p[:1], cut, p[-1:]])
    return [(float(x), float(y)) for x, y in p]


DRAWN = {
    "fairway": {"golf": "fairway"},
    "tee": {"golf": "tee"},
    "bunker": {"golf": "bunker"},
    "grassland": {"natural": "grassland"},
    "water": {"natural": "water", "water": "pond"},
    "cartpath": {"golf": "cartpath"},
}


def drawn(points):
    out = []
    for kind, lines in points.get("drawn", {}).items():
        closed = kind != "cartpath"
        out += [(DRAWN[kind], rounded(line, closed), closed) for line in lines]
    return out


class Tracer:
    def __init__(self, points, cache):
        self.points = points
        self.survey = Survey(points["survey"], points["box"], cache)
        self.light = self.survey.brightness(1.0)
        self.shape = self.light.shape
        self.rows, self.cols = np.mgrid[0 : self.shape[0], 0 : self.shape[1]]
        self.soft = nd.gaussian_filter(self.light, 1.2)
        self.green_light, self.green_opening, self.green_edge = self.soft, 8, 40
        if points["green_survey"] != points["survey"]:
            light = Survey(points["green_survey"], points["box"], cache).brightness(1.0)
            # Roofs and roads are far brighter than any grass here and would swamp it.
            self.green_light = nd.gaussian_filter(np.minimum(light, np.percentile(light, 85)), 2.0)
            self.green_edge = 30
        coarse = nd.percentile_filter(self.light[::8, ::8], 30, size=25)
        zoomed = nd.zoom(coarse, 8, order=1)[: self.shape[0], : self.shape[1]]
        self.rough = np.pad(zoomed, [(0, a - b) for a, b in zip(self.shape, zoomed.shape)], mode="edge")
        self.greens = np.zeros(self.shape, bool)

    def near(self, p, r):
        return (self.cols - p[0]) ** 2 + (self.rows - p[1]) ** 2 < r * r

    def strip(self, line, width):
        image = Image.new("L", self.shape[::-1])
        ImageDraw.Draw(image).line([tuple(p) for p in line], fill=1, width=width, joint="curve")
        return np.asarray(image) > 0

    def level(self, light, p, r):
        return np.median(light[p[1] - r : p[1] + r + 1, p[0] - r : p[0] + r + 1])

    def blob_at(self, mask, p, opening):
        labels, _ = nd.label(nd.binary_opening(mask, disk(opening)) if opening else mask)
        here = labels[p[1] - 6 : p[1] + 7, p[0] - 6 : p[0] + 7]
        here = here[here > 0]
        if not here.size:
            raise ValueError(f"nothing found at {p}")
        return nd.binary_fill_holes(labels == np.bincount(here).argmax())

    def green(self, p):
        light = self.green_light
        around = self.near(p, 48) & ~self.near(p, 34)
        edge = (self.level(light, p, 5) + np.percentile(light[around], self.green_edge)) / 2
        found = self.blob_at((light > edge) & self.near(p, 42), p, self.green_opening)
        self.greens |= found
        return outline(found)

    def tee(self, p):
        edge = (self.level(self.light, p, 2) + np.percentile(self.soft[self.near(p, 40)], 35)) / 2
        try:
            found = self.blob_at((self.soft > edge) & self.near(p, 40), p, 2)
        except ValueError:
            found = np.zeros(self.shape, bool)
        if found.sum() * self.survey.metres**2 < 20:
            found = self.near(p, 8)
        return outline(found, 0.8)

    def fairway(self, hole):
        beside = nd.distance_transform_edt(~self.strip(hole["line"], 5)) < 75
        off_green = ~nd.binary_dilation(self.greens, disk(3))
        found = np.zeros(self.shape, bool)
        for p in hole["fairway_at"]:
            light = self.level(self.light, p, 6)
            rough = min(light - 1, self.rough[p[1], p[0]])
            edge = rough + (light - rough) * self.points["fairway_edge"]
            found |= self.blob_at((self.soft > edge) & beside & off_green, p, 9)
        labels, count = nd.label(nd.binary_closing(found, disk(5)))
        pieces = [labels == i for i in range(1, count + 1)]
        return [outline(q, 1.5) for q in pieces if q.sum() * self.survey.metres**2 > 80]

    def hollows(self):
        """Bunkers and ponds: lower and darker than the ground around, and not under trees."""
        s = self.survey
        lower = nd.gaussian_filter(s.ground, 16) - nd.gaussian_filter(s.ground, 1.0) > 0.10
        darker = nd.gaussian_filter(self.light, 14) - self.soft > 0.15 * np.std(self.soft)
        trees = nd.maximum_filter(s.top - s.ground, 5) > 0.9
        return nd.binary_opening(lower & darker & ~trees, disk(2))

    def paths(self):
        """Follows the dark line between the given points."""
        dark = np.clip(nd.gaussian_filter(self.light, 7) - self.soft, 0, None)
        cost = 0.12 + np.exp(-3 * np.clip(dark / np.percentile(dark, 97), 0, 1.5))
        out = []
        for line in self.points["paths"]:
            route = []
            for a, b in zip(line, line[1:]):
                route += route_through_array(cost, a[::-1], b[::-1])[0][1 if route else 0 :]
            smooth = nd.gaussian_filter1d(np.array(route, float), 6, axis=0, mode="nearest")
            out.append([(float(x), float(y)) for y, x in measure.approximate_polygon(smooth, 0.8)])
        return out

    def trace(self):
        """[(tags, points, is it closed)]"""
        points, out = self.points, []
        for hole in points["holes"]:
            out.append(({"golf": "hole", "ref": str(hole["hole"]), "par": str(hole["par"])}, hole["line"], False))
        for p in [h["green"] for h in points["holes"]] + points["practice_greens"]:
            out.append(({"golf": "green"}, self.green(p), True))
        for hole in points["holes"]:
            if "fairway_at" in hole:
                out += [({"golf": "fairway"}, ring, True) for ring in self.fairway(hole)]
            for p in hole.get("tee_at", []):
                out.append(({"golf": "tee"}, self.tee(p), True))
            for s in hole.get("tee_strips", []):
                out.append(({"golf": "tee"}, outline(self.strip(s["line"], s["width"]), 0.8), True))
        hollows = self.hollows()
        for p in points["bunkers"]:
            out.append(({"golf": "bunker"}, outline(nd.binary_dilation(self.blob_at(hollows, p, 0), disk(1)), 0.6), True))
        for b in points.get("drawn_bunkers", []):
            turn = np.linspace(0, 2 * np.pi, 16, endpoint=False)
            ring = [(b["at"][0] + b["size"][0] * np.cos(a), b["at"][1] + b["size"][1] * np.sin(a)) for a in turn]
            out.append(({"golf": "bunker"}, ring, True))
        for p in points.get("ponds", []):
            out.append(({"natural": "water", "water": "pond"}, outline(nd.binary_dilation(self.blob_at(hollows, p, 0), disk(1))), True))
        return out + drawn(points) + [({"golf": "cartpath"}, line, False) for line in self.paths()]

    def check_lengths(self):
        for hole in self.points["holes"]:
            line = np.array(hole["line"], float)
            yards = np.hypot(*np.diff(line, axis=0).T).sum() * self.survey.metres / 0.9144
            print(f"  hole {hole['hole']}: {yards:.0f} yards, card {hole['card_yards']} ({100 * (yards / hole['card_yards'] - 1):+.0f}%)")

    def picture(self, shapes, path, photo):
        low, high = np.percentile(self.light, [2, 98])
        grey = (np.clip((self.light - low) / (high - low), 0, 1) * 255).astype(np.uint8)
        image = self.survey.photo() if photo else Image.fromarray(np.dstack([grey] * 3))
        draw = ImageDraw.Draw(image)
        colours = {"green": "lime", "fairway": "gold", "tee": "magenta", "bunker": "cyan", "cartpath": "red", "hole": "deepskyblue"}
        for tags, line, closed in shapes:
            line = [tuple(p) for p in line]
            draw.line(line + line[:1] if closed else line, fill=colours.get(tags.get("golf"), "blue"), width=1 if photo else 3)
            if "ref" in tags:
                draw.text(line[0], tags["ref"], fill="red", font_size=34)
        image.save(path)


def main():
    ask = argparse.ArgumentParser()
    ask.add_argument("courses", nargs="+")
    ask.add_argument("--pictures", type=Path, help="save what was traced over the survey picture here")
    ask.add_argument("--photo", action="store_true", help="use the aerial photo behind those pictures")
    ask.add_argument("--cache", type=Path, default=Path("/tmp/survey"))
    args = ask.parse_args()
    for name in args.courses:
        points = json.loads((HERE / f"{name}.points.json").read_text())
        tracer = Tracer(points, args.cache) if "survey" in points else None
        sheet = tracer.survey if tracer else Sheet(points["box"], args.cache)
        shapes = tracer.trace() if tracer else drawn(points)
        elements = []
        for i, (tags, line, closed) in enumerate(shapes):
            geometry = [sheet.lat_lon(p) for p in line]
            if closed and geometry[0] != geometry[-1]:
                geometry.append(geometry[0])
            elements.append({"type": "way", "id": 9000000000 + i, "tags": tags, "geometry": geometry})
        rows = ",\n".join(json.dumps(e, separators=(",", ":")) for e in elements)
        retag = json.dumps(points.get("retag", {}), separators=(",", ":"))
        (HERE / f"{name}.json").write_text(f'{{"ref":"{points["ref"]}","retag":{retag},"elements":[\n{rows}\n]}}\n')
        print(name, len(elements), "shapes")
        if not tracer:
            continue
        tracer.check_lengths()
        if args.pictures:
            args.pictures.mkdir(parents=True, exist_ok=True)
            tracer.picture(shapes, args.pictures / f"{name}.png", args.photo)


if __name__ == "__main__":
    main()
