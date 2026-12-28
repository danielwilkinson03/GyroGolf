"""Write Blender shader nodes as ordinary Python maths.

A Surface describes one material. Lengths (bump height, patterns) are in metres. `position()` is
the position each part was modelled at, before it was moved into place, so a pattern stays put on
its part.
"""
import urllib.request
import json
from pathlib import Path

import bpy

TEXTURE_CACHE = Path.home() / ".cache" / "gyrogolf-art"


class V:
    """A number, vector or colour coming out of a shader node."""

    tree = None

    def __init__(self, socket):
        self.socket = socket

    def __add__(self, o): return _math("ADD", self, o)
    def __radd__(self, o): return _math("ADD", o, self)
    def __sub__(self, o): return _math("SUBTRACT", self, o)
    def __rsub__(self, o): return _math("SUBTRACT", o, self)
    def __mul__(self, o): return _math("MULTIPLY", self, o)
    def __rmul__(self, o): return _math("MULTIPLY", o, self)
    def __truediv__(self, o): return _math("DIVIDE", self, o)
    def __neg__(self): return _math("MULTIPLY", self, -1.0)


def _node(kind, **props):
    n = V.tree.nodes.new(kind)
    for k, v in props.items():
        setattr(n, k, v)
    return n


def _set(socket, value):
    if isinstance(value, V):
        V.tree.links.new(value.socket, socket)
    elif isinstance(value, (tuple, list)) and len(value) == 3 and socket.type == "RGBA":
        socket.default_value = (*value, 1.0)
    else:
        socket.default_value = value


def _math(op, *args):
    n = _node("ShaderNodeMath", operation=op)
    for i, a in enumerate(args):
        _set(n.inputs[i], a)
    return V(n.outputs[0])


def absf(x): return _math("ABSOLUTE", x)
def frac(x): return _math("FRACT", x)
def floor(x): return _math("FLOOR", x)
def sqrt(x): return _math("SQRT", x)
def sin(x): return _math("SINE", x)
def atan2(y, x): return _math("ARCTAN2", y, x)
def minf(a, b): return _math("MINIMUM", a, b)
def maxf(a, b): return _math("MAXIMUM", a, b)


def smooth(a, b, x):
    """0 below a, 1 above b (or the reverse when a > b), with a soft edge."""
    if a > b:
        return 1.0 - smooth(b, a, x)
    n = _node("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP")
    for name, value in (("Value", x), ("From Min", a), ("From Max", b)):
        _set(n.inputs[name], value)
    return V(n.outputs[0])


def position():
    """(x, y, z) as separate numbers."""
    return split(position_vector())


def position_vector():
    return V(_node("ShaderNodeAttribute", attribute_name="part_pos").outputs["Vector"])


def attribute(name):
    return V(_node("ShaderNodeAttribute", attribute_name=name).outputs["Fac"])


def part_random():
    """A different number from 0 to 1 on every part."""
    return attribute("part_random")


def split(v):
    n = _node("ShaderNodeSeparateXYZ")
    _set(n.inputs[0], v)
    return tuple(V(o) for o in n.outputs)


def vector(x, y, z):
    n = _node("ShaderNodeCombineXYZ")
    for i, a in enumerate((x, y, z)):
        _set(n.inputs[i], a)
    return V(n.outputs[0])


def noise(size, detail=3.0, stretch=(1, 1, 1), at=None):
    """Soft random pattern from 0 to 1 with blobs about `size` metres across."""
    n = _node("ShaderNodeTexNoise")
    x, y, z = split(at) if at else position()
    r = part_random() * 37.0
    _set(n.inputs["Vector"], vector(x / (size * stretch[0]) + r, y / (size * stretch[1]) + r, z / (size * stretch[2])))
    n.inputs["Scale"].default_value = 1.0
    n.inputs["Detail"].default_value = detail
    return smooth(0.25, 0.75, V(n.outputs[0]))


def mix(a, b, mask):
    """Colours or numbers; mask 0 gives a, 1 gives b."""
    if isinstance(a, (int, float)) and isinstance(b, (int, float)) and a == b:
        return a
    colour = any(isinstance(v, tuple) or (isinstance(v, V) and v.socket.type == "RGBA") for v in (a, b))
    if not colour:
        return a + (b - a) * mask
    n = _node("ShaderNodeMix", data_type="RGBA")
    _set(n.inputs[0], mask)
    _set(n.inputs[6], a)
    _set(n.inputs[7], b)
    return V(n.outputs[2])


def grain(asset, kind, size, along):
    """A Poly Haven wood photograph (CC0, grain running up the picture) wrapped around a board
    whose grain runs along the x, y or z it was modelled on."""
    n = _node("ShaderNodeTexImage")
    n.image = bpy.data.images.load(str(poly_haven(asset, kind)), check_existing=True)
    n.image.colorspace_settings.name = "sRGB" if kind == "Diffuse" else "Non-Color"
    axes = dict(zip("xyz", position()))
    length = axes.pop(along)
    a, b = axes.values()
    r = part_random() * 7.0
    _set(n.inputs["Vector"], vector((a + b) / size + r, length / size + r * 1.7, 0.0))
    return V(n.outputs["Color"])


def stencil(path, u, v):
    """1 where a black and white picture is white; u and v run 0 to 1 across it."""
    n = _node("ShaderNodeTexImage", extension="CLIP")
    n.image = bpy.data.images.load(str(path), check_existing=True)
    n.image.colorspace_settings.name = "Non-Color"
    _set(n.inputs["Vector"], vector(u, v, 0.0))
    return V(n.outputs["Color"])


def edges(radius):
    """1 along sharp edges, where paint rubs off first."""
    b = _node("ShaderNodeBevel", samples=8)
    b.inputs["Radius"].default_value = radius
    n = _node("ShaderNodeVectorMath", operation="DOT_PRODUCT")
    V.tree.links.new(b.outputs[0], n.inputs[0])
    V.tree.links.new(_node("ShaderNodeNewGeometry").outputs["Normal"], n.inputs[1])
    return smooth(0.97, 0.80, V(n.outputs["Value"]))


def placed():
    """(x, y, z) on the finished item, for dirt near the ground."""
    return split(V(_node("ShaderNodeNewGeometry").outputs["Position"]))


def grey(colour):
    n = _node("ShaderNodeRGBToBW")
    _set(n.inputs[0], colour)
    return V(n.outputs[0])


def tint(colour, factor):
    """Multiply a colour by a colour or number."""
    if not isinstance(factor, (V, tuple)):
        factor = (factor,) * 3
    n = _node("ShaderNodeMix", data_type="RGBA", blend_type="MULTIPLY")
    n.inputs[0].default_value = 1.0
    _set(n.inputs[6], colour)
    _set(n.inputs[7], factor)
    return V(n.outputs[2])


def poly_haven(asset, kind):
    """Download a 1K texture map once. Kinds: Diffuse, Rough, nor_gl, Displacement, AO."""
    path = TEXTURE_CACHE / f"{asset}_{kind}.jpg"
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        maps = json.loads(_get(f"https://api.polyhaven.com/files/{asset}"))
        path.write_bytes(_get(maps[kind]["1k"]["jpg"]["url"]))
    return path


def _get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "asset-fetch/1.0"})
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


class Surface:
    def __init__(self, color, rough=0.5, metal=0.0, height=0.0):
        self.color, self.rough, self.metal, self.height = color, rough, metal, height

    def under(self, top, mask):
        """This surface with `top` laid over it where mask is 1."""
        return Surface(*(mix(a, b, mask) for a, b in (
            (self.color, top.color), (self.rough, top.rough), (self.metal, top.metal), (self.height, top.height))))

    def with_(self, **changes):
        s = Surface(self.color, self.rough, self.metal, self.height)
        s.__dict__.update(changes)
        return s


def material(name, build, bevel=0.0):
    """`build` returns a Surface. `bevel` rounds hard edges in the baked normal map, in metres."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    V.tree = m.node_tree
    V.tree.nodes.clear()
    s = build()
    shader = _node("ShaderNodeBsdfPrincipled", name="shader")
    out = _node("ShaderNodeOutputMaterial", name="out")
    V.tree.links.new(shader.outputs[0], out.inputs[0])
    bump = _node("ShaderNodeBump")
    bump.inputs["Distance"].default_value = 1.0
    _set(bump.inputs["Height"], s.height)
    if bevel:
        b = _node("ShaderNodeBevel", samples=8)
        b.inputs["Radius"].default_value = bevel
        V.tree.links.new(b.outputs[0], bump.inputs["Normal"])
    V.tree.links.new(bump.outputs[0], shader.inputs["Normal"])
    # Flat colours and packed roughness/metal, for baking.
    for label, value in (("bake_color", s.color), ("bake_rm", vector(0.0, s.rough, s.metal))):
        e = _node("ShaderNodeEmission", name=label)
        _set(e.inputs[0], value)
    return m
