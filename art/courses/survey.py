"""Downloads a U.S. Geological Survey laser survey (3DEP lidar, public domain) and flattens it to a grid.

The surveys record how brightly the ground reflects the laser. Mown grass is bright, sand and paths
are dark, so greens, tees, fairways, bunkers and paths show up as in a black-and-white photo.
"""
import io
import json
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import laspy
import numpy as np
from PIL import Image
from pyproj import Transformer
from scipy import ndimage as nd

HOST = "https://usgs-lidar-public.s3.amazonaws.com/"
PHOTOS = "https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPPlus/ImageServer/exportImage?"
PHOTO_TILE = 900  # bigger requests time out
CELL = 0.7  # web map metres; about 0.54 real metres in Kansas
NOISE = (7, 18)
GROUND = (2, 9)


def _get(url):
    for attempt in range(4):
        try:
            return urllib.request.urlopen(url, timeout=60).read()
        except OSError:
            if attempt == 3:
                raise


class Sheet:
    """Squares of CELL over `box` (south, west, north, east), and the aerial photo on them."""

    def __init__(self, box, cache):
        south, west, north, east = box
        to_map = Transformer.from_crs(4326, 3857, always_xy=True)
        self._to_geo = Transformer.from_crs(3857, 4326, always_xy=True)
        self.x0, self.y0 = to_map.transform(west, south)
        self.x1, self.y1 = to_map.transform(east, north)
        self.metres = CELL * np.cos(np.radians((south + north) / 2))
        self._photo_file = Path(cache) / f"photo_{south}_{west}_{north}_{east}_{CELL}.png"

    def lat_lon(self, p):
        lon, lat = self._to_geo.transform(self.x0 + (p[0] + 0.5) * CELL, self.y1 - (p[1] + 0.5) * CELL)
        return {"lat": round(lat, 7), "lon": round(lon, 7)}

    def photo(self):
        """The newest U.S. Department of Agriculture aerial photo (NAIP, public domain), on the same grid."""
        if not self._photo_file.exists():
            width, height = int((self.x1 - self.x0) / CELL), int((self.y1 - self.y0) / CELL)
            self._photo_file.parent.mkdir(parents=True, exist_ok=True)
            image = Image.new("RGB", (width, height))
            for left in range(0, width, PHOTO_TILE):
                for top in range(0, height, PHOTO_TILE):
                    w, h = min(PHOTO_TILE, width - left), min(PHOTO_TILE, height - top)
                    x, y = self.x0 + left * CELL, self.y1 - top * CELL
                    ask = {"bbox": f"{x},{y - h * CELL},{x + w * CELL},{y}", "bboxSR": 3857, "imageSR": 3857}
                    ask |= {"size": f"{w},{h}", "format": "png", "bandIds": "0,1,2", "f": "image"}
                    tile = Image.open(io.BytesIO(_get(PHOTOS + urllib.parse.urlencode(ask))))
                    image.paste(tile.convert("RGB"), (left, top))
            image.save(self._photo_file)
        return Image.open(self._photo_file)


class Survey(Sheet):
    """Adds the laser survey: brightness, ground height, top height."""

    def __init__(self, name, box, cache):
        super().__init__(box, cache)
        south, west, north, east = box
        saved = Path(cache) / f"{name}_{south}_{west}_{north}_{east}_{CELL}.npz"
        if not saved.exists():
            saved.parent.mkdir(parents=True, exist_ok=True)
            np.savez_compressed(saved, **self._download(HOST + name + "/"))
        grid = np.load(saved)
        self._bright, self._bright_n = grid["bright"], grid["bright_n"]
        empty = grid["ground_n"] == 0
        self.ground = grid["ground"][tuple(nd.distance_transform_edt(empty, return_distances=False, return_indices=True))]
        self.top = np.where(self._bright_n > 0, grid["top"], self.ground)

    def brightness(self, blur):
        """Averages over a blur, ignoring cells without a reading."""
        known = (self._bright_n > 0).astype(float)
        return nd.gaussian_filter(self._bright * known, blur) / np.maximum(nd.gaussian_filter(known, blur), 1e-3)

    def _download(self, url):
        bounds = json.loads(_get(url + "ept.json"))["bounds"]
        size = bounds[3] - bounds[0]

        def touches(key):
            depth, i, j, _ = key
            s = size / 2**depth
            x, y = bounds[0] + i * s, bounds[1] + j * s
            return x < self.x1 and x + s > self.x0 and y < self.y1 and y + s > self.y0

        nodes, todo = [], [(0, 0, 0, 0)]
        while todo:
            for text, points in json.loads(_get(url + "ept-hierarchy/%d-%d-%d-%d.json" % todo.pop())).items():
                key = tuple(map(int, text.split("-")))
                if touches(key) and points:
                    (todo if points == -1 else nodes).append(key)

        w, h = int((self.x1 - self.x0) / CELL), int((self.y1 - self.y0) / CELL)
        bright, bright_n, ground, ground_n = (np.zeros(w * h) for _ in range(4))
        top = np.full(w * h, -1e9)
        with ThreadPoolExecutor(8) as pool:
            for raw in pool.map(lambda k: _get(url + "ept-data/%d-%d-%d-%d.laz" % k), nodes):
                las = laspy.read(io.BytesIO(raw))
                x, y, z = np.asarray(las.x), np.asarray(las.y), np.asarray(las.z)
                kind = np.asarray(las.classification)
                ok = (x > self.x0) & (x < self.x1) & (y > self.y0) & (y < self.y1) & ~np.isin(kind, NOISE)
                col = np.minimum(((x - self.x0) / CELL).astype(int), w - 1)
                row = np.minimum(((self.y1 - y) / CELL).astype(int), h - 1)
                at = row * w + col
                single = ok & (np.asarray(las.number_of_returns) == 1)
                bright += np.bincount(at[single], np.asarray(las.intensity)[single], w * h)
                bright_n += np.bincount(at[single], minlength=w * h)
                low = ok & np.isin(kind, GROUND)
                ground += np.bincount(at[low], z[low], w * h)
                ground_n += np.bincount(at[low], minlength=w * h)
                np.maximum.at(top, at[ok], z[ok])
        shape = (h, w)
        return {
            "bright": (bright / np.maximum(bright_n, 1)).reshape(shape),
            "bright_n": bright_n.reshape(shape),
            "ground": (ground / np.maximum(ground_n, 1)).reshape(shape),
            "ground_n": ground_n.reshape(shape),
            "top": top.reshape(shape),
        }
