"""Bark pictures from photo scans: python art/nature/bark.py"""
import numpy as np
from PIL import Image

from common import OUT, SRC, os

for name, asset in {"broad": "bark_brown_02", "conifer": "pine_bark", "palm": "palm_tree_bark"}.items():
    a = Image.open(f"{SRC}/{asset}/Diffuse.jpg").convert("RGB")
    n = Image.open(f"{SRC}/{asset}/nor_gl.jpg").convert("RGB")
    if a.height > a.width:
        a, n = (i.crop((0, 0, i.width, i.width)) for i in (a, n))
    for kind, img in (("albedo", a), ("normal", n)):
        img.resize((512, 512), Image.LANCZOS).save(f"{OUT}/bark_{name}_{kind}.jpg", quality=90)
