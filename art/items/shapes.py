"""Building blocks. Lengths in metres, Blender axes: +z up, +y is the front (Godot -z)."""
import math
import random

import bpy  # must come first: it provides bmesh
import bmesh
import numpy as np
from mathutils import Matrix, Vector

_parts = random.Random(7)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _parts.seed(7)


def part(verts, faces, mat, name="part", smooth=35.0, at=(0, 0, 0), rot=(0, 0, 0), uv_scale=1.0):
    """A mesh object. Edges sharper than `smooth` degrees stay crisp. `rot` is in degrees."""
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(map(float, v)) for v in verts], [], [tuple(map(int, f)) for f in faces])
    return finish(me, mat, name, smooth, at, rot, uv_scale)


def finish(me, mat, name="part", smooth=35.0, at=(0, 0, 0), rot=(0, 0, 0), uv_scale=1.0):
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    me.materials.append(mat)
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.set_sharp_from_angle(angle=math.radians(smooth))
    co = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", co)
    me.attributes.new("part_pos", "FLOAT_VECTOR", "POINT").data.foreach_set("vector", co)
    me.attributes.new("part_random", "FLOAT", "POINT").data.foreach_set("value", np.full(len(me.vertices), _parts.random(), np.float32))
    me.attributes.new("uv_scale", "FLOAT", "FACE").data.foreach_set("value", np.full(len(me.polygons), uv_scale, np.float32))
    turn = Matrix.Rotation(math.radians(rot[2]), 4, "Z") @ Matrix.Rotation(math.radians(rot[1]), 4, "Y") @ Matrix.Rotation(math.radians(rot[0]), 4, "X")
    me.transform(Matrix.Translation(at) @ turn)
    return ob


def _bevelled(bm, width, segments, name, angle=30.0):
    if width:
        edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(angle)]
        bmesh.ops.bevel(bm, geom=edges, offset=width, segments=segments, profile=0.5, affect="EDGES", clamp_overlap=True)
    me = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    return me


def box(size, mat, bevel=0.0, segments=2, **kw):
    """Centred on the origin."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    return finish(_bevelled(bm, bevel, segments, "box"), mat, **kw)


def lathe(profile, mat, sides=32, **kw):
    """Spin (radius, height) points around z. Radius 0 closes the end."""
    verts, faces, rings = [], [], []
    for r, z in profile:
        if r <= 1e-9:
            rings.append([len(verts)] * sides)
            verts.append((0, 0, z))
        else:
            rings.append(list(range(len(verts), len(verts) + sides)))
            verts += [(r * math.cos(a), r * math.sin(a), z) for a in (2 * math.pi * i / sides for i in range(sides))]
    for a, b in zip(rings, rings[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            f = list(dict.fromkeys((a[i], a[j], b[j], b[i])))
            if len(f) > 2:
                faces.append(f)
    return part(verts, faces, mat, **kw)


def tube(points, radius, mat, sides=12, closed=False, caps=True, **kw):
    """A round bar along points. `radius` is one number or one per point."""
    pts = [Vector(p) for p in points]
    n = len(pts)
    radii = list(radius) if hasattr(radius, "__len__") else [radius] * n
    verts, faces = [], []
    side = None
    for i, p in enumerate(pts):
        a, b = (pts[i - 1], pts[(i + 1) % n]) if closed else (pts[max(i - 1, 0)], pts[min(i + 1, n - 1)])
        d = (b - a).normalized()
        if side is None:
            side = d.orthogonal().normalized()
        side = (side - d * side.dot(d)).normalized()
        up = d.cross(side)
        for k in range(sides):
            t = 2 * math.pi * k / sides
            verts.append(p + (side * math.cos(t) + up * math.sin(t)) * radii[i])
    for i in range(n if closed else n - 1):
        for k in range(sides):
            a, b = i * sides, ((i + 1) % n) * sides
            faces.append((a + k, a + (k + 1) % sides, b + (k + 1) % sides, b + k))
    if caps and not closed:
        faces += [tuple(reversed(range(sides))), tuple(range((n - 1) * sides, n * sides))]
    return part(verts, faces, mat, **kw)


def arc(points, corner, steps=5):
    """Round the inner corners of a path."""
    pts = [Vector(p) for p in points]
    out = [pts[0]]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        r = min(corner, (a - b).length * 0.49, (c - b).length * 0.49)
        p, q = b + (a - b).normalized() * r, b + (c - b).normalized() * r
        for i in range(steps + 1):
            t = i / steps
            out.append(p.lerp(b, t).lerp(b.lerp(q, t), t))
    return out + [pts[-1]]


def slab(outline, thickness, mat, bevel=0.0, segments=2, **kw):
    """A flat shape cut from (x, z) points, centred on y = 0. Points run counter-clockwise."""
    bm = bmesh.new()
    front = [bm.verts.new((x, thickness / 2, z)) for x, z in outline]
    back = [bm.verts.new((x, -thickness / 2, z)) for x, z in outline]
    n = len(outline)
    bm.faces.new(front)
    bm.faces.new(list(reversed(back)))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((front[i], front[j], back[j], back[i]))
    return finish(_bevelled(bm, bevel, segments, "slab", 25.0), mat, **kw)


def loft(sections, mat, closed_ring=True, caps=True, **kw):
    """Skin over rings that all have the same number of points."""
    n = len(sections[0])
    verts = [v for s in sections for v in s]
    faces = []
    for i in range(len(sections) - 1):
        for k in range(n if closed_ring else n - 1):
            a, b, j = i * n, (i + 1) * n, (k + 1) % n
            faces.append((a + k, a + j, b + j, b + k))
    if caps and closed_ring:
        faces += [tuple(reversed(range(n))), tuple(range(len(verts) - n, len(verts)))]
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in verts]
    for f in faces:
        bm.faces.new([vs[i] for i in f])
    return finish(_bevelled(bm, 0, 0, "loft"), mat, **kw)


def copy(ob, matrix):
    c = ob.copy()
    c.data = ob.data.copy()
    c.data.transform(matrix)
    if matrix.determinant() < 0:
        c.data.flip_normals()
    bpy.context.collection.objects.link(c)
    return c


def mirror_x(ob):
    return copy(ob, Matrix.Scale(-1, 4, (1, 0, 0)))


def join(objects, name):
    with bpy.context.temp_override(active_object=objects[0], selected_editable_objects=objects):
        bpy.ops.object.join()
    objects[0].name = name
    return objects[0]
