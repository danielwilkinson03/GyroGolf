"""Flagstick, cup, tee marker, out-of-bounds stake and distance posts."""
import math

import bpy
import numpy as np

import bake
from nodes import Surface, absf, frac, material, maxf, minf, mix, noise, position, sin, smooth, stencil
from shapes import join, lathe, part, reset
from stuff import DIRT, grounded, lettering, painted, plastic, steel

POLE_TOP = 2.13
FLAG = (0.50, 0.36)


def pole_look():
    _, _, z = position()
    white = Surface(mix((0.76, 0.76, 0.74), (0.66, 0.66, 0.62), noise(0.08, 5, (1, 1, 4))), 0.32 + 0.15 * noise(0.02, 5), 0.0)
    red = Surface((0.55, 0.04, 0.03), 0.35)
    # Broad bands low down help judge how far the ball is from the hole.
    bands = smooth(0.4995, 0.5005, z) * smooth(0.8005, 0.7995, z) + smooth(1.0995, 1.1005, z) * smooth(1.4005, 1.3995, z)
    s = white.under(red, bands)
    metal = steel(0.3, 0.6)
    return s.under(metal, maxf(smooth(0.036, 0.0355, z), smooth(POLE_TOP - 0.03, POLE_TOP - 0.0295, z)))


def flagstick():
    reset()
    m = material("pole", pole_look)

    def pole(sides, fat):
        r = 1.0 * fat
        profile = [(0.0, -0.10), (0.0085, -0.10), (0.0095, -0.092), (0.0095, 0.030), (0.0080 * r, 0.036), (0.0066 * r, 1.0), (0.0060 * r, POLE_TOP - 0.030), (0.0068 * r, POLE_TOP - 0.029),
            (0.0068 * r, POLE_TOP - 0.008), (0.0045 * r, POLE_TOP - 0.001), (0.0, POLE_TOP)]
        ob = lathe(profile, m, sides=sides, smooth=50)
        bake.unroll(ob, (0.0, 0.005, 1.0, 0.99))
        return ob
    # The far pole is a little thicker, or it breaks up into dots from the fairway.
    lods = [pole(16, 1.0), pole(8, 1.05), pole(5, 1.7)]
    done = bake.bake(lods[0], "flagstick", 512, ao_distance=0.05)
    for ob in lods:
        bake.use(ob, done)

    nx, nz = 20, 12
    x0, top = 0.0075, POLE_TOP - 0.032
    verts = [(x0 + FLAG[0] * i / nx, 0.0, top - FLAG[1] * j / nz) for j in range(nz + 1) for i in range(nx + 1)]
    faces = [(j * (nx + 1) + i, (j + 1) * (nx + 1) + i, (j + 1) * (nx + 1) + i + 1, j * (nx + 1) + i + 1) for j in range(nz) for i in range(nx)]
    flag = part(verts, faces, material("cloth", cloth_look), name="flag")
    uv = flag.data.uv_layers.new(name="UVMap")
    for loop in flag.data.loops:
        v = flag.data.vertices[loop.vertex_index].co
        uv.data[loop.index].uv = ((v.x - x0) / FLAG[0], 1 - (top - v.z) / FLAG[1])
    cloth = bake.bake(flag, "flag", 512)
    cloth.use_backface_culling = False
    bake.use(flag, cloth)
    bake.export("flagstick", lods, [flag])


def cloth_look():
    x, _, z = position()
    u, v = (x - 0.0075) / FLAG[0], (POLE_TOP - 0.032 - z) / FLAG[1]
    weave = 0.5 + 0.25 * sin(x * 2 * math.pi / 0.0022) + 0.25 * sin(z * 2 * math.pi / 0.0022)
    creases = noise(0.10, 4, (1, 1, 2))
    red = mix((0.60, 0.035, 0.03), (0.46, 0.025, 0.025), creases)
    s = Surface(red, 0.78, 0.0, 0.00006 * weave + 0.0025 * creases)
    # Doubled hem with stitching, and a sleeve against the pole.
    side = minf(minf(v * FLAG[1], (1 - v) * FLAG[1]), (1 - u) * FLAG[0])
    hem = minf(side - 0.012, x - 0.0075 - 0.035)
    dash = maxf(frac(x / 0.005), frac(z / 0.005))
    s.height = s.height + 0.0006 * smooth(0.0006, -0.0006, hem)
    thread = smooth(0.0007, 0.0004, absf(hem + 0.0018)) * smooth(0.60, 0.66, dash)
    return s.under(Surface((0.72, 0.30, 0.28), 0.7, 0.0, 0.0008), thread)


def cup():
    reset()

    def look():
        _, _, z = position()
        paint = Surface(mix((0.74, 0.74, 0.71), (0.60, 0.59, 0.54), noise(0.008, 6)), 0.75, 0.0, 0.0006 * noise(0.004, 5))
        paint = paint.under(Surface(DIRT, 0.95, 0.0, 0.0), smooth(0.80, 0.95, noise(0.006, 6)))
        liner = plastic((0.74, 0.74, 0.72), 0.3)
        scuff = smooth(0.75, 0.95, noise(0.02, 6, (1, 1, 0.25))) * 0.4
        liner = liner.under(Surface((0.35, 0.33, 0.28), 0.6), scuff)
        return paint.under(liner, smooth(-0.0248, -0.0252, z))
    # Runs from the rim down the inside, so the surface faces the player looking in.
    full = lathe([(0.0540, 0.0), (0.0540, -0.0250), (0.0528, -0.0250), (0.0522, -0.0262), (0.0520, -0.1180), (0.0500, -0.1210), (0.0170, -0.1210), (0.0150, -0.1130),
        (0.0112, -0.1130), (0.0110, -0.1350), (0.0, -0.1350)], material("cup", look), sides=48, smooth=40)
    bake.unwrap(full)
    done = bake.bake(full, "cup", 512, ao_distance=0.12)
    bake.use(full, done)
    bake.export("cup", [full, bake.simplify(full, 380, "a"), bake.simplify(full, 130, "b")])


def tee_marker():
    reset()

    def look():
        paint = Surface(mix((0.78, 0.78, 0.78), (0.70, 0.70, 0.70), noise(0.04, 5)), 0.24 + 0.16 * noise(0.012, 5), 0.0, 0.00003 * noise(0.002, 2))
        nicks = smooth(0.87, 0.95, noise(0.007, 6))
        return grounded(paint.under(Surface((0.45, 0.43, 0.40), 0.6, 0.0, -0.0002), nicks), 0.018, 0.5)
    r = 0.062
    dome = [(r * 0.90, 0.014), (r * 0.98, 0.019), (r, 0.030)] + [(r * math.cos(a), 0.034 + r * 0.92 * math.sin(a)) for a in np.linspace(0.05, math.pi / 2, 12)[:-1]] + [(0, 0.034 + r * 0.92)]
    ball = lathe(dome, material("dome", look), sides=40, smooth=50)
    foot = lathe([(0.0, -0.09), (0.004, -0.07), (0.006, -0.02), (0.006, -0.004), (r * 0.93, -0.004), (r * 0.96, 0.002), (r * 0.96, 0.010), (r * 0.90, 0.014), (0, 0.0145)],
        material("foot", lambda: grounded(steel(0.32, 0.5), 0.012)), sides=40, smooth=40)
    ob = join([ball, foot], "tee_marker")
    bake.unwrap(ob)
    n = ob.data.polygons
    which = [p.material_index for p in n]
    base = bake.bake(ob, "tee_marker", 512)
    paint = base.copy()
    paint.name = "tee_marker_paint"
    ob.data.materials.clear()
    ob.data.materials.append(paint)
    ob.data.materials.append(base)
    n.foreach_set("material_index", which)
    bake.export("tee_marker", [ob, bake.simplify(ob, 500, "a"), bake.simplify(ob, 140, "b")])


def post(name, text, size, height, band, tex=512):
    """A square post with a sloped top. `text` faces front and back."""
    reset()
    w = size / 2
    picture = lettering(text, f"digits_{text}", size=230) if text else None

    def look():
        x, y, z = position()
        s = painted((0.76, 0.76, 0.73), 0.45, 0.7, (0.33, 0.27, 0.20), 0.0, 0.004)
        s.height = s.height + 0.0004 * noise(0.05, 5, (0.12, 0.12, 2))
        if band:
            black = painted((0.045, 0.045, 0.05), 0.42, 0.7, (0.33, 0.27, 0.20), 0.0, 0.004)
            s = s.under(black, smooth(height - 0.2605, height - 0.2595, z))
        if picture:
            side = smooth(w - 0.004, w - 0.003, absf(y))
            sign = smooth(-0.001, 0.001, y) * 2 - 1
            digits = stencil(picture, 0.5 - x * sign / (size * 1.02), (z - (height - 0.13)) / (size * 1.02) + 0.5) * side
            s = s.under(Surface((0.76, 0.76, 0.74), 0.4, 0.0, 0.0002), digits)
        return grounded(s, 0.14, 0.6)
    m = material("post", look, bevel=0.003)
    ob = part([(-w, -w, -0.15), (w, -w, -0.15), (w, w, -0.15), (-w, w, -0.15), (-w, -w, height - w * 0.7), (w, -w, height - w * 0.7), (w, w, height - w * 0.7), (-w, w, height - w * 0.7), (0, 0, height)],
        [(0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (4, 5, 8), (5, 6, 8), (6, 7, 8), (7, 4, 8)], m)
    mod = ob.modifiers.new("b", "BEVEL")
    mod.width, mod.segments, mod.limit_method = size * 0.05, 2, "ANGLE"
    bake._only(ob)
    bpy.ops.object.modifier_apply(modifier="b")
    ob.data.set_sharp_from_angle(angle=math.radians(50))
    bake.unwrap(ob)
    bake.use(ob, bake.bake(ob, name, tex, ao_distance=0.1))
    bake.export(name, [ob, bake.simplify(ob, 40, "a"), bake.simplify(ob, 14, "b")])


def stake():
    post("oob_stake", "", 0.05, 0.95, False, 256)


def distance_posts():
    # yardage_post is the usual 150-yard one.
    for name, text in (("yardage_post", "150"), ("yardage_post_100", "100"), ("yardage_post_200", "200")):
        post(name, text, 0.13, 0.95, True)


def build():
    for make in (flagstick, cup, tee_marker, stake, distance_posts):
        make()
