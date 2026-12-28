"""Six clubs. Modelled as they sit on the ground at address for a right-handed player: toe +x,
face +y, up +z, with the shaft leaning to -x. `finish_club` then turns each one so the origin is
the butt of the grip and the shaft runs along +z (Godot +y) to the head."""
import math

import bpy
import numpy as np
from mathutils import Matrix, Vector

import bake
import solid
from nodes import (Surface, absf, atan2, floor, frac, material, maxf, minf, mix, noise, position, smooth, sqrt)
from shapes import finish, join, lathe, reset

GRIP = 0.27


# --- materials -------------------------------------------------------------------------------

def scuffs(amount=1.0):
    return smooth(0.62, 0.9, noise(0.012, 6, (6, 1, 1))) * amount


def steel(rough=0.2, tone=0.62):
    grain = noise(0.0016, 2, (25, 1, 1))
    return Surface(mix((tone * 0.93, tone * 0.93, tone * 0.95), (tone, tone, tone * 1.01), grain),
        rough + 0.05 * grain + 0.1 * scuffs(), 1.0)


def gloss(color, rough=0.12):
    return Surface(color, rough + 0.1 * scuffs(), 0.0)


def grooves(z, x, pitch, width, depth, left, right, bottom, top):
    """Straight score lines across the face, as a height."""
    line = smooth(width * 0.5, width * 0.25, absf(frac(z / pitch) - 0.5) * pitch)
    window = smooth(left, left + 0.0003, x) * smooth(right, right - 0.0003, x) * smooth(bottom, bottom + 0.0003, z) * smooth(top, top - 0.0003, z)
    return line * window


def grip_surface():
    x, y, z = position()
    turn = atan2(y, x) / (2 * math.pi)
    a = frac(turn * 12 + z / 0.0125)
    b = frac(turn * 12 - z / 0.0125)
    cross = maxf(smooth(0.12, 0.03, absf(a - 0.5)), smooth(0.12, 0.03, absf(b - 0.5)))
    plain = maxf(smooth(0.012, 0.010, z), smooth(0.006, 0.004, absf(z - GRIP * 0.52)))
    pattern = cross * (1 - plain)
    speckle = noise(0.0012, 2)
    s = Surface(mix((0.045, 0.046, 0.05), (0.075, 0.077, 0.082), speckle), 0.78 + 0.12 * speckle, 0.0, -0.0007 * pattern + 0.00008 * speckle)
    ring = smooth(0.0022, 0.0018, absf(z - GRIP * 0.52))
    return s.under(Surface((0.55, 0.57, 0.6), 0.5, 0.0, 0.0), ring)


def steel_shaft_surface():
    _, _, z = position()
    return Surface((0.66, 0.67, 0.69), 0.16 + 0.12 * noise(0.03, 5, (1, 1, 8)), 1.0)


def graphite_shaft_surface(accent):
    def build():
        _, _, z = position()
        base = Surface(mix((0.045, 0.047, 0.052), (0.06, 0.062, 0.068), noise(0.002, 2, (1, 1, 14))), 0.22, 0.1)
        band = smooth(0.0101, 0.0099, absf(z - 0.42)) + smooth(0.0021, 0.0019, absf(z - 0.445)) + smooth(0.0021, 0.0019, absf(z - 0.395))
        return base.under(Surface(accent, 0.25, 0.2), minf(band, 1.0))
    return build


# --- putting a club together -----------------------------------------------------------------

def shaft_direction(lie):
    a = math.radians(lie)
    return Vector((-math.cos(a), 0.0, math.sin(a)))


def finish_club(name, head, head_tris, step_head, axis_y, lie, length, hosel_top, tip_radius, shaft_surface, steps=0, grip_scale=1.0, ferrule=0.022):
    """`head` is the fine mesh; `hosel_top` is where the shaft enters, measured up the shaft from the ground."""
    ground = Vector((0.0, axis_y, 0.0))
    up = shaft_direction(lie)
    turn = Matrix((( -math.sin(math.radians(lie)), 0, -math.cos(math.radians(lie))), (0, 1, 0), (math.cos(math.radians(lie)), 0, -math.sin(math.radians(lie)))))
    to_butt = turn.to_4x4() @ Matrix.Translation(-(ground + up * length))
    head.data.transform(to_butt)

    end = length - hosel_top
    butt = 0.0076
    profile = []
    n = steps or 1
    for i in range(n + 1):
        z = GRIP - 0.01 + (end + 0.01 - (GRIP - 0.01)) * i / n
        r = butt + (tip_radius - butt) * i / n
        if steps and i:
            profile.append((profile[-1][0], z - 0.0008))
        profile.append((r, z))
    shaft = lathe(profile, material("shaft", shaft_surface), sides=20, smooth=60)
    parts = [shaft]
    g = grip_scale
    grip = lathe([(0, 0), (0.0035 * g, 0.0001), (0.0118 * g, 0.0006), (0.0142 * g, 0.003), (0.0143 * g, 0.006), (0.0136 * g, 0.014), (0.0128 * g, 0.06), (0.0119 * g, 0.12),
        (0.0110 * g, 0.18), (0.0099 * g, 0.24), (0.0092 * g, GRIP - 0.003), (0.0084 * g, GRIP - 0.0005), (0.0070, GRIP)], material("grip", grip_surface), sides=28, smooth=50)
    if ferrule:
        f = lathe([(tip_radius, end - ferrule), (tip_radius + 0.0009, end - ferrule + 0.001), (step_head * 0.985, end - 0.001), (step_head * 0.985, end + 0.002)],
            material("ferrule", lambda: _ferrule(end)), sides=24, smooth=60)
        parts.append(f)

    low = bake.simplify(head, head_tris, "low")
    # The head gets most of the picture; the long shaft and grip get their own strips.
    bake.unwrap(low, (0.0, 0.0, 1.0, 0.84), angle=50.0)
    bake.unroll(shaft, (0.004, 0.850, 0.992, 0.040))
    bake.unroll(grip, (0.004, 0.900, 0.992, 0.096))
    if ferrule:
        bake.unroll(parts[1], (0.004, 0.843, 0.10, 0.004))
    # Only the head is baked from a finer mesh, so bake the two groups apart and merge the pictures.
    handle = join([*parts, grip], "handle")
    size = 1024
    bake.bake(low, name + "_h", size, source=head, reach=0.0008, ao_distance=0.05)
    bake.bake(handle, name + "_s", size, ao_distance=0.03)
    pictures = []
    for label in ("albedo", "normal", "orm"):
        a, b = (np.asarray(bake.Image.open(bake.WORK / f"{name}{k}_{label}.jpg"), np.float32) / 255 for k in ("_h", "_s"))
        a = a.copy()
        cut = int(len(a) * 0.158)
        a[:cut] = b[:cut]
        pictures.append(a)
    bpy.data.objects.remove(head)
    club = join([low, handle], name)
    bake.use(club, bake.atlas_material(name, *pictures))
    n = bake.triangles(club)
    bake.export(name, [club, bake.simplify(club, 2200, "a"), bake.simplify(club, 500, "b")])


def _ferrule(end):
    _, _, z = position()
    rings = smooth(0.0006, 0.0004, absf(z - (end - 0.004))) + smooth(0.0006, 0.0004, absf(z - (end - 0.007)))
    return Surface((0.05, 0.05, 0.055), 0.2, 0.0).under(Surface((0.6, 0.6, 0.62), 0.25, 1.0), minf(rings, 1.0))


def head_mesh(shape, low, high, step, surface):
    v, f = solid.mesh(shape, low, high, step)
    me = bpy.data.meshes.new("head")
    me.from_pydata(v.tolist(), [], f.tolist())
    return finish(me, material("head", surface), "head", smooth=180)


# --- woods -----------------------------------------------------------------------------------

def wood_shape(w):
    """w: half width, depth, face height, crown height and loft of the head, in mm and degrees."""
    W, D, H, tail, loft = w["half"], w["depth"], w["height"], w["tail"], math.radians(w["loft"])
    step = w["step"]

    def body(p):
        x, y, z = p
        s = np.clip(-y / D, -0.3, 1.05)
        back = np.clip((s - 0.30) / 0.70, 0, 1.2)
        width = W * np.maximum(1 - back ** 2.5, 0.0006) ** (1 / 2.2) * (1 - 0.10 * np.clip((0.30 - s) / 0.30, 0, 2) ** 2)
        top = H * (1.0 + 0.05 * np.sin(np.clip(s / 0.4, 0, 1) * math.pi)) - (H - tail) * np.clip((s - 0.12) / 0.88, 0, 1.2) ** 1.7
        bottom = w["tail_low"] * np.clip((s - 0.15) / 0.85, 0, 1.2) ** 1.8
        mid = bottom + (top - bottom) * 0.42
        cx = x - 3.0 * s
        # The heel side is a little lower than the toe, as on a real pear-shaped head.
        lean = z + 0.05 * cx * (1 - s * 0.5)
        half = np.where(lean > mid, top - mid, mid - bottom)
        power = 2.35
        ring = (np.abs(cx / width) ** power + np.abs((lean - mid) / np.maximum(half, 1)) ** power) ** (1 / power)
        d = solid.even((ring - 1) * 20, step)
        face = (y + 4) * math.cos(loft) + (z - H / 2) * math.sin(loft) - 4 + (x * x + (z - H * 0.5) ** 2) / (2 * w["bulge"])
        return solid.rounded(d, face, 2.2), face

    up = np.array(shaft_direction(w["lie"]))
    # The shaft line meets the ground at x = 0 of the club, so the head sits out from it.
    offset = w["offset"]

    def shape(p):
        x, y, z = p
        q = (x - offset, y, z)
        d, _ = body(q)
        d = np.maximum(d, -y - D)
        start = w["height"] * 0.42
        return solid.union(d, solid.finger(p, (0, w["axis_y"], 0) + up * start, up, w["hosel"] - start, w["neck"]), 10)
    return shape


def wood_surface(w):
    offset, loft = w["offset"] / 1000, math.radians(w["loft"])
    H, D, W = w["height"] / 1000, w["depth"] / 1000, w["half"] / 1000

    def build():
        x, y, z = position()
        hx = x - offset
        face_d = (y + 0.004) * math.cos(loft) + (z - H / 2) * math.sin(loft) - 0.004 + (hx * hx + (z - H / 2) * (z - H / 2)) / (2 * w["bulge"] / 1000)
        s = minf(maxf(-y / D, 0.0), 1.0)
        top_line = H * 0.60 - (H * 0.60 - w["tail"] / 1000 * 0.86) * s - hx * 0.05
        # Woven carbon crown under clear coat.
        u, v = hx / 0.0017, y / 0.0017
        weave = smooth(0.4, 0.6, frac((floor(u) + floor(v)) * 0.5) * 2)
        carbon = Surface(mix((0.045, 0.046, 0.05), (0.066, 0.068, 0.074), weave), 0.13 + 0.06 * noise(0.03, 4), 0.25)
        paint = gloss(w["paint"], 0.14)
        front_band = smooth(-0.020, -0.0196, y)
        crown = carbon.under(paint, front_band)
        crown = crown.under(Surface((0.72, 0.73, 0.74), 0.3), smooth(0.0006, 0.0004, absf(y + 0.0200)))
        # Sighting mark at the middle of the leading edge.
        tick = smooth(0.0007, 0.0005, absf(hx)) * smooth(-0.0155, -0.0152, y) * smooth(-0.0075, -0.0078, y)
        crown = crown.under(Surface((0.78, 0.78, 0.78), 0.3), tick)
        sole = Surface((0.09, 0.092, 0.1), 0.33 + 0.12 * noise(0.004, 4, (14, 1, 1)), 0.8)
        stripe = smooth(0.0032, 0.0030, absf(absf(hx) - W * 0.42 + (y + D * 0.5) * 0.25)) * smooth(-0.022, -0.0225, y) * smooth(-D * 0.86, -D * 0.85, y)
        sole = sole.under(gloss(w["accent"], 0.2), stripe)
        r = sqrt(hx * hx + (y + D * 0.80) * (y + D * 0.80))
        weight = steel(0.24, 0.55)
        slot = smooth(0.0011, 0.0009, minf(absf(hx), absf(y + D * 0.80))) * smooth(0.0045, 0.0043, r)
        weight.height = -0.0012 * slot - 0.0006 * smooth(0.0006, 0.0003, absf(r - 0.0074))
        sole = sole.under(weight, smooth(0.0078, 0.0076, r))
        sole = sole.under(steel(0.35, 0.5), scuffs(0.8) * smooth(0.010, 0.003, z))
        out = sole.under(crown, smooth(-0.0002, 0.0002, z - top_line))
        out = out.under(Surface((0.05, 0.05, 0.055), 0.25, 0.3), smooth(0.0010, 0.0008, absf(z - top_line)) * (1 - front_band))
        # Face: brushed titanium with score lines that leave the middle clear.
        lines = grooves(z, absf(hx), 0.0048, 0.0011, 1, 0.0135, W * 0.70, H * 0.14, H * 0.84)
        face = steel(0.30, 0.42)
        face.height = -0.0003 * lines
        face = face.under(Surface((0.06, 0.06, 0.065), 0.5, 0.4, -0.0003), lines)
        ring = sqrt(hx * hx + (z - H * 0.5) * (z - H * 0.5))
        face = face.under(Surface((0.3, 0.3, 0.31), 0.48, 0.9), smooth(0.0115, 0.0112, ring) * smooth(0.0006, 0.0004, absf(frac(ring / 0.0022) - 0.5) * 0.0022))
        return out.under(face, smooth(-0.0016, -0.0013, face_d) * smooth(H * 0.02, H * 0.05, z))
    return build


def wood(name, **w):
    w = dict(axis_y=-9.0, neck=6.6, step=0.6, bulge=300.0) | w
    reset()
    W, D, H = w["half"], w["depth"], w["height"]
    head = head_mesh(wood_shape(w), (-60, -D - 8, -4), (w["offset"] + W + 12, 14, max(H * 1.15, w["hosel"] + 4)), w["step"], wood_surface(w))
    finish_club(name, head, 5000, w["neck"] / 1000, w["axis_y"] / 1000, w["lie"], w["length"], w["hosel"] / 1000, 0.0044, graphite_shaft_surface(w["accent"]))


# --- irons -----------------------------------------------------------------------------------

def iron_shape(k):
    loft = math.radians(k["loft"])
    up = np.array(shaft_direction(k["lie"]))
    blade = solid.outline(k["outline"], 9.0)

    def shape(p):
        x, y, z = p
        # u runs out from the face, v up the face from the leading edge.
        u = y * math.cos(loft) + z * math.sin(loft)
        v = -y * math.sin(loft) + z * math.cos(loft)
        flat = solid.polygon(x, v, blade)
        thick = k["sole"] + (k["topline"] - k["sole"]) * np.clip(v / 46, 0, 1) ** k["taper"]
        d = solid.rounded(solid.rounded(flat, u, 0.9), -u - thick, 2.2)
        if k["cavity"]:
            hollow = np.maximum(flat + 5.0, 15.0 - v)
            pocket = solid.rounded(hollow, u + 3.2, 1.5)
            d = solid.cut(d, pocket, 1.6)
        else:
            # A step across the back keeps the weight low, as on a forged wedge.
            upper = np.maximum(19 + 0.10 * x - v, u + 7.5)
            d = solid.cut(d, np.maximum(upper, -u - 40), 3.0)
        # Curve the sole from front to back and heel to toe so it glides.
        sole = 120 - np.sqrt((z - 120) ** 2 + (y + k["sole"] * 0.45) ** 2 * 3.0 + ((x - 38) * 0.42) ** 2)
        d = solid.both(d, -(sole), 2.5)
        neck = solid.finger(p, (0, k["axis_y"], 0) + up * 13, up, k["hosel"] - 13, k["neck"])
        return solid.union(d, neck, 9)
    return shape


def iron_surface(k):
    loft = math.radians(k["loft"])

    def build():
        x, y, z = position()
        u = y * math.cos(loft) + z * math.sin(loft)
        v = z * math.cos(loft) - y * math.sin(loft)
        body = k["body"]()
        # Milled face between the score-line ends.
        lines = grooves(v, x, 0.0036, 0.0010, 1, k["lines"][0], k["lines"][1], 0.0045, k["lines"][2])
        on_face = smooth(-0.0009, -0.0006, u) * smooth(0.012, 0.014, x)
        area = on_face * smooth(k["lines"][0] - 0.002, k["lines"][0] - 0.0016, x) * smooth(k["lines"][1] + 0.002, k["lines"][1] + 0.0016, x)
        milled = Surface((0.47, 0.47, 0.48), 0.42 + 0.08 * noise(0.0012, 2), 1.0, 0.00002 * absf(frac(v / 0.0005) - 0.5))
        wear = smooth(0.016, 0.004, sqrt((x - 0.041) * (x - 0.041) + (v - 0.018) * (v - 0.018))) * noise(0.004, 4)
        milled = milled.under(Surface((0.58, 0.58, 0.58), 0.3, 1.0), wear)
        out = body.under(milled, area)
        out = out.under(Surface((0.10, 0.10, 0.105), 0.6, 0.6, -0.0004), lines * on_face)
        if k["cavity"]:
            floor_ = smooth(-0.0046, -0.0042, u) * smooth(-0.0022, -0.0026, u)
            badge = Surface((0.05, 0.052, 0.058), 0.4, 0.2, 0.0)
            out = out.under(badge, floor_)
            bar = smooth(0.0011, 0.0009, absf(v - 0.024 - (x - 0.04) * 0.12)) * smooth(0.022, 0.0225, x) * smooth(0.060, 0.0595, x)
            out = out.under(gloss(k["accent"], 0.25), bar * floor_)
        dirt = smooth(0.55, 0.95, noise(0.02, 6)) * smooth(0.012, 0.002, z) * 0.35
        return out.under(Surface((0.13, 0.10, 0.06), 0.85, 0.0), dirt)
    return build


def iron(name, **k):
    k = dict(axis_y=-4.0, neck=6.7) | k
    reset()
    xs = [p[0] for p in k["outline"]]
    head = head_mesh(iron_shape(k), (-46, -62, -5), (max(xs) + 6, 12, max(k["hosel"] + 4, 62)), 0.45, iron_surface(k))
    finish_club(name, head, 4500, k["neck"] / 1000, k["axis_y"] / 1000, k["lie"], k["length"], k["hosel"] / 1000, 0.0047, steel_shaft_surface, steps=14)


# --- putter ----------------------------------------------------------------------------------

PUTTER = dict(lie=71.0, length=0.86, axis_y=-14.0)


def putter_shape(p):
    x, y, z = p
    hx = x - 28.0
    # The middle of the face is 3 cm from the shaft, as the golfer's putting stroke expects.
    # Half-moon seen from above, with two windows either side of the sighting line.
    back = np.hypot(hx * 0.98, (y + 16) * 0.90) - 50.0
    plan = solid.rounded(back, y - 0.0, 3.0)
    plan = solid.rounded(plan, np.abs(hx) - 50, 6.0)
    top = z - (25.5 - 7.5 * np.clip((-y - 14) / 50, 0, 1) ** 1.3)
    d = solid.rounded(solid.rounded(plan, top, 1.6), 1.2 - z + 0.0022 * (hx ** 2) * 0.5, 3.0)
    window = solid.rounded(solid.rounded(back + 8.0, y + 21.0, 4.0), 9.5 - np.abs(hx), 3.0)
    d = solid.cut(d, window, 1.2)
    d = solid.cut(d, np.maximum(np.maximum(np.abs(hx) - 9.5, np.abs(y + 38) - 21), 12 - z), 0.8)
    up = np.array(shaft_direction(PUTTER["lie"]))
    neck = solid.finger(p, (0, PUTTER["axis_y"], 0) + up * 14, up, 32, 6.2)
    return solid.union(d, neck, 4)


def putter_surface():
    x, y, z = position()
    hx = x - 0.028
    body = Surface(mix((0.055, 0.057, 0.062), (0.075, 0.077, 0.082), noise(0.0015, 3)), 0.42 + 0.1 * noise(0.01, 4), 0.7)
    body = body.under(steel(0.25, 0.55), smooth(0.020, 0.0205, z) * smooth(-0.0125, -0.0122, y) * smooth(0.055, 0.0545, absf(hx)))
    line = smooth(0.0011, 0.0009, absf(hx)) + smooth(0.0007, 0.0005, absf(absf(hx) - 0.0065))
    line = minf(line, 1.0) * smooth(-0.0175, -0.018, y) * smooth(-0.0655, -0.065, y) * smooth(0.0095, 0.010, z)
    body = body.under(Surface((0.78, 0.78, 0.76), 0.45), line)
    insert = smooth(-0.0009, -0.0006, y) * smooth(0.036, 0.0357, absf(hx)) * smooth(0.0035, 0.0038, z) * smooth(0.0225, 0.0222, z)
    dots = frac(hx / 0.003) - 0.5, frac(z / 0.003) - 0.5
    dimple = smooth(0.32, 0.2, sqrt(dots[0] * dots[0] + dots[1] * dots[1]))
    face = Surface(mix((0.50, 0.51, 0.52), (0.35, 0.36, 0.37), dimple), 0.34, 1.0, -0.0002 * dimple)
    return body.under(face, insert)


def putter():
    reset()
    head = head_mesh(putter_shape, (-30, -76, -3), (86, 5, 50), 0.5, putter_surface)
    finish_club("club_putter", head, 4500, 0.0062, PUTTER["axis_y"] / 1000, PUTTER["lie"], PUTTER["length"], 0.046, 0.0046, steel_shaft_surface, steps=0, grip_scale=1.18)


RED = (0.55, 0.05, 0.035)
NIGHT = (0.02, 0.022, 0.028)


# Lengths and lies match the golfer's swings, so the sole meets the turf: woods share the driver's
# swing, the hybrid the iron's.

def driver():
    wood("club_driver", half=59, depth=112, height=58, tail=30, tail_low=17, loft=10.5, lie=58.0, length=1.14, offset=41.0, hosel=78,
        paint=NIGHT, accent=RED)


def fairway_wood():
    wood("club_wood", half=51, depth=86, height=38, tail=21, tail_low=9, loft=15, lie=58.0, length=1.14, offset=35.0, hosel=72, step=0.5,
        paint=NIGHT, accent=RED)


def hybrid():
    wood("club_hybrid", half=47, depth=60, height=35, tail=21, tail_low=7, loft=22, lie=62.0, length=0.94, offset=32.0, hosel=70, step=0.45,
        paint=NIGHT, accent=RED)


def seven_iron():
    iron("club_iron", loft=33, lie=62.0, length=0.94, hosel=66, sole=17, topline=5.0, taper=0.8, cavity=True, lines=(0.020, 0.064, 0.036),
        accent=RED, body=lambda: steel(0.2, 0.62),
        outline=[(-9, 3), (18, 0), (60, 0.5), (80, 7), (84, 34), (74, 52), (60, 51), (8, 27), (-9, 17)])


def wedge():
    iron("club_wedge", loft=56, lie=64.0, length=0.90, hosel=66, sole=20, topline=5.5, taper=0.7, cavity=False, lines=(0.019, 0.066, 0.044),
        accent=RED, body=lambda: steel(0.33, 0.52),
        outline=[(-9, 3), (18, 0), (60, 0.5), (82, 8), (88, 40), (76, 60), (60, 57), (8, 29), (-9, 17)])


def build():
    for make in (driver, fairway_wood, hybrid, seven_iron, wedge, putter):
        make()
