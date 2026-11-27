#!/usr/bin/env python3
"""One-off: turn downloaded ambientCG CC0 sets (1K JPG) into the textures the Godot renderer uses.
Usage: python3 tools/prepare-textures.py <dir with unzipped ambientCG folders> <out dir>
Outputs <name>_albedo.jpg, <name>_normal.jpg (OpenGL convention), <name>_rough.jpg, and leaf-cluster
atlases with alpha (leaves_broad.png, leaves_conifer.png)."""
import sys, os, random
from PIL import Image

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
SETS = {'fairway': 'Grass005', 'rough': 'Grass004', 'forest': 'Ground037', 'sand': 'Ground054', 'bark': 'Bark012'}
for name, aid in SETS.items():
    d = os.path.join(src, aid)
    for kind, suffix in (('albedo', 'Color'), ('normal', 'NormalGL'), ('rough', 'Roughness')):
        im = Image.open(os.path.join(d, f'{aid}_1K-JPG_{suffix}.jpg')).convert('RGB' if kind != 'rough' else 'L')
        im.save(os.path.join(out, f'{name}_{kind}.jpg'), quality=88)

def leaves(aid, cells, size, count, scale, seed, name):
    """Scatter leaves cut from an ambientCG leaf set into one alpha-tested cluster card."""
    d = os.path.join(src, aid)
    col = Image.open(os.path.join(d, f'{aid}_1K-JPG_Color.jpg')).convert('RGB')
    op = Image.open(os.path.join(d, f'{aid}_1K-JPG_Opacity.jpg')).convert('L')
    rgba = col.copy(); rgba.putalpha(op)
    W, H = rgba.size
    sprites = [rgba.crop((int(x0 * W), int(y0 * H), int(x1 * W), int(y1 * H))) for (x0, y0, x1, y1) in cells]
    canvas = Image.new('RGBA', (size, size), (60, 80, 40, 0))
    rnd = random.Random(seed)
    for i in range(count):
        s = rnd.choice(sprites)
        k = scale * (0.6 + rnd.random() * 0.6)
        sp = s.resize((max(4, int(s.width * k)), max(4, int(s.height * k))), Image.LANCZOS).rotate(rnd.uniform(0, 360), expand=True, resample=Image.BICUBIC)
        # Denser toward the middle so the card reads as a clump, not a square.
        r = (rnd.random() ** 0.7) * size * 0.42
        import math
        a = rnd.uniform(0, 2 * math.pi)
        x = int(size / 2 + math.cos(a) * r - sp.width / 2); y = int(size / 2 + math.sin(a) * r - sp.height / 2)
        # Slight brightness variation per leaf.
        f = 0.75 + rnd.random() * 0.4
        sp = Image.merge('RGBA', [c.point(lambda v: min(255, int(v * f))) if i < 3 else c for i, c in enumerate(sp.split())])
        canvas.alpha_composite(sp, (x, y))
    canvas.save(os.path.join(out, name))

# LeafSet024: 3x3 grid of broad leaves. LeafSet019: three conifer twigs stacked vertically.
grid = [(c / 3 + 0.02, r / 3 + 0.02, (c + 1) / 3 - 0.02, (r + 1) / 3 - 0.02) for r in range(3) for c in range(3)]
leaves('LeafSet024', grid, 512, 260, 0.15, 1, 'leaves_broad.png')
twigs = [(0.05, 0.02, 0.95, 0.33), (0.05, 0.33, 0.95, 0.66), (0.05, 0.66, 0.95, 0.98)]
leaves('LeafSet019', twigs, 512, 48, 0.26, 2, 'leaves_conifer.png')
print('ok')
