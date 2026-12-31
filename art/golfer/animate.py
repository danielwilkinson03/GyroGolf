"""Rigs the golfer from build.py, adds every clip saved by motion.py and writes golfer.glb.

Run: python animate.py [work-folder]. With "--look clip:seconds ..." it saves pictures instead.
"""
import pickle
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

import motion
from body import NAMES, SUFFIX, Golfer

OUT = Path(__file__).resolve().parents[2] / "game/assets/golfer" / f"golfer{SUFFIX}.glb"
TO_BLENDER = np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]], float)


def matrix(axes: np.ndarray, place: np.ndarray) -> np.ndarray:
    out = np.eye(4)
    out[:3, :3], out[:3, 3] = TO_BLENDER @ axes, TO_BLENDER @ place
    return out


def rest_axes(g: Golfer, name: str) -> np.ndarray:
    """Bone axes at rest: +Y along the bone."""
    y = motion.unit(g.rest_tail[name] - g.rest_head[name])
    x = np.cross(y, [1.0, 0, 0] if abs(y[0]) < 0.8 else [0, 1.0, 0])
    x = motion.unit(x)
    return np.stack([x, y, np.cross(x, y)], axis=1)


class Rig:
    def __init__(self, g: Golfer) -> None:
        self.g = g
        self.names = ["root", *NAMES, "club"]
        self.parent = {n: g.parent[n] or "root" for n in NAMES} | {"club": "root", "root": None}
        butt, axes = motion.at_ball(motion.CLUBS["iron"], 0, 0.012)
        self.rest = {n: matrix(rest_axes(g, n), g.rest_head[n]) for n in NAMES}
        self.rest |= {"root": np.eye(4), "club": matrix(axes, butt)}
        data = bpy.data.armatures.new("skeleton")
        self.object = bpy.data.objects.new("golfer", data)
        bpy.context.scene.collection.objects.link(self.object)
        bpy.context.view_layer.objects.active = self.object
        bpy.ops.object.mode_set(mode="EDIT")
        for n in self.names:
            bone = data.edit_bones.new(n)
            bone.tail = (0, 0.05, 0)
            size = np.linalg.norm(g.rest_tail[n] - g.rest_head[n]) if n in NAMES else 0.25
            bone.length = max(size, 0.01)
            bone.matrix = Matrix(self.rest[n])
            bone.use_deform = n in NAMES
            if self.parent[n]:
                bone.parent = data.edit_bones[self.parent[n]]
        bpy.ops.object.mode_set(mode="OBJECT")
        for ob in bpy.data.objects:
            if ob.type == "MESH":
                ob.parent = self.object
                ob.modifiers.new("skeleton", "ARMATURE").object = self.object

    def local(self, frame: dict) -> dict:
        """Each bone's move relative to its parent, for one solved frame."""
        g, turns = self.g, frame["turns"]
        places, world = {"hips": frame["hips"]}, {"root": np.eye(4)}
        for n in NAMES:
            up = g.parent[n]
            if up:
                places[n] = places[up] + turns[up] @ (g.rest_head[n] - g.rest_head[up])
            world[n] = matrix(turns[n] @ rest_axes(g, n), places[n])
        world["club"] = matrix(frame["club"][1], frame["club"][0])
        out = {}
        for n in self.names[1:]:
            up = self.parent[n]
            rest = np.linalg.inv(self.rest[up]) @ self.rest[n]
            out[n] = np.linalg.inv(rest) @ np.linalg.inv(world[up]) @ world[n]
        return out

    def add_clip(self, name: str, frames: list[dict], shapes: dict | None = None) -> None:
        from scipy.spatial.transform import Rotation
        action = bpy.data.actions.new(name)
        action.use_fake_user = True
        slot = action.slots.new(id_type="OBJECT", name="golfer")
        strip = action.layers.new("base").strips.new(type="KEYFRAME")
        curves = strip.channelbag(slot, ensure=True).fcurves
        times = np.arange(len(frames), dtype=float)
        moves = [self.local(f) for f in frames]

        def write(path: str, index: int, values: np.ndarray, where=curves) -> None:
            c = where.new(path, index=index)
            c.keyframe_points.add(len(times))
            c.keyframe_points.foreach_set("co", np.stack([times, values], axis=1).ravel())
            for k in c.keyframe_points:
                k.interpolation = "LINEAR"
        for n in self.names[1:]:
            stack = np.array([m[n] for m in moves])
            q = Rotation.from_matrix(stack[:, :3, :3]).as_quat()[:, [3, 0, 1, 2]]
            for i in range(1, len(q)):
                if q[i] @ q[i - 1] < 0:
                    q[i] *= -1
            for i in range(4):
                write(f'pose.bones["{n}"].rotation_quaternion', i, q[:, i])
            if n in ("hips", "club"):
                for i in range(3):
                    write(f'pose.bones["{n}"].location', i, stack[:, i, 3])
        for ob in bpy.data.objects:
            if ob.type == "MESH" and ob.data.shape_keys:
                keys = ob.data.shape_keys
                own = action.slots.new(id_type="KEY", name=ob.name)
                bag = strip.channelbag(own, ensure=True).fcurves
                for block in keys.key_blocks[1:]:
                    write(f'key_blocks["{block.name}"].value', 0, (shapes or {}).get(block.name, np.zeros(len(times))), bag)

    def lay_tracks(self) -> None:
        """One track per clip on the skeleton and on every face, all named after the clip, so the file
        gets both. Exporting plain actions keeps only the active clip's face shapes."""
        owners = [(self.object, "OBgolfer")]
        owners += [(ob.data.shape_keys, "KE" + ob.name) for ob in bpy.data.objects if ob.type == "MESH" and ob.data.shape_keys]
        for owner, slot in owners:
            data = owner.animation_data_create()
            for action in bpy.data.actions:
                if slot in action.slots:
                    track = data.nla_tracks.new()
                    track.name = action.name
                    strip = track.strips.new(action.name, 0, action)
                    strip.action_slot = action.slots[slot]
                    strip.action_frame_start, strip.action_frame_end = action.frame_range    # not set with the slot

    def play(self, name: str) -> None:
        action = bpy.data.actions[name]
        self.object.animation_data_create().action = action
        self.object.animation_data.action_slot = action.slots["OBgolfer"]
        for ob in bpy.data.objects:
            if ob.type == "MESH" and ob.data.shape_keys:
                data = ob.data.shape_keys.animation_data_create()
                data.action = action
                data.action_slot = action.slots["KE" + ob.name]


def show_club(kind: str) -> None:
    """A stand-in club for pictures."""
    club = motion.CLUBS[kind]
    old = bpy.data.objects.get("stand_in")
    if old:
        bpy.data.objects.remove(old)
    bpy.ops.mesh.primitive_cylinder_add(radius=0.006, depth=club.length)
    ob = bpy.context.object
    ob.name = "stand_in"
    points = [v.co.copy() for v in ob.data.vertices]
    for v, p in zip(ob.data.vertices, points):
        thick = 2.0 if p.z < -club.length / 2 + 0.01 else 0.8
        v.co = (p.x * thick, p.z + club.length / 2, p.y * thick)
    size = {"driver": (0.11, 0.055, 0.10), "putt": (0.10, 0.025, 0.03)}.get(kind, (0.075, 0.05, 0.02))
    bpy.ops.mesh.primitive_cube_add(size=1)
    head = bpy.context.object
    for v in head.data.vertices:
        # Straight up from the sole at address: tilt the block by the lie.
        lie = np.radians(club.lie)
        x, y, z = v.co.x * size[0] - club.face_out * 0.9, (v.co.y + 0.5) * size[1], v.co.z * size[2] + size[2] / 2
        v.co = (x * np.sin(lie) - y * np.cos(lie), club.length - x * 0 - y * np.sin(lie) - x * np.cos(lie), z)
    head.select_set(True)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.join()
    steel = bpy.data.materials.new("steel")
    steel.use_nodes = True
    b = steel.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value, b.inputs["Roughness"].default_value = (0.12, 0.12, 0.13, 1), 0.4
    ob.data.materials.append(steel)
    ob.parent = bpy.data.objects["golfer"]
    ob.parent_type, ob.parent_bone = "BONE", "club"
    ob.matrix_parent_inverse = Matrix.Translation((0, -bpy.data.armatures["skeleton"].bones["club"].length, 0))


def main() -> None:
    args = sys.argv[1:]
    looks = [a for a in args if ":" in a]
    work = Path(next((a for a in args if not a.startswith("--") and ":" not in a), "/tmp/golfer" + SUFFIX))
    bpy.ops.wm.open_mainfile(filepath=str(work / "model.blend"))
    scene = bpy.context.scene
    scene.render.fps = motion.RATE
    golfer = Golfer()
    rig = Rig(golfer)
    for bone in rig.object.pose.bones:
        bone.rotation_mode = "QUATERNION"
    for file in sorted((work / "clips").glob("*.pkl")):
        if not looks or file.stem in {l.split(":")[0] for l in looks}:
            rig.add_clip(file.stem, *pickle.loads(file.read_bytes()))
    if looks:
        pictures(rig, work, looks)
        return
    rig.lay_tracks()
    bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB", export_animation_mode="NLA_TRACKS",
        export_materials="PLACEHOLDER", export_yup=True, export_force_sampling=True, export_def_bones=False,
        export_morph=True, export_morph_normal=False, export_morph_animation=True, export_tangents=False,
        export_optimize_animation_size=True, export_apply=False, export_all_influences=False)
    print("written", OUT.stat().st_size // 1024, "KB")


def pictures(rig: Rig, work: Path, looks: list) -> None:
    """clip:seconds[:view[:level]] where view is front, back, target, away, top, face or hands."""
    import preview
    preview.dress()
    preview.studio(520, 640, 8)
    preview.show(0)
    kinds = {}
    for i, look in enumerate(looks):
        clip, seconds, view, *more = (look.split(":") + ["front"])[:4]
        kind = next((k for k in motion.CLUBS if k in clip), "iron")
        if kinds.get("now") != kind:
            show_club(kind)
            kinds["now"] = kind
        rig.play(clip)
        bpy.context.scene.frame_set(int(round(float(seconds) * motion.RATE)))
        hips = np.array(rig.object.pose.bones["hips"].head)
        x, z = hips[0], -hips[1]
        club = bpy.data.objects["golfer"].pose.bones["club"].head
        hand = (club[0], club[2] - 0.1, -club[1])
        head = rig.object.pose.bones["head"].head
        face = (head[0] + 0.05, head[2] + 0.06, -head[1])
        free = bpy.data.objects["golfer"].pose.bones["middle_1_r"].head
        free = (free[0], free[2], -free[1])
        eye, at, lens = {
            "front": ((x + 4.6, 1.25, z), (x + 0.1, 1.0, z), 62),
            "back": ((x - 4.6, 1.4, z + 0.4), (x + 0.1, 1.0, z), 62),
            "away": ((x + 0.3, 1.3, z + 4.6), (x + 0.3, 1.0, z), 62),
            "target": ((x + 0.3, 1.3, z - 4.6), (x + 0.3, 1.0, z), 62),
            "top": ((x + 1.2, 4.5, z + 1.2), (x, 1.0, z), 62),
            "face": ((face[0] + 1.1, face[1] - 0.05, face[2] - 0.4), face, 75),
            "hands": ((hand[0] + 0.8, hand[1] + 0.25, hand[2] - 0.35), hand, 75),
            "hands2": ((hand[0] + 0.7, hand[1] + 0.2, hand[2] + 0.45), hand, 75),
            "free": ((free[0] + 0.6, free[1] + 0.15, free[2] - 0.6), free, 75),
            "free2": ((free[0] + 0.8, free[1] + 0.1, free[2] + 0.4), free, 75),
        }[view]
        preview.shoot(str(work / f"look_{i:02d}.png"), eye, at, lens)


if __name__ == "__main__":
    main()
