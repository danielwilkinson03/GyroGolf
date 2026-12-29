"""Heights for courses outside the United States from public laser surveys, for bake_course.gd to use in
place of the coarse satellite heights the importer finds there.

  python survey_ground.py <out.bin> s,w,n,e <epsg> <survey.tif> ...

- Scotland: epsg 27700, the 50 cm files under lidar/phase-*/dtm/27700/gridded in the open bucket
  srsp-open-data (Open Government Licence v3; phase 2 has a stricter licence, don't use it).
- Canada: epsg 3979, cut out of hrdem-mosaic-1m/*-dtm.tif in the open bucket canelevation-dem with rasterio
  (Open Government Licence - Canada). Cut at least 300 m past the box on every side.
Needs numpy, scipy, tifffile, imagecodecs, pillow and pyproj.
Writes four int32 (left, top, width, height in zoom 15 pixels) the heights as float32, and whose coarse heights fill the gaps."""
import io
import math
import sys
import urllib.request

import numpy as np
import tifffile
from PIL import Image
from pyproj import Transformer
from scipy import ndimage

WORLD = 256 * 2 ** 15


def coarse(x0, y0, width, height):
    sources = set()
    out = np.zeros((height, width), np.float32)
    for ty in range(y0 // 256, (y0 + height - 1) // 256 + 1):
        for tx in range(x0 // 256, (x0 + width - 1) // 256 + 1):
            answer = urllib.request.urlopen(f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/15/{tx}/{ty}.png", timeout=60)
            sources.update(s.strip().split("/")[0] for s in answer.headers.get("x-amz-meta-x-imagery-sources", "").split(",") if s.strip())
            rgb = np.asarray(Image.open(io.BytesIO(answer.read())).convert("RGB")).astype(np.float32)
            top, left = max(y0, ty * 256), max(x0, tx * 256)
            bottom, right = min(y0 + height, ty * 256 + 256), min(x0 + width, tx * 256 + 256)
            tile = rgb[..., 0] * 256 + rgb[..., 1] + rgb[..., 2] / 256 - 32768
            out[top - y0:bottom - y0, left - x0:right - x0] = tile[top - ty * 256:bottom - ty * 256, left - tx * 256:right - tx * 256]
    return ndimage.gaussian_filter(np.maximum(out, 0), 5), sources


def main(out, box, epsg, files):
    s, w, n, e = map(float, box.split(","))
    row = lambda lat: (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * WORLD
    x0, x1 = math.floor((w + 180) / 360 * WORLD), math.ceil((e + 180) / 360 * WORLD)
    y0, y1 = math.floor(row(n)), math.ceil(row(s))
    x, y = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
    lon = x / WORLD * 360 - 180
    lat = np.degrees(np.arctan(np.sinh(math.pi * (1 - 2 * y / WORLD))))
    grid_x, grid_y = Transformer.from_crs(4326, int(epsg), always_xy=True).transform(lon, lat)
    heights = np.full(x.shape, np.nan, np.float32)
    for name in files:
        with tifffile.TiffFile(name) as t:
            page = t.pages[0]
            cell = page.tags["ModelPixelScaleTag"].value[0]
            tie = page.tags["ModelTiepointTag"].value
            c, r = (grid_x - tie[3]) / cell - 0.5, (tie[4] - grid_y) / cell - 0.5
            inside = (c > -1) & (r > -1) & (c < page.imagewidth) & (r < page.imagelength)
            if not inside.any():
                continue
            c0, r0 = max(int(c[inside].min()) - 8, 0), max(int(r[inside].min()) - 8, 0)
            c1, r1 = int(c[inside].max()) + 9, int(r[inside].max()) + 9
            part = page.asarray()[r0:r1, c0:c1].astype(np.float32)
        part[(part < -50) | (part > 2000)] = np.nan
        known = np.isfinite(part)
        # Averaged over about the size of a game height cell, ignoring gaps in the survey.
        soft = ndimage.gaussian_filter(np.where(known, part, 0), 0.9 / cell) / np.maximum(ndimage.gaussian_filter(known.astype(np.float32), 0.9 / cell), 1e-3)
        soft[~known] = np.nan
        value = ndimage.map_coordinates(soft, [r[inside] - r0, c[inside] - c0], order=1, mode="nearest")
        old = heights[inside]
        heights[inside] = np.where(np.isfinite(old), old, value)
    print(f"{np.isfinite(heights).mean():.0%} covered, {np.nanmin(heights):.1f} to {np.nanmax(heights):.1f} m")
    # Where no survey reaches, the importer's own coarse heights, bent to meet the survey at its edge.
    rough, sources = coarse(x0, y0, x1 - x0, y1 - y0)
    gap = ~np.isfinite(heights)
    away, (near_r, near_c) = ndimage.distance_transform_edt(gap, return_indices=True)
    step = ndimage.gaussian_filter(np.where(gap, 0, heights - rough), 4) / np.maximum(ndimage.gaussian_filter((~gap).astype(float), 4), 1e-3)
    heights = np.where(gap, rough + step[near_r, near_c] * np.exp(-away / 60), heights)
    with open(out, "wb") as f:
        np.array([x0, y0, x1 - x0, y1 - y0], np.int32).tofile(f)
        heights.astype(np.float32).tofile(f)
        f.write(",".join(sorted(sources)).encode())


main(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:])
