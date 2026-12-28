"""Everyday materials shared by the course items."""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from nodes import Surface, edges, grey, mix, noise, placed, smooth, texture, tint

DIRT = (0.115, 0.085, 0.05)


def grounded(s, height=0.12, amount=0.6):
    """Splashed soil and grass stain near the ground."""
    _, _, z = placed()
    mask = smooth(height, 0.0, z + (noise(0.03, 5) - 0.5) * height * 0.8) * amount
    return s.under(Surface(mix(DIRT, (0.09, 0.11, 0.04), noise(0.05)), 0.9, 0.0, s.height), mask)


def painted(color, rough=0.38, wear=0.6, under=(0.30, 0.29, 0.28), metal=0.9, radius=0.003):
    """Paint over metal: slightly uneven, faded in places, chipped along the edges."""
    mottled = mix(color, tuple(min(c * 1.25 + 0.02, 0.8) for c in color), noise(0.09, 5))
    s = Surface(mottled, rough + 0.14 * noise(0.03, 5), 0.0, 0.00006 * noise(0.002, 2))
    chips = smooth(0.35, 0.6, edges(radius) * noise(0.006, 5)) * wear
    return s.under(Surface(under, 0.55, metal, -0.0001), chips)


def cast_iron(color=(0.05, 0.052, 0.055)):
    return painted(color, 0.5, 0.5, (0.22, 0.13, 0.08), 0.3).with_(height=0.0002 * noise(0.0025, 3))


def steel(rough=0.3, tone=0.55):
    return Surface((tone, tone, tone * 1.02), rough + 0.12 * noise(0.02, 5), 1.0)


def plastic(color, rough=0.45):
    return Surface(mix(color, tuple(c * 0.85 for c in color), noise(0.05, 4)), rough + 0.1 * noise(0.01, 4), 0.0, 0.00004 * noise(0.0015, 2))


def rubber(color=(0.05, 0.05, 0.052)):
    return Surface(mix(color, tuple(c * 1.7 for c in color), noise(0.03, 5)), 0.82, 0.0, 0.0001 * noise(0.002, 2))


def oak(color=(1.0, 0.92, 0.85), size=0.6, along="x", rough=0.5):
    """Oiled hardwood. The photographed grain runs across the picture, hence the swap."""
    grain = texture("oak_veneer_01", "Diffuse", size, {"x": "y", "y": "x", "z": "z"}[along])
    g = grey(grain)
    streak = noise(0.02, 5, {"x": (12, 1, 1), "y": (1, 12, 1), "z": (1, 1, 12)}[along])
    aged = mix(tint(grain, color), (0.30, 0.28, 0.25), smooth(0.55, 1.0, streak) * 0.5)
    return Surface(aged, rough + 0.2 * streak, 0.0, 0.0006 * g + 0.0002 * streak)


def timber(color=(1.0, 1.0, 1.0), size=1.0, along="x"):
    """Grey, cracked outdoor timber."""
    side = {"x": "y", "y": "x", "z": "z"}[along]
    photo = texture("rough_wood", "Diffuse", size, side)
    return Surface(tint(photo, color), texture("rough_wood", "Rough", size, side), 0.0, 0.004 * grey(texture("rough_wood", "Displacement", size, side)))


def lettering(text, name, width=512, height=512, size=300):
    """White text on black, for `nodes.stencil`."""
    from bake import WORK
    WORK.mkdir(parents=True, exist_ok=True)
    img = Image.new("L", (width, height), 0)
    # Pillow's built-in typeface (Aileron, CC0).
    ImageDraw.Draw(img).text((width / 2, height / 2), text, 255, ImageFont.load_default(size), anchor="mm", stroke_width=max(size // 60, 1))
    path = Path(WORK / f"{name}.png")
    img.save(path)
    return path
