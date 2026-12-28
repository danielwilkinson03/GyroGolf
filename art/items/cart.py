"""Two-seat golf cart with a bag on the back. Front is +y (Godot -z)."""
import math

import bpy
import numpy as np
from mathutils import Matrix

import bake
import solid
from nodes import Surface, absf, atan2, frac, material, maxf, minf, mix, noise, placed, position, smooth, sqrt
from shapes import arc, box, finish, lathe, loft, reset, slab, tube
from stuff import DIRT, painted, plastic, rubber, steel

CREAM = (0.72, 0.70, 0.63)
TAN = (0.36, 0.235, 0.135)
AXLES = (820.0, -760.0)
TYRE = 232.0


def body_shape(p):
    x, y, z = p
    side = solid.outline([(1215, 350), (1225, 520), (1150, 660), (800, 880), (630, 925), (585, 900), (560, 330), (500, 262), (-240, 262), (-262, 330), (-268, 600), (-330, 640),
        (-740, 640), (-790, 470), (-1190, 455), (-1210, 330), (-1100, 250), (1100, 250)][::-1], 45)
    d = solid.polygon(y, z, side)
    half = 592 - 105 * np.clip((y - 650) / 570, 0, 1.2) ** 2 - 25 * np.clip((-y - 700) / 500, 0, 1) ** 2 - 40 * np.clip((z - 560) / 380, 0, 1) ** 1.5 * (y > 0)
    d = solid.rounded(d, np.abs(x) - half, 48)
    # Bonnet crease and scooped sides.
    d = solid.cut(d, np.maximum(np.maximum(np.hypot(np.abs(x) - 840, (z - 470) * 1.0) - 265, y + 215), -y - 720), 22)
    for a in AXLES:
        r = np.hypot(y - a, z - TYRE)
        lip = np.maximum(np.maximum(r - 312, np.abs(np.abs(x) - 560) - 42), 250 - z)
        d = solid.union(d, solid.rounded(lip, 280 - r, 10), 16)
        d = solid.cut(d, np.maximum(r - 284, 335 - np.abs(x)), 6)
    # Dashboard shelf, and the well where the bags stand.
    d = solid.cut(d, solid.rounded(solid.rounded(np.abs(x) - 470, np.abs(y - 640) - 38, 20), 885 - z, 12), 8)
    d = solid.cut(d, solid.rounded(solid.rounded(np.abs(x) - 440, np.abs(y + 1000) - 160, 30), 430 - z, 12), 10)
    return d


def body_look():
    x, y, z = position()
    paint = Surface(mix(CREAM, tuple(c * 0.94 for c in CREAM), noise(0.5, 4)), 0.16 + 0.05 * noise(0.2, 4))
    trim = plastic((0.05, 0.052, 0.055), 0.5)
    trim.height = 0.0002 * noise(0.003, 3)
    # Black sill, wheel wells, floor and dash.
    low = smooth(0.318, 0.314, z)
    floor = smooth(0.545, 0.541, y) * smooth(-0.255, -0.251, y) * smooth(0.60, 0.59, z)
    dash = smooth(0.622, 0.618, y) * smooth(0.50, 0.504, y) * smooth(0.30, 0.31, z)
    well = smooth(-0.755, -0.76, y) * smooth(0.445, 0.44, z) * smooth(0.45, 0.445, absf(x))
    arch = smooth(0.515, 0.505, absf(x)) * minf(1.0, sum((smooth(0.290, 0.287, sqrt((y - a / 1000) * (y - a / 1000) + (z - 0.232) * (z - 0.232))) for a in AXLES), 0.0))
    s = paint.under(trim, minf(low + floor + dash + well + arch, 1.0))
    # Panel gaps: bonnet lid and engine cover.
    lid = smooth(0.0050, 0.0030, absf(absf(x) - 0.40 + (y - 0.65) * 0.16)) * smooth(0.70, 0.705, y) * smooth(0.60, 0.61, z)
    lid = maxf(lid, smooth(0.0050, 0.0030, absf(y - 0.70)) * smooth(0.40, 0.398, absf(x)) * smooth(0.60, 0.61, z))
    cover = smooth(0.0050, 0.0030, absf(y + 0.44)) * smooth(0.33, 0.335, z)
    gap = maxf(lid, cover)
    s = s.under(Surface((0.05, 0.05, 0.05), 0.7, 0.0, -0.002), gap)
    # Grille in the nose.
    slot = smooth(0.23, 0.226, absf(x)) * smooth(0.045, 0.042, absf(z - 0.455)) * smooth(1.0, 1.01, y)
    s = s.under(trim.with_(height=-0.004 * smooth(0.15, 0.25, absf(frac(z / 0.022) - 0.5))), slot)
    stripe = smooth(0.011, 0.010, absf(z - 0.375)) * smooth(0.50, 0.51, absf(x))
    s = s.under(Surface((0.018, 0.075, 0.035), 0.2), stripe * (1 - minf(low + floor + dash + well + arch, 1.0)))
    mud = smooth(0.55, 0.25, z + 0.25 * noise(0.10, 6)) * 0.45
    return s.under(Surface(DIRT, 0.9), mud)


def tyre_look():
    x, y, z = position()
    r = sqrt(x * x + y * y)
    turn = atan2(y, x) / (2 * math.pi)
    blocks = maxf(smooth(0.42, 0.46, absf(frac(turn * 34 + absf(z) * 6) - 0.5)), smooth(0.004, 0.002, absf(absf(z) - 0.030)))
    tread = smooth(0.205, 0.210, r)
    s = rubber((0.05, 0.05, 0.052)).with_(height=-0.005 * blocks * tread)
    ribs = smooth(0.0012, 0.0006, absf(r - 0.170)) + smooth(0.0012, 0.0006, absf(r - 0.178))
    s.height = s.height + 0.001 * minf(ribs, 1.0)
    return s.under(Surface(DIRT, 0.95, 0.0, -0.002), noise(0.02, 6) * 0.45 * tread)


def seat_look():
    x, y, z = position()
    grain = noise(0.0022, 3)
    vinyl = Surface(mix(TAN, tuple(c * 0.8 for c in TAN), noise(0.10, 5)), 0.42 + 0.12 * grain, 0.0, 0.0002 * grain)
    seam = minf(absf(absf(x) - 0.265), absf(x))
    return vinyl.with_(height=vinyl.height - 0.006 * smooth(0.012, 0.0, seam) * smooth(0.0, 0.02, z), color=mix(vinyl.color, tuple(c * 0.4 for c in TAN), smooth(0.003, 0.0, seam)))


def bag(colour, x, heads):
    """A golf bag leaning back, with club heads showing."""
    cloth = material("bag", lambda: Surface(mix(colour, tuple(c * 0.75 for c in colour), noise(0.02, 4)), 0.8, 0.0, 0.0006 * noise(0.0022, 2)))
    trim = material("bag_trim", lambda: plastic((0.06, 0.06, 0.065), 0.55))
    metal = material("clubs", lambda: steel(0.22, 0.6))
    dark = material("covers", lambda: Surface(mix((0.05, 0.052, 0.06), (0.10, 0.10, 0.11), noise(0.01, 4)), 0.75, 0.0, 0.0005 * noise(0.003)))
    place = Matrix.Translation((x, -1.005, 0.44)) @ Matrix.Rotation(math.radians(4), 4, "X")
    parts = [lathe([(0, 0), (0.118, 0.0), (0.126, 0.01), (0.126, 0.07), (0.118, 0.08)], trim, sides=24, smooth=40),
        lathe([(0.117, 0.075), (0.112, 0.35), (0.117, 0.72), (0.128, 0.80)], cloth, sides=24),
        lathe([(0.128, 0.79), (0.136, 0.80), (0.136, 0.865), (0.128, 0.872), (0.118, 0.865), (0.116, 0.80), (0, 0.79)], trim, sides=24, smooth=40),
        box((0.17, 0.07, 0.34), cloth, 0.03, 3, at=(0, -0.115, 0.28)), box((0.15, 0.055, 0.20), cloth, 0.025, 3, at=(0, -0.112, 0.57)),
        box((0.045, 0.10, 0.24), cloth, 0.02, 3, at=(0.115, -0.02, 0.45)), box((0.045, 0.10, 0.24), cloth, 0.02, 3, at=(-0.115, -0.02, 0.45))]
    for i, (px, py, h, kind) in enumerate(heads):
        parts.append(tube([(px * 0.8, py * 0.8, 0.78), (px, py, h)], 0.0055, metal, sides=6))
        if kind == "cover":
            parts.append(lathe([(0.016, -0.12), (0.024, -0.03), (0.046, 0.0), (0.056, 0.035), (0.050, 0.075), (0.028, 0.098), (0, 0.104)], dark, sides=14, smooth=80, at=(px, py, h - 0.02), rot=(8, 6 * (-1) ** i, 0)))
        else:
            parts.append(slab([(0.0, -0.012), (0.012, -0.018), (0.070, 0.006), (0.078, 0.030), (0.062, 0.046), (0.004, 0.012)], 0.012, metal, 0.003, 1, at=(px, py, h), rot=(0, -12, 47 * i)))
    for ob in parts:
        ob.data.attributes["uv_scale"].data.foreach_set("value", [0.75] * len(ob.data.polygons))
        ob.data.transform(place)
    return parts


def build():
    reset()
    v, f = solid.mesh(body_shape, (-660, -1260, 200), (660, 1270, 970), 8.0)
    me = bpy.data.meshes.new("body")
    me.from_pydata(v.tolist(), [], f.tolist())
    fine = finish(me, material("body", body_look), "body", smooth=180, uv_scale=1.25)
    body = bake.simplify(fine, 5200, "body_low")
    bpy.data.objects.remove(fine)
    body.data.set_sharp_from_angle(angle=math.radians(180))

    black = material("black", lambda: painted((0.045, 0.047, 0.05), 0.35, 0.3), bevel=0.002)
    seat = material("seat", seat_look)
    shell = material("roof", lambda: Surface(mix(CREAM, (0.62, 0.60, 0.54), noise(0.4, 5)), 0.28 + 0.1 * noise(0.1, 5)))
    hard = material("hard", lambda: plastic((0.05, 0.052, 0.055), 0.45), bevel=0.002)
    lamp = material("lamp", lambda: Surface((0.74, 0.76, 0.78), 0.08, 0.35, 0.0006 * absf(frac(position()[0] / 0.012) - 0.5)))
    red = material("red", lambda: Surface((0.45, 0.02, 0.015), 0.12, 0.0, 0.0006 * absf(frac(position()[0] / 0.008) - 0.5)))
    chrome = material("chrome", lambda: steel(0.18, 0.62))
    tyre = material("tyre", tyre_look)

    parts = [body]
    parts.append(box((1.06, 0.50, 0.135), seat, 0.045, 4, at=(0, -0.005, 0.705), rot=(3, 0, 0)))
    parts.append(box((1.06, 0.115, 0.40), seat, 0.045, 4, at=(0, -0.315, 0.985), rot=(12, 0, 0)))
    parts.append(box((1.02, 0.46, 0.10), hard, 0.02, 2, at=(0, -0.02, 0.615)))
    parts.append(box((1.27, 1.72, 0.055), shell, 0.026, 4, at=(0, -0.13, 1.815), rot=(-1.2, 0, 0)))
    parts.append(box((1.05, 1.45, 0.022), shell, 0.010, 2, at=(0, -0.13, 1.848), rot=(-1.2, 0, 0)))
    side = []
    side.append(tube(arc([(0.50, 0.625, 0.86), (0.525, 0.50, 1.30), (0.53, 0.42, 1.79)], 0.2), 0.0145, black, sides=10))
    side.append(tube(arc([(0.52, -0.70, 0.62), (0.53, -0.68, 1.2), (0.53, -0.62, 1.79)], 0.2), 0.0145, black, sides=10))
    # Seat back bracket, hip rail, tail light, headlight.
    side.append(tube(arc([(0.40, -0.66, 0.80), (0.40, -0.42, 0.90), (0.40, -0.37, 1.10)], 0.08), 0.012, black, sides=8))
    side.append(tube(arc([(0.56, 0.16, 0.66), (0.575, 0.15, 0.83), (0.575, -0.24, 0.87), (0.55, -0.31, 0.80)], 0.07), 0.012, black, sides=8))
    side.append(box((0.10, 0.03, 0.055), red, 0.012, 3, at=(0.42, -1.200, 0.405)))
    head = lathe([(0.060, -0.03), (0.060, 0.0), (0.052, 0.018), (0.030, 0.030), (0.0, 0.034)], lamp, sides=24, smooth=60)
    facing = (Matrix.Translation((0.33, 1.207, 0.585)) @ Matrix.Rotation(math.radians(-78), 4, "X") @ Matrix.Scale(1.7, 4, (1, 0, 0)))
    head.data.transform(facing)
    side.append(head)
    bezel = tube([(0.064 * math.cos(a), 0.064 * math.sin(a), 0.0) for a in np.linspace(0, 2 * math.pi, 28, endpoint=False)], 0.0075, hard, sides=8, closed=True)
    bezel.data.transform(facing)
    side.append(bezel)
    # Steering wheel, column, pedals, floor mat, bumpers.
    tilt = Matrix.Translation((0.27 * -1, 0.36, 0.985)) @ Matrix.Rotation(math.radians(35), 4, "X")
    ring = tube([(0.165 * math.cos(a), 0.165 * math.sin(a), 0) for a in np.linspace(0, 2 * math.pi, 36, endpoint=False)], 0.0115, hard, sides=10, closed=True)
    hub = lathe([(0, -0.03), (0.034, -0.03), (0.040, -0.012), (0.030, 0.0), (0, 0.004)], hard, sides=18)
    spokes = [tube([(0, 0, -0.012), (0.155 * math.cos(a), 0.155 * math.sin(a), 0)], 0.008, hard, sides=6) for a in (0.2, math.pi - 0.2, -math.pi / 2)]
    column = tube([(0, 0, -0.02), (0, 0, -0.36)], 0.02, black, sides=12)
    for ob in (ring, hub, *spokes, column):
        ob.data.transform(tilt)
        parts.append(ob)
    parts.append(box((1.06, 0.72, 0.010), material("mat", lambda: rubber((0.055, 0.055, 0.057)).with_(height=0.0025 * smooth(0.2, 0.3, absf(frac(position()[0] / 0.03) - 0.5)))), 0.003, 1, at=(0, 0.14, 0.270)))
    for x in (-0.20, -0.34):
        parts.append(box((0.085, 0.015, 0.085), hard, 0.005, 2, at=(x, 0.475, 0.37), rot=(-30, 0, 0)))
    parts.append(tube(arc([(-0.44, 1.10, 0.36), (-0.40, 1.265, 0.36), (0.40, 1.265, 0.36), (0.44, 1.10, 0.36)], 0.1), 0.022, black, sides=12))
    parts.append(box((0.92, 0.06, 0.085), hard, 0.02, 3, at=(0, -1.215, 0.33)))
    # Rail that the bags lean on.
    parts.append(tube(arc([(-0.52, -0.69, 1.12), (-0.45, -0.87, 1.12), (0.45, -0.87, 1.12), (0.52, -0.69, 1.12)], 0.1), 0.011, black, sides=8))
    parts += bag((0.022, 0.06, 0.13), -0.17, [(-0.05, 0.05, 1.10, "cover"), (0.05, 0.055, 1.05, "cover"), (0.0, 0.0, 0.98, "iron"), (0.055, -0.02, 0.96, "iron"), (-0.06, -0.03, 0.97, "iron"), (0.0, -0.07, 0.93, "iron")])
    parts += bag((0.33, 0.03, 0.03), 0.17, [(-0.04, 0.05, 1.08, "cover"), (0.05, 0.03, 1.02, "cover"), (0.0, -0.01, 0.97, "iron"), (0.05, -0.05, 0.94, "iron"), (-0.06, -0.04, 0.95, "iron")])

    t = TYRE / 1000
    wheel = [lathe([(0.128, -0.078), (0.150, -0.096), (0.185, -0.100), (0.214, -0.090), (t - 0.004, -0.066), (t, -0.03), (t, 0.03), (t - 0.004, 0.066), (0.214, 0.090), (0.185, 0.100), (0.150, 0.096), (0.128, 0.078)], tyre, sides=40, smooth=50),
        lathe([(0.130, -0.075), (0.130, 0.075), (0.133, 0.088), (0.126, 0.086), (0.116, 0.050), (0.085, 0.044), (0.060, 0.062), (0.036, 0.066), (0.032, 0.082), (0, 0.084)], chrome, sides=32, smooth=35)]
    for i in range(5):
        a = 2 * math.pi * i / 5
        wheel.append(lathe([(0.0085, 0.05), (0.0085, 0.073), (0, 0.075)], chrome, sides=6, at=(0.048 * math.cos(a), 0.048 * math.sin(a), 0)))
        wheel.append(slab([(0.066, -0.010), (0.118, -0.018), (0.118, 0.018), (0.066, 0.010)], 0.016, chrome, 0.004, 1, at=(0, 0, 0.052), rot=(90, 0, math.degrees(a))))
    # Modelled at the front right, then repeated at the other three corners.
    corner = Matrix.Translation((0.485, AXLES[0] / 1000, t)) @ Matrix.Rotation(math.pi / 2, 4, "Y")
    for ob in wheel:
        ob.data.transform(corner)
    mirror = Matrix.Scale(-1, 4, (1, 0, 0))
    back = Matrix.Translation((0, (AXLES[1] - AXLES[0]) / 1000, 0))

    glass = bake.plain_material("cart_glass", (0.75, 0.82, 0.82), 0.05, 0.0, 0.07)
    pane = box((1.00, 0.006, 0.86), glass, 0, at=(0, 0.505, 1.335), rot=(11.5, 0, 0))
    pane.name = "glass"
    bake.item("golf_cart", parts, 1024, lods=(0.25, 0.1), copies=[(side, [mirror]), (wheel, [mirror, back, mirror @ back])], extra=[pane], ao_distance=0.5)
