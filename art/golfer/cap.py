"""The golfer's headwear, shaped to fit the head: a cap with a six-panel crown and a curved brim, and a
bucket hat with a brim all the way round. Both use the same picture and sit on the same line."""
import numpy as np

AROUND = 48
UP = 10
BRIM_ACROSS = 20
BRIM_OUT = 5


def build(skull: np.ndarray, eye_y: float, bucket: bool = False) -> dict:
    """skull: points of the bare head. Returns verts, faces, face uvs and the hair limit."""
    upper = skull[skull[:, 1] > eye_y + 0.03]
    centre = np.array([(upper[:, 0].min() + upper[:, 0].max()) / 2, eye_y + 0.036, 0.0])
    tilt = np.radians(9)                     # the back sits lower than the front
    ahead = np.array([np.cos(tilt), np.sin(tilt), 0])
    up = np.array([-np.sin(tilt), np.cos(tilt), 0])
    side = np.array([0, 0, 1.0])
    local = np.stack([(skull - centre) @ a for a in (ahead, side, up)], axis=1)
    local = local[local[:, 2] > -0.01]
    length = np.linalg.norm(local, axis=1)
    unit = local / length[:, None]

    def reach(direction: np.ndarray) -> float:
        near = unit @ direction
        weight = np.exp((near - 1) * 60)
        return float((weight * length).sum() / weight.sum())

    verts, uvs = [], []
    angles = np.linspace(0, 2 * np.pi, AROUND, endpoint=False)
    rows = np.linspace(0, 0.96, UP + 1)
    for row in rows:
        height = np.pi / 2 * row
        for a in angles:
            d = np.array([np.cos(height) * np.cos(a), np.cos(height) * np.sin(a), np.sin(height)])
            front = max(0.0, np.cos(a)) ** 2
            lift = 0.007 + 0.006 * np.sin(np.pi * min(row * 1.1, 1)) + 0.009 * front * np.sin(np.pi * min(row * 1.5, 1)) + 0.004 * row
            if bucket:                        # straighter sides and a flatter top
                lift += 0.022 * np.sin(np.pi * row) ** 2 - 0.004 * row
            verts.append(centre + (reach(d) + lift) * (d[0] * ahead + d[1] * side + d[2] * up))
            r = 0.245 * (1 - row * 0.985)
            uvs.append((0.25 + r * np.cos(a), 0.25 + r * np.sin(a)))
    verts = [np.array(v) for v in verts]
    faces, face_uvs = [], []

    def quad(*corner: int) -> None:
        faces.append(list(corner))
        face_uvs.append([uvs[c] for c in corner])
    for i in range(UP):
        for j in range(AROUND):
            k = (j + 1) % AROUND
            quad(i * AROUND + j, (i + 1) * AROUND + j, (i + 1) * AROUND + k, i * AROUND + k)
    # Button on top, and the sweatband that is seen from below.
    crown = np.mean(verts[UP * AROUND:(UP + 1) * AROUND], axis=0)
    start = len(verts)
    for radius, height in ((0.008, 0.0), (0.0065, 0.004), (0.001, 0.0055)):
        for a in np.linspace(0, 2 * np.pi, 10, endpoint=False):
            verts.append(crown + radius * (np.cos(a) * ahead + np.sin(a) * side) + up * height)
            uvs.append((0.62 + radius * 4 * np.cos(a), 0.06 + radius * 4 * np.sin(a)))
    for i in range(2):
        for j in range(10):
            k = (j + 1) % 10
            quad(start + i * 10 + j, start + i * 10 + 10 + j, start + i * 10 + 10 + k, start + i * 10 + k)
    start = len(verts)
    for j in range(AROUND):
        inward = centre - verts[j]
        inward = inward / np.linalg.norm(inward)
        verts.append(verts[j] + inward * 0.004)
        verts.append(verts[j] + inward * 0.006 + up * 0.025)
        uvs += [(j / AROUND, 0.97), (j / AROUND, 0.995)]
    for j in range(AROUND):
        k = (j + 1) % AROUND
        faces.append([j, k, start + 2 * k, start + 2 * j])
        face_uvs.append([(j / AROUND, 0.96), ((j + 1) / AROUND, 0.96), ((j + 1) / AROUND, 0.97), (j / AROUND, 0.97)])
        faces.append([start + 2 * j, start + 2 * k, start + 2 * k + 1, start + 2 * j + 1])
        face_uvs.append([(j / AROUND, 0.97), ((j + 1) / AROUND, 0.97), ((j + 1) / AROUND, 0.995), (j / AROUND, 0.995)])
    if bucket:
        _round_brim(verts, uvs, quad, lambda d: reach(d) + 0.0065, centre, ahead, side, up)
    else:
        _front_brim(verts, uvs, quad, lambda d: reach(d) + 0.0055, centre, ahead, side, up)

    def tuck(points: np.ndarray) -> np.ndarray:
        """Pulls hair that would poke through the cap to just under it."""
        rel = np.stack([(points - centre) @ a for a in (ahead, side, up)], axis=1)
        out = points.copy()
        for n in np.nonzero(rel[:, 2] > -0.024)[0]:
            far = np.linalg.norm(rel[n])
            d = rel[n] / far
            lift = np.clip((rel[n][2] + 0.024) / 0.012, 0, 1)
            limit = reach(np.array([d[0], d[1], max(d[2], 0.0)])) + 0.012 * (1 - lift) + 0.002
            if far > limit:
                out[n] = centre + (points[n] - centre) * limit / far
        return out

    def under(points: np.ndarray) -> np.ndarray:
        """Which points are so far up inside the crown that nobody sees them."""
        return (points - centre) @ up > 0.03
    return {"verts": np.array(verts), "faces": faces, "face_uvs": face_uvs, "tuck": tuck, "under": under}


def _front_brim(verts: list, uvs: list, quad, reach, centre, ahead, side, up) -> None:
    """Grows out of the front of the crown, arched so its sides hang lower."""
    for layer, thick in enumerate((0.0, -0.003)):
        start = len(verts)
        for j in range(BRIM_ACROSS + 1):
            t = j / BRIM_ACROSS * 2 - 1
            a = t * np.radians(66)
            d = np.array([np.cos(a), np.sin(a), 0])
            root = reach(d)
            for i in range(BRIM_OUT + 1):
                s = i / BRIM_OUT
                out = 0.080 * s * (1 - abs(t) ** 3)
                x = root * d[0] + out
                y = root * d[1] * (1 + 0.03 * s)
                z = 0.002 + thick - 0.12 * out - 2.6 * y * y * s
                verts.append(centre + x * ahead + y * side + z * up)
                uvs.append((0.55 + 0.4 * (j / BRIM_ACROSS), (0.13 if layer == 0 else 0.32) + 0.16 * s))
        for j in range(BRIM_ACROSS):
            for i in range(BRIM_OUT):
                a, b = start + j * (BRIM_OUT + 1) + i, start + (j + 1) * (BRIM_OUT + 1) + i
                quad(*((a, a + 1, b + 1, b) if layer else (a, b, b + 1, a + 1)))
    per = (BRIM_ACROSS + 1) * (BRIM_OUT + 1)
    for j in range(BRIM_ACROSS):
        a = start - per + j * (BRIM_OUT + 1) + BRIM_OUT
        b = a + BRIM_OUT + 1
        quad(a, b, b + per, a + per)


def _round_brim(verts: list, uvs: list, quad, reach, centre, ahead, side, up) -> None:
    """All the way round, sloping down, with a soft wave."""
    starts = []
    for layer, thick in enumerate((0.0, -0.003)):
        starts.append(len(verts))
        for j in range(AROUND):
            a = j / AROUND * 2 * np.pi
            d = np.array([np.cos(a), np.sin(a), 0])
            root = reach(d)
            for i in range(BRIM_OUT + 1):
                s = i / BRIM_OUT
                out = 0.052 * s
                z = 0.004 + thick - 0.62 * out - 2.0 * out * out + 0.003 * s * np.cos(2 * a)
                verts.append(centre + (root + out) * d[0] * ahead + (root + out) * d[1] * side + z * up)
                uvs.append((0.55 + 0.4 * (1 - abs(j / AROUND * 2 - 1)), (0.13 if layer == 0 else 0.32) + 0.16 * s))
        for j in range(AROUND):
            for i in range(BRIM_OUT):
                a, b = starts[-1] + j * (BRIM_OUT + 1) + i, starts[-1] + (j + 1) % AROUND * (BRIM_OUT + 1) + i
                quad(*((a, a + 1, b + 1, b) if layer else (a, b, b + 1, a + 1)))
    for j in range(AROUND):
        a, b = (starts[0] + k * (BRIM_OUT + 1) + BRIM_OUT for k in (j, (j + 1) % AROUND))
        far = starts[1] - starts[0]
        quad(a, b, b + far, a + far)


def height_map(size: int) -> tuple[np.ndarray, np.ndarray]:
    """Relief and darkening of the cap's cloth in its own texture space: seams, stitches, eyelets."""
    v, u = np.mgrid[0:size, 0:size] / size
    x, y = u - 0.25, v - 0.25
    r, a = np.hypot(x, y), np.arctan2(y, x)
    crown = (u < 0.5) & (v < 0.5)
    seam = np.abs((a / (np.pi / 3)) % 1 - 0.5) * 2          # 1 on a seam between panels
    away = (1 - seam) * (np.pi / 6) * r
    height = np.where(crown, -1.0 * np.exp(-(away / 0.0016) ** 2), 0)
    stitch = np.exp(-((away - 0.005) / 0.0011) ** 2) * (np.sin(r * 900) > -0.3)
    height -= np.where(crown, 0.5 * stitch, 0)
    middle = np.hypot((np.abs(1 - np.abs((a / (np.pi / 3) - 0.5) % 1 - 0.5) * 2)) * (np.pi / 6) * r, r - 0.12)
    height += np.where(crown, np.exp(-((middle - 0.006) / 0.002) ** 2) * 0.9 - 1.2 * (middle < 0.004), 0)
    brim = (u > 0.52) & (v > 0.1) & (v < 0.5)
    rows = ((v - 0.13) % 0.19) / 0.16
    height -= np.where(brim, 0.5 * np.exp(-(((rows * 6) % 1 - 0.5) / 0.09) ** 2) * (np.sin(u * 900) > -0.4), 0)
    return height, np.clip(1 + 0.25 * np.minimum(height, 0), 0, 1)
