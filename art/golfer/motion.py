"""How the golfer moves: numbers in, bone rotations out. No Blender needed.

Space as in body.py: +X from the golfer to the ball, +Y up, target at -Z, ball at the origin.
Run: python motion.py [work-folder] [clip ...], which saves the clips for animate.py.
Every bone gets a "turn": the rotation that takes it from the rest pose to the pose, in that space.
"Turned away" angles are positive in the backswing and negative after impact.
"""
import multiprocessing
import os
import pickle
import sys
from dataclasses import dataclass, field
from pathlib import Path

os.environ.setdefault("OMP_NUM_THREADS", "1")      # one process for each clip is faster
os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation, Slerp

from body import FINGERS, NAMES, SUFFIX, Golfer

RATE = 60
F, U, T = np.eye(3)[0], np.eye(3)[1], -np.eye(3)[2]
HANDS_AT = 0.115                    # metres down the shaft to the middle of both hands
GRIP_RADIUS = 0.0125


@dataclass
class Club:
    length: float                   # butt to sole along the shaft
    lie: float                      # degrees between shaft and ground at address
    face_out: float                 # from the shaft to the middle of the face
    lean: float = 0.0               # degrees the hands are ahead at impact
    height: float = 0.0             # ball centre above the ground when teed


CLUBS = {
    "driver": Club(1.14, 56, 0.055, 1.0),
    "iron": Club(0.94, 62, 0.040, 7.0),
    "chip": Club(0.90, 64, 0.040, 8.0),
    "putt": Club(0.86, 71, 0.030, 1.0),
}


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def turn(axis: str, degrees: float) -> np.ndarray:
    return Rotation.from_euler(axis, degrees, degrees=True).as_matrix()


def lean(bend: float, side: float, away: float) -> np.ndarray:
    """A body part bent forward, tilted away from the target, and turned away from it."""
    return turn("z", -bend) @ turn("x", side) @ turn("y", -away)


def between(a: np.ndarray, b: np.ndarray, amount: float) -> np.ndarray:
    return Slerp([0, 1], Rotation.from_matrix([a, b]))(amount).as_matrix()


def about(axis: np.ndarray, radians: float) -> np.ndarray:
    return Rotation.from_rotvec(unit(axis) * radians).as_matrix()


def twist_of(rotation: np.ndarray, axis: np.ndarray) -> float:
    """How far a rotation spins about the axis, in radians."""
    return float(twists_of(rotation[None], axis)[0])


def twists_of(rotations: np.ndarray, axis: np.ndarray) -> np.ndarray:
    q = Rotation.from_matrix(rotations).as_quat()
    return (2 * np.arctan2(q[:, :3] @ axis, q[:, 3]) + np.pi) % (2 * np.pi) - np.pi


def track(keys: dict, times: np.ndarray) -> np.ndarray:
    """A smooth curve through {time: value}, level at its peaks."""
    at = sorted(keys)
    return PchipInterpolator(at, [keys[k] for k in at], extrapolate=True)(np.clip(times, at[0], at[-1]))


def bump(times: np.ndarray, centre: float, before: float, after: float) -> np.ndarray:
    x = np.where(times < centre, (centre - times) / before, (times - centre) / after)
    x = np.clip(x, 0, 1)
    return 1 - x * x * (3 - 2 * x)


class Hand:
    """How one hand holds the club: its place on the shaft and the bend of every finger joint."""

    def __init__(self, g: Golfer, side: str, along: float, around: float, slant: float) -> None:
        self.side = side
        at = lambda bone: g.rest_head[f"{bone}_{side}"]
        tip = lambda bone: g.rest_tail[f"{bone}_{side}"]
        wrist, index, middle, pinky = at("hand"), at("index_1"), at("middle_1"), at("pinky_1")
        reach = unit(middle - wrist)
        across = unit(index - pinky - reach * ((index - pinky) @ reach))      # towards the index finger
        palm = np.cross(across, reach)
        if palm @ (tip("middle_3") - at("middle_1")) < 0:
            palm = -palm
        self.across, self.palm, self.reach = across, palm, reach
        # The shaft crosses the fingers at a slant, from the heel of the hand to the index finger.
        down = unit(across * np.cos(np.radians(slant)) + reach * np.sin(np.radians(slant)))
        knuckles = (at("index_1") + at("pinky_1")) / 2
        centre = knuckles + palm * (GRIP_RADIUS + 0.0125) + reach * 0.006
        self.down, self.centre, self.along = down, centre, along
        # Club axes seen from the hand at rest: +Y down the shaft, +Z away from the target.
        # The lead palm faces away from the target and the trail palm towards it.
        out = palm if side == "l" else -palm
        out = unit(out - down * (out @ down))
        frame = np.stack([np.cross(down, out), down, out], axis=1)
        self.hold = about(np.array([0, 1.0, 0]), np.radians(around)) @ frame.T    # hand turn in club axes
        self.curls = []                       # for each finger: bones, pose(angles), angles on a club, angles in a fist
        self._curl(g)

    def _curl(self, g: Golfer) -> None:
        thick = {"thumb": 0.0095, "index": 0.0085, "middle": 0.0085, "ring": 0.008, "pinky": 0.007}
        axis_gap = lambda p: np.linalg.norm(np.cross(p - self.centre, self.down))
        for finger in FINGERS:
            names = [f"{finger}_{j}_{self.side}" for j in (1, 2, 3)]
            points = [g.rest_head[n] for n in names] + [g.rest_tail[names[2]]]
            points[3] = points[2] + (points[3] - points[2]) * 1.25
            if finger == "thumb":
                hinges = [unit(np.cross(points[1] - points[0], self.palm)), self.reach, None]
                hinges[2] = unit(np.cross(points[3] - points[2], self.palm))
            else:
                hinges = [unit(np.cross(points[3] - points[0], self.palm))] * 3

            def pose(angles: np.ndarray, finger: str = finger, points: list = points, hinges: list = hinges) -> tuple[list, list]:
                turns, spots, now = [], [points[0]], np.eye(3)
                if finger == "thumb":
                    now = about(self.reach, angles[3]) @ about(self.across, angles[4])
                for j in range(3):
                    now = now @ about(hinges[j if finger != "thumb" else 0], angles[j])
                    turns.append(now)
                    spots.append(spots[-1] + now @ (points[j + 1] - points[j]))
                return turns, spots

            def miss(angles: np.ndarray) -> np.ndarray:
                _, s = pose(angles)
                want = GRIP_RADIUS + thick[finger]
                pads = [(s[1] + s[2]) / 2, (s[2] + s[3]) / 2, s[3]] if finger != "thumb" else [s[2], (s[2] + s[3]) / 2, s[3]]
                out = [(axis_gap(p) - want) * 100 for p in pads]
                if finger == "thumb":         # the thumb lies down the shaft, not around it
                    out.append(1.2 * (1 - unit(s[3] - s[1]) @ unit(self.down * 0.9 + self.reach * 0.3)))
                    out += list(0.15 * angles[3:])
                limits = np.clip(-angles[:3] - 0.05, 0, None) + np.clip(angles[:3] - 1.75, 0, None)
                return np.array(out + list(0.10 * (angles[:3] - 0.8)) + list(3 * limits))
            start = [0.9, 1.0, 0.6] if finger != "thumb" else [0.3, 0.3, 0.3, 0.0, 0.0]
            found = least_squares(miss, start).x
            fist = [1.35, 1.65, 0.9] if finger != "thumb" else [0.3, 0.9, 0.9, 0.7, -0.5]
            self.curls.append((names, pose, found, np.array(fist)))

    def fingers(self, amount: float) -> dict:
        """Turns of the finger bones within the hand. amount: 0 open, 1 as if holding a club, 2 a fist."""
        out = {}
        for names, pose, club, fist in self.curls:
            out.update(zip(names, pose(club * min(amount, 1) + (fist - club) * max(amount - 1, 0))[0]))
        return out

    def free_turn(self, reach: np.ndarray, palm: np.ndarray) -> np.ndarray:
        """The hand's turn when its fingers point along reach and its palm faces palm."""
        palm = unit(palm - unit(reach) * (palm @ unit(reach)))
        mirror = np.sign(np.cross(self.palm, self.reach) @ self.across)
        now = np.stack([unit(reach), palm, mirror * np.cross(palm, unit(reach))], axis=1)
        return now @ np.stack([self.reach, self.palm, self.across], axis=1).T

    def place(self, butt: np.ndarray, club: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """The hand's turn, and where the point that was at the grip centre goes."""
        return club @ self.hold, butt + club[:, 1] * self.along


@dataclass
class Pose:
    """Everything that is set for one frame; the solver works out the bones."""
    hips: np.ndarray                         # place of the hip centre; height is worked out unless fixed
    hips_turn: np.ndarray = field(default_factory=lambda: np.eye(3))
    chest_turn: np.ndarray = field(default_factory=lambda: np.eye(3))
    head_turn: np.ndarray = field(default_factory=lambda: np.eye(3))
    leg: float = 0.97                        # 1 is a straight leg
    feet: dict = field(default_factory=dict)      # side: (x, z, outward yaw, heel lift)
    club: tuple | None = None                # (butt, axes as columns)
    hold: tuple = ("l", "r")                 # hands on the club
    free: dict = field(default_factory=dict)      # side: (wrist place, hand turn) for a free hand
    fingers: dict = field(default_factory=dict)   # side: 0 open, 1 as if holding a club, 2 a fist


class Solver:
    def __init__(self, g: Golfer) -> None:
        self.g = g
        self.head = g.rest_head
        self.hands = {"l": Hand(g, "l", 0.070, 4, 48), "r": Hand(g, "r", 0.150, 22, 42)}
        self.arm = {s: self._chain(f"upperarm_{s}", f"forearm_{s}", f"hand_{s}") for s in "lr"}
        self.legs = {s: self._chain(f"thigh_{s}", f"shin_{s}", f"foot_{s}") for s in "lr"}

    def _chain(self, a: str, b: str, c: str) -> dict:
        p, q, r = self.head[a], self.head[b], self.head[c]
        n = unit(np.cross(q - p, r - q))
        frame = lambda d: np.stack([d, n, np.cross(d, n)], axis=1)
        return {"a": np.linalg.norm(q - p), "b": np.linalg.norm(r - q), "upper": frame(unit(q - p)),
            "lower": frame(unit(r - q)), "len": np.linalg.norm(q - p) + np.linalg.norm(r - q)}

    @staticmethod
    def bend(chain: dict, start: np.ndarray, end: np.ndarray, towards: np.ndarray) -> tuple:
        """Two-bone reach. towards: the way the elbow or knee points."""
        line = end - start
        far = min(np.linalg.norm(line), chain["len"] * 0.9995)
        line = unit(line)
        u = unit(towards - line * (towards @ line))
        x = (far ** 2 + chain["a"] ** 2 - chain["b"] ** 2) / (2 * far)
        middle = start + line * x + u * np.sqrt(max(chain["a"] ** 2 - x ** 2, 0))
        n = -np.cross(line, u)
        make = lambda d: np.stack([d, n, np.cross(d, n)], axis=1)
        return (make(unit(middle - start)) @ chain["upper"].T,
            make(unit(start + line * far - middle)) @ chain["lower"].T, middle)

    def trunk(self, p: Pose) -> tuple[dict, dict]:
        """Turns and joint places from the hips up to the head and collar bones."""
        turns = {"hips": p.hips_turn}
        for name, amount in (("spine_1", 0.12), ("spine_2", 0.3), ("spine_3", 0.5), ("spine_4", 0.75), ("chest", 1.0)):
            turns[name] = between(p.hips_turn, p.chest_turn, amount)
        turns["neck_1"] = between(p.chest_turn, p.head_turn, 0.35)
        turns["neck_2"] = between(p.chest_turn, p.head_turn, 0.7)
        turns["head"] = p.head_turn
        hips = p.hips.copy()
        if np.isnan(hips[1]):
            tops = []
            for side in "lr":
                ankle = self.ankle(p, side)[0]
                hip = p.hips_turn @ (self.head[f"thigh_{side}"] - self.head["hips"])
                flat = np.hypot(hips[0] + hip[0] - ankle[0], hips[2] + hip[2] - ankle[2])
                reach = self.legs[side]["len"] * p.leg
                tops.append(ankle[1] + np.sqrt(max(reach ** 2 - flat ** 2, 0.01)) - hip[1])
            hips[1] = min(tops)
        places = {"hips": hips}
        for name in ("spine_1", "spine_2", "spine_3", "spine_4", "chest", "neck_1", "neck_2", "head"):
            self.follow(name, turns, places)
        for side in "lr":
            self.follow(f"clavicle_{side}", turns, places)
        return turns, places

    def follow(self, name: str, turns: dict, places: dict) -> None:
        parent = self.g.parent[name]
        places[name] = places[parent] + turns[parent] @ (self.head[name] - self.head[parent])

    def ankle(self, p: Pose, side: str) -> tuple:
        x, z, yaw, lift = p.feet[side]
        flat = turn("y", yaw if side == "l" else -yaw)
        foot = flat @ turn("z", -lift)
        ankle, ball = self.head[f"foot_{side}"], self.head[f"toes_{side}"]
        # x and z say where the ankle is with the foot flat; lifting the heel pivots on the toes.
        toes = np.array([x, 0, z]) + flat @ (ball - ankle) + U * ankle[1]
        return toes + foot @ (ankle - ball), foot, flat

    def shoulder(self, side: str, turns: dict, places: dict, wrist: np.ndarray) -> tuple:
        """Lets the collar bone move so the arm can reach."""
        base, chest = places[f"clavicle_{side}"], turns["chest"]
        rest = chest @ (self.head[f"upperarm_{side}"] - self.head[f"clavicle_{side}"])
        away = wrist - (base + rest)
        gap = np.linalg.norm(away)
        full = self.arm[side]["len"]
        pull = np.clip((gap / full - 0.80) / 0.25, 0, 1) * 0.30 + np.clip(gap / full - 0.99, 0, 1) * 4
        rise = np.clip(unit(away) @ (chest @ U), 0, 1) * 0.35
        axis = np.cross(unit(rest), unit(away))
        size = np.linalg.norm(axis)
        r = about(axis, min((pull + rise) * size, np.radians(32))) if size > 1e-6 else np.eye(3)
        return r @ chest, base + r @ rest

    def arm_options(self, side: str, start: np.ndarray, wrist: np.ndarray, hand: np.ndarray, chest: np.ndarray,
            swivels: np.ndarray) -> np.ndarray:
        """How uncomfortable each elbow direction is."""
        chain = self.arm[side]
        line = unit(wrist - start)
        a = unit(np.cross(line, chest @ F))
        towards = a * np.cos(swivels)[:, None] + np.cross(line, a) * np.sin(swivels)[:, None]
        posed = [self.bend(chain, start, wrist, u) for u in towards]
        upper, lower, elbow = (np.array(x) for x in zip(*posed))
        rel = np.swapaxes(lower, 1, 2) @ hand
        axis = chain["lower"][:, 0]
        twist = twists_of(rel, axis)
        straight = Rotation.from_rotvec(-axis * twist[:, None]) * Rotation.from_matrix(rel)
        spin = twists_of(chest.T @ upper, chain["upper"][:, 0])
        local = (elbow - start) @ chest
        inside = np.maximum(0, local[:, 2] * (1 if side == "l" else -1) - 0.05) * np.maximum(0, 0.10 - local[:, 0])
        return ((straight.magnitude() / 0.7) ** 2 + (twist / 1.1) ** 4 + (spin / 1.2) ** 4 + 60 * inside
            + 2 * np.maximum(0, local[:, 1] - 0.02))


SWIVELS = np.linspace(0, 2 * np.pi, 72, endpoint=False)


def smoothest(costs: np.ndarray, stiff: float, closed: bool = False) -> np.ndarray:
    """The cheapest path through a (frames, angles) table that doesn't jump about."""
    n = costs.shape[1]
    step = np.abs(np.arange(n)[:, None] - np.arange(n)[None])
    step = np.minimum(step, n - step) * (2 * np.pi / n)
    move = stiff * step ** 2
    total, back = costs[0].copy(), []
    for row in costs[1:]:
        options = total[:, None] + move
        back.append(options.argmin(axis=0))
        total = options.min(axis=0) + row
    path = [int(total.argmin())]
    for b in reversed(back):
        path.append(int(b[path[-1]]))
    angle = np.unwrap(np.array(path[::-1]) * 2 * np.pi / n)
    from scipy.ndimage import gaussian_filter1d
    return gaussian_filter1d(angle, 2.5, mode="wrap" if closed and abs(angle[-1] - angle[0]) < 0.6 else "nearest")


def solve(solver: Solver, poses: list[Pose], loop: bool = False) -> list[dict]:
    """Bones for a whole clip: a list of {"turns": {bone: 3x3}, "hips": place, "club": (butt, axes)}."""
    frames, jobs = [], {"l": [], "r": []}
    for p in poses:
        turns, places = solver.trunk(p)
        for side in "lr":
            if side in p.hold and p.club:
                hand = solver.hands[side]
                hand_turn, grip = hand.place(*p.club)
                wrist = grip + hand_turn @ (solver.head[f"hand_{side}"] - hand.centre)
            else:
                wrist, hand_turn = p.free[side]
            collar, start = solver.shoulder(side, turns, places, wrist)
            turns[f"clavicle_{side}"] = collar
            jobs[side].append((start, wrist, hand_turn, turns["chest"]))
        for side in "lr":
            ankle, foot, flat = solver.ankle(p, side)
            solver.follow(f"thigh_{side}", turns, places)
            knee = unit(0.65 * unit(flat @ F) + 0.35 * unit(p.hips_turn @ F * [1, 0, 1]))
            thigh, shin, _ = solver.bend(solver.legs[side], places[f"thigh_{side}"], ankle, knee)
            turns.update({f"thigh_{side}": thigh, f"shin_{side}": shin, f"foot_{side}": foot, f"toes_{side}": flat})
        frames.append({"turns": turns, "hips": places["hips"], "club": p.club, "places": places})
    for side in "lr":
        chain = solver.arm[side]
        costs = np.array([solver.arm_options(side, *job, SWIVELS) for job in jobs[side]])
        path = smoothest(costs, 14.0, loop)
        for i, (frame, (start, wrist, hand_turn, chest), s) in enumerate(zip(frames, jobs[side], path)):
            line = unit(wrist - start)
            a = unit(np.cross(line, chest @ F))
            b = np.cross(line, a)
            upper, lower, elbow = solver.bend(chain, start, wrist, a * np.cos(s) + b * np.sin(s))
            t = frame["turns"]
            # Skin twists gradually along the arm instead of all at one joint.
            axis = chain["upper"][:, 0]
            spin = twist_of(chest.T @ upper, axis)
            t[f"upperarm_{side}"] = upper @ about(axis, -0.6 * spin)
            t[f"upperarm_twist_{side}"] = upper
            axis = chain["lower"][:, 0]
            twist = twist_of(lower.T @ hand_turn, axis)
            t[f"forearm_{side}"] = lower @ about(axis, 0.25 * twist)
            t[f"forearm_twist_{side}"] = lower @ about(axis, 0.75 * twist)
            t[f"hand_{side}"] = hand_turn
            swing = np.degrees(Rotation.from_matrix(about(axis, -twist) @ lower.T @ hand_turn).magnitude())
            frame.setdefault("check", {})[side] = (round(np.linalg.norm(wrist - start) / chain["len"], 3),
                round(swing), round(np.degrees(twist)), round(np.degrees(spin)))
            p = poses[i]
            gripping = side in p.hold and p.club is not None
            for name, r in solver.hands[side].fingers(1.0 if gripping else p.fingers.get(side, 0.35)).items():
                t[name] = hand_turn @ r
            frame["places"][f"wrist_{side}"], frame["places"][f"elbow_{side}"] = wrist, elbow
    return frames


# ---------------------------------------------------------------- the club

def club_axes(shaft: np.ndarray, face: np.ndarray) -> np.ndarray:
    """Columns: +X to the heel side, +Y down the shaft, +Z out of the back of the face."""
    z = -unit(face - shaft * (face @ shaft))
    return np.stack([np.cross(shaft, z), shaft, z], axis=1)


def in_plane(angle: float, tilt: float) -> np.ndarray:
    """A direction in a swing plane. 0 points at the ball side, 90 away from the target."""
    a, b = np.radians(angle), np.radians(tilt)
    return np.cos(a) * (F * np.cos(b) - U * np.sin(b)) - np.sin(a) * T


def club_at(angle: float, tilt: float, open_: float) -> np.ndarray:
    """Club axes for a place in the swing plane, with the face opened from square to its path."""
    shaft = in_plane(angle, tilt)
    square = -(in_plane(angle + 90, tilt))
    normal = np.cross(square, shaft)
    face = square * np.cos(np.radians(open_)) + normal * np.sin(np.radians(open_))
    if normal @ (F + U) < 0:
        face = square * np.cos(np.radians(open_)) - normal * np.sin(np.radians(open_))
    return club_axes(shaft, face)


def at_ball(club: Club, forward: float, gap: float) -> tuple[np.ndarray, np.ndarray]:
    """The club with its face behind the ball and the hands ahead by some degrees."""
    axes = club_at(forward, club.lie, 0)     # leaning the shaft keeps the face square to the target
    axes = club_axes(axes[:, 1], T)
    sole = np.array([-club.face_out, 0.0, 0.0]) - T * (0.021 + gap)
    return sole - axes[:, 1] * club.length, axes


# ---------------------------------------------------------------- the clips

@dataclass
class Style:
    """What differs between the full, chip and putt set-ups."""
    stance: float                   # between the ankles
    behind: float                   # stance centre behind the ball
    chest: float                    # forward bend
    hang: float                     # degrees the lead arm hangs forward of straight down
    hips: float                     # forward bend of the hips
    leg: float
    flare: tuple = (22, 8)


STYLES = {
    "driver": Style(0.52, 0.17, 30, 21, 17, 0.968),
    "iron": Style(0.42, 0.05, 34, 14, 21, 0.965),
    "chip": Style(0.20, 0.00, 36, 12, 22, 0.965),
    "putt": Style(0.30, 0.04, 42, 10, 26, 0.975),
}


class Swing:
    """Address and swing clips for one kind of club."""

    def __init__(self, solver: Solver, kind: str) -> None:
        self.solver, self.kind = solver, kind
        self.club, self.style = CLUBS[kind], STYLES[kind]
        self.set_up()

    def feet(self, trail_lift: float = 0, trail_yaw: float = 0) -> dict:
        s, half = self.style, self.style.stance / 2
        return {"l": (self.stand, s.behind - half, s.flare[0], 0),
            "r": (self.stand, s.behind + half, s.flare[1] - trail_yaw, trail_lift)}

    def body(self, chest=(0, 0, 0), hips=(0, 0, 0), head=(0, 0, 0), shift=0.0, ahead=0.0, leg=None, lift=0.0, yaw=0.0) -> Pose:
        """A pose from (bend, side, away) angles."""
        return Pose(np.array([self.stand + self.seat + ahead, np.nan, self.style.behind - shift]),
            lean(*hips), lean(*chest), lean(*head), leg or self.style.leg, self.feet(lift, yaw))

    def set_up(self) -> None:
        """Finds how far from the ball to stand so the arms hang and reach the club."""
        s = self.style
        self.butt, self.axes = at_ball(self.club, 0.0 if self.kind != "chip" else 5.0, 0.012)
        self.tilt = {"side": 9.0 if self.kind != "putt" else 2.0}
        self.seat = -0.055 - 0.0012 * s.chest            # hips sit behind the ankles to balance the bend
        low, high = -1.4, -0.3
        for _ in range(20):
            self.stand = (low + high) / 2
            start, wrist = self.arm_line(self.address_pose(), "l")
            hang = np.degrees(np.arctan2(wrist[0] - start[0], start[1] - wrist[1]))
            low, high = (self.stand, high) if hang > s.hang else (low, self.stand)

    def arm_line(self, p: Pose, side: str) -> tuple:
        """Where an arm starts and where its wrist must be."""
        turns, places = self.solver.trunk(p)
        hand = self.solver.hands[side]
        r, grip = hand.place(*p.club)
        wrist = grip + r @ (self.solver.head[f"hand_{side}"] - hand.centre)
        return self.solver.shoulder(side, turns, places, wrist)[1], wrist

    def address_pose(self, breath: float = 0.0, waggle: float = 0.0, look: float = 0.0) -> Pose:
        s = self.style
        p = self.body((s.chest + breath, self.tilt["side"], 2), (s.hips, 1, 0), ((s.chest + 21), 2, look))
        axes = about(U * 0.8 - F * 0.6, np.radians(-waggle)) @ self.axes
        middle = self.butt + self.axes[:, 1] * HANDS_AT
        p.club = (middle - axes[:, 1] * HANDS_AT, axes)
        return p

    def address(self) -> list[Pose]:
        """Three seconds: breathing, one small waggle and a look at the target."""
        times = np.arange(0, 3 + 1e-6, 1 / RATE)
        quiet = self.kind == "putt"
        waggle = track({0: 0, 0.5: 0, 0.8: 9, 1.05: -1, 1.3: 6, 1.6: 0, 3: 0}, times) * (0 if quiet else 1)
        look = track({0: 0, 1.7: 0, 2.05: -34 if quiet else -28, 2.45: -30 if quiet else -26, 2.85: 0, 3: 0}, times)
        breath = 0.5 * np.sin(times / 3 * 2 * np.pi * 1)
        return [self.address_pose(b, w, l) for b, w, l in zip(breath, waggle, look)]

    def swing(self) -> list[Pose]:
        times = np.arange(0, 3 + 1e-6, 1 / RATE)
        return self.putt(times) if self.kind == "putt" else self.full(times)

    def putt(self, times: np.ndarray) -> list[Pose]:
        """Shoulders, arms and putter rock together as one piece."""
        angle = track({0: 0, 0.15: 0.6, 1.0: 13.5, 1.08: 11.6, 1.25: 0, 1.42: -10.5, 1.65: -16, 2.2: -16, 3: -15.5}, times)
        s = self.style
        look = track({0: 0, 1.5: 0, 2.1: -42, 3: -46}, times)
        rest = self.address_pose()
        _, places = self.solver.trunk(rest)
        pivot = (places["neck_1"] + places["chest"]) / 2
        axis = lean(s.chest, 0, 0) @ F                    # out of the chest, so the putter stays on line
        axis = unit(axis * [1, 0.35, 1])
        out = []
        for a, l in zip(angle, look):
            rock = about(axis, -np.radians(a))            # the clubhead goes away from the target first
            p = self.body((s.chest, 0, 0), (s.hips, 1, 0), ((s.chest + 21), 2 - l * 0.12, l))
            p.chest_turn = between(np.eye(3), rock, 0.85) @ rest.chest_turn
            p.club = (pivot + rock @ (self.butt - pivot), rock @ self.axes)
            out.append(p)
        # Rocking about a point swings the head slightly up and past the ball, so bring it back on line.
        return self.meet_ball(out, times, 0.35, 0.3)

    def full(self, times: np.ndarray) -> list[Pose]:
        chip = self.kind == "chip"
        club_keys, tilt_keys, open_keys, arm_keys, arm_tilt, trail_keys, trail_tilt, body = SWINGS[self.kind]
        club_angle, club_tilt, opened = (track(k, times) for k in (club_keys, tilt_keys, open_keys))
        arm, arm_plane = track(arm_keys, times), track(arm_tilt, times)
        trail, trail_plane = track(trail_keys, times), track(trail_tilt, times)
        b = {k: track(v, times) for k, v in body.items()}
        s = self.style
        swap = track({0: 0, 1.27: 0, 1.37: 1, 3: 1}, times)
        fold = track({0: 0, 1.42: 0, 1.75: 1, 3: 1}, times) * (0 if chip else 1)
        out = []
        address = self.address_pose()
        _, places = self.solver.trunk(address)
        middle0 = self.butt + self.axes[:, 1] * HANDS_AT
        lead_reach = np.linalg.norm(middle0 - self.shoulder_spot(address, "l"))
        trail_reach = self.solver.arm["r"]["len"] + 0.055
        for i in range(len(times)):
            p = self.body((s.chest + b["chest_bend"][i], self.tilt["side"] + b["side"][i], 2 + b["chest"][i]),
                (s.hips + b["hips_bend"][i], 1 + b["side"][i] * 0.3, b["hips"][i]),
                ((s.chest + 21) + b["head_bend"][i], 2 + b["head_side"][i], b["head"][i]),
                b["shift"][i], b["ahead"][i], b["leg"][i], b["heel"][i], b["foot"][i])
            lead_m = self.shoulder_spot(p, "l") + in_plane(arm[i], arm_plane[i]) * lead_reach * b["reach"][i]
            trail_m = self.shoulder_spot(p, "r") + in_plane(trail[i], trail_plane[i]) * trail_reach * 0.97
            middle = lead_m * (1 - swap[i]) + trail_m * swap[i]
            if fold[i] > 0:                               # hands end up beside the lead ear
                _, places = self.solver.trunk(p)
                done = places["chest"] + p.chest_turn @ FINISH_HANDS
                middle = middle * (1 - fold[i]) + done * fold[i]
            axes = club_at(club_angle[i], club_tilt[i], opened[i])
            p.club = (middle - axes[:, 1] * HANDS_AT, axes)
            self.within_reach(p)
            out.append(p)
        return self.meet_ball(out, times, 0.30, 0.22)

    def within_reach(self, p: Pose) -> None:
        """Moves the club just enough that neither arm has to stretch."""
        for _ in range(8):
            for side in "lr":
                start, wrist = self.arm_line(p, side)
                away, most = np.linalg.norm(wrist - start), self.solver.arm[side]["len"] * 0.985
                if away > most:
                    p.club = (p.club[0] + (start - wrist) * (1 - most / away), p.club[1])

    def shoulder_spot(self, p: Pose, side: str) -> np.ndarray:
        turns, places = self.solver.trunk(p)
        joint, chest = self.solver.head[f"upperarm_{side}"], self.solver.head["chest"]
        return places["chest"] + turns["chest"] @ (joint - chest)

    def meet_ball(self, poses: list[Pose], times: np.ndarray, before: float, after: float) -> list[Pose]:
        """Nudges the club so it starts at the address pose and strikes the ball exactly at 1.25 s."""
        strike = at_ball(self.club, self.club.lean, 0.0)
        for when, (butt, axes), weight in ((0.0, (self.butt, self.axes), bump(times, 0, 1, 0.45)),
                (1.25, strike, bump(times, 1.25, before * 0.6, after))):
            i = int(round(when * RATE))
            have_butt, have = poses[i].club
            fix = Rotation.from_matrix(axes @ have.T).as_rotvec()
            move = (butt + axes[:, 1] * HANDS_AT) - (have_butt + have[:, 1] * HANDS_AT)
            print(f"  {self.kind} at {when}: moved {np.round(move, 3)} turned {np.degrees(np.linalg.norm(fix)):.1f}")
            for p, w in zip(poses, weight):
                if w > 0:
                    b, a = p.club
                    middle = b + a[:, 1] * HANDS_AT + move * w
                    a = Rotation.from_rotvec(fix * w).as_matrix() @ a
                    p.club = (middle - a[:, 1] * HANDS_AT, a)
        for p in poses:
            self.within_reach(p)
        return poses


FINISH_HANDS = np.array([0.13, 0.20, -0.17])     # from the chest joint, in the chest's own axes

_DOWN = {1.0: 256, 1.05: 244, 1.1: 216, 1.15: 171, 1.1833: 127, 1.2167: 70, 1.25: 0, 1.2833: -66, 1.3167: -112,
    1.35: -146, 1.4: -184, 1.5: -232, 1.65: -268, 1.9: -292, 2.2: -297, 3.0: -292}
_BODY = {
    "chest": {0: 0, 0.33: 26, 0.6: 60, 1.0: 90, 1.06: 86, 1.12: 68, 1.18: 32, 1.25: -16, 1.33: -50, 1.45: -78, 1.7: -100, 2.2: -106, 3: -104},
    "hips": {0: 0, 0.33: 8, 0.6: 24, 1.0: 42, 1.06: 30, 1.12: 10, 1.18: -14, 1.25: -36, 1.33: -52, 1.45: -68, 1.7: -84, 2.2: -89, 3: -88},
    "chest_bend": {0: 0, 0.6: 0, 1.0: -2, 1.15: 2, 1.25: 0, 1.33: -6, 1.45: -16, 1.7: -31, 2.2: -38, 3: -37},
    "hips_bend": {0: 0, 1.0: -1, 1.15: 1, 1.25: -5, 1.45: -12, 1.7: -17, 2.2: -20, 3: -20},
    "side": {0: 0, 0.6: -5, 1.0: -8, 1.1: -3, 1.2: 6, 1.25: 11, 1.35: 17, 1.5: 12, 1.8: 0, 2.2: -4, 3: -4},
    "head": {0: 0, 0.33: 4, 1.0: 18, 1.15: 12, 1.25: 6, 1.33: -4, 1.5: -45, 1.75: -80, 2.2: -88, 3: -88},
    "head_bend": {0: 0, 1.0: -2, 1.25: 0, 1.35: -4, 1.55: -28, 1.85: -44, 2.2: -46, 3: -47},
    "head_side": {0: 0, 1.0: 2, 1.25: 8, 1.4: 17, 1.6: 14, 2.0: 2, 3: 0},
    "shift": {0: 0, 0.33: -0.012, 1.0: -0.02, 1.08: 0.01, 1.18: 0.07, 1.25: 0.10, 1.4: 0.14, 1.7: 0.185, 2.2: 0.20, 3: 0.20},
    "ahead": {0: 0, 1.0: 0, 1.25: 0.02, 1.5: 0.045, 2.2: 0.06, 3: 0.06},
    "leg": {0: 0.965, 1.0: 0.967, 1.12: 0.955, 1.25: 0.978, 1.4: 0.985, 1.7: 0.993, 2.2: 0.994, 3: 0.994},
    "heel": {0: 0, 1.12: 0, 1.2: 9, 1.25: 18, 1.35: 32, 1.6: 58, 1.9: 66, 2.2: 67, 3: 67},
    "foot": {0: 0, 1.15: 0, 1.3: 10, 1.6: 48, 2.0: 58, 3: 58},
    "reach": {0: 1, 3: 1},
}


def _scaled(keys: dict, amount: float) -> dict:
    return {k: v * amount for k, v in keys.items()}


_BACK = {0: 0, 0.12: 14, 0.33: 88, 0.6: 168, 0.85: 226}
_TILT = {0: 56, 0.33: 52, 0.6: 60, 1.0: 60, 1.12: 46, 1.2: 48, 1.25: 56, 1.33: 52, 1.42: 60, 1.6: 85, 1.9: 112, 3: 114}
_OPEN = {0: 0, 0.12: 8, 0.33: 55, 0.6: 80, 1.0: 74, 1.12: 80, 1.18: 68, 1.2167: 38, 1.25: 0, 1.2833: -38, 1.32: -66, 1.4: -84, 1.7: -84, 3: -84}
_ARM = {0: 14, 0.33: 42, 0.6: 90, 1.0: 137, 1.05: 130, 1.1: 111, 1.15: 80, 1.2: 42, 1.25: 6, 1.3: -20, 1.4: -62, 3: -62}
_ARM_TILT = {0: 72, 0.33: 72, 0.6: 72, 1.0: 60, 1.1: 66, 1.2: 76, 1.25: 78, 1.4: 70, 3: 70}
_TRAIL = {0: 20, 1.2: 20, 1.25: -2, 1.3: -36, 1.36: -70, 1.45: -100, 1.6: -115, 3: -120}
_TRAIL_TILT = {0: 72, 1.25: 72, 1.4: 66, 3: 60}

SWINGS = {
    "driver": (_BACK | _DOWN, _TILT, _OPEN, _ARM, _ARM_TILT, _TRAIL, _TRAIL_TILT, _BODY),
    "iron": (_BACK | {0.85: 216} | _DOWN | {1.0: 238, 1.05: 229, 1.1: 206, 1.15: 166},
        {k: v + 6 if k < 1.4 else v for k, v in _TILT.items()}, _OPEN, _ARM | {1.0: 131, 1.05: 125, 1.1: 107}, _ARM_TILT,
        _TRAIL, _TRAIL_TILT, _BODY | {"chest": _BODY["chest"] | {1.0: 86, 1.06: 82}}),
    # A chip: arms and shoulders, little wrist, quiet legs, and a short finish.
    "chip": ({0: 0, 0.2: 8, 0.6: 50, 1.0: 82, 1.06: 78, 1.12: 62, 1.18: 38, 1.25: 0, 1.32: -33, 1.42: -58, 1.65: -76, 2.2: -78, 3: -74},
        {0: 64, 1.0: 62, 1.25: 64, 3: 60}, {0: 0, 0.6: 26, 1.0: 40, 1.12: 32, 1.25: 0, 1.42: -22, 2.2: -30, 3: -30},
        {0: 12, 0.6: 32, 1.0: 50, 1.06: 48, 1.12: 38, 1.18: 24, 1.25: 5, 1.32: -10, 1.42: -24, 1.65: -36, 2.2: -38, 3: -36},
        {0: 74, 3: 74}, {0: 20, 1.2: 20, 1.25: 0, 1.32: -14, 1.42: -28, 1.65: -42, 2.2: -44, 3: -42}, {0: 74, 3: 74},
        {k: _scaled(v, 0.0) for k, v in _BODY.items()} | {
            "chest": {0: 0, 0.6: 15, 1.0: 26, 1.1: 20, 1.25: -8, 1.42: -26, 1.7: -38, 3: -38},
            "hips": {0: 0, 1.0: 7, 1.1: 3, 1.25: -12, 1.42: -22, 1.7: -30, 3: -30},
            "shift": {0: 0, 0.4: 0.012, 1.0: 0.02, 1.25: 0.035, 1.7: 0.05, 3: 0.05},
            "head": {0: 0, 1.3: 0, 1.7: -30, 2.2: -46, 3: -48}, "head_bend": {0: 0, 1.35: 0, 1.8: -14, 3: -18},
            "leg": {0: 0.965, 3: 0.97}, "heel": {0: 0, 1.2: 0, 1.5: 10, 3: 12}, "reach": {0: 1, 3: 1}}),
}


class Standing:
    """Clips where the golfer stands with the club in the lead hand: waiting, pleased and annoyed."""

    def __init__(self, solver: Solver) -> None:
        self.solver = solver
        self.spot = np.array([-0.95, 0, 0.12])

    def pose(self, facing: float, bend: float, away: float, look: np.ndarray, sway: float, leg: float, side: float,
            shaft: np.ndarray, lead: np.ndarray, trail: np.ndarray, trail_reach: np.ndarray, trail_palm: np.ndarray,
            fist: float) -> Pose:
        """lead and trail are wrist places from the shoulder, in arm lengths; directions are the body's own."""
        way = turn("y", -facing)
        feet = {}
        for name, z, yaw in (("l", -0.13, 14), ("r", 0.13, 10)):
            place = self.spot + way @ np.array([0.03 if name == "l" else -0.03, 0, z])
            feet[name] = (place[0], place[2], yaw + (-facing if name == "l" else facing), 0)
        hips = self.spot + way @ np.array([-0.035 + 0.001 * bend, 0, sway])
        p = Pose(np.array([hips[0], np.nan, hips[2]]), way @ lean(bend * 0.3, sway * 60, away * 0.4),
            way @ lean(bend, side - sway * 20, away), way @ lean(*look), leg, feet, hold=("l",), fingers={"r": fist})
        turns, places = self.solver.trunk(p)
        spot = {n: places["chest"] + turns["chest"] @ (self.solver.head[f"upperarm_{n}"] - self.solver.head["chest"])
            for n in "lr"}
        axes = way @ club_axes(unit(shaft), T)
        hand = self.solver.hands["l"]
        wrist = spot["l"] + way @ lead * self.solver.arm["l"]["len"]
        grip = wrist - axes @ hand.hold @ (self.solver.head["hand_l"] - hand.centre)
        p.club = (grip - axes[:, 1] * hand.along, axes)
        p.free = {"r": (spot["r"] + way @ trail * self.solver.arm["r"]["len"],
            self.solver.hands["r"].free_turn(way @ trail_reach, way @ trail_palm))}
        return p

    def clip(self, seconds: float, **keys) -> list[Pose]:
        """keys: {name: {time: value or tuple}}; anything left out stays relaxed."""
        times = np.arange(0, seconds + 1e-6, 1 / RATE)
        rest = {"facing": 0, "bend": 3, "away": 0, "look": (12, 0, 0), "sway": 0, "leg": 0.988, "side": 0,
            "shaft": CARRY, "lead": (0.10, -0.95, -0.17), "trail": DOWN, "trail_reach": (0.15, -1, 0),
            "trail_palm": (0.25, 0, -1), "fist": 0.35}
        tracks = {}
        for name, value in rest.items():
            curve = keys.get(name, {0: value, seconds: value})
            tracks[name] = track({t: np.asarray(v, float) for t, v in curve.items()}, times)
        return [self.pose(**{n: v[i] for n, v in tracks.items()}) for i in range(len(times))]

    def idle(self) -> list[Pose]:
        """Breathes, shifts weight, looks up at the target and back at the ball."""
        breath = {t: 3 + 0.9 * (i % 2) for i, t in enumerate((0, 1, 2, 3, 4, 5, 6, 7, 8))}
        return self.clip(8, bend=breath, sway={0: 0.012, 2.6: 0.020, 4.2: -0.018, 6.4: -0.022, 8: 0.012},
            away={0: 2, 3: -10, 4.6: -12, 6.2: 3, 8: 2},
            look={0: (30, 0, 2), 1.2: (32, 0, 2), 2.2: (4, 2, -58), 4.3: (2, 0, -62), 5.3: (10, 0, -20), 6.4: (34, 0, 4), 8: (30, 0, 2)},
            shaft={0: CARRY, 3: (0.70, -0.70, -0.14), 5: (0.76, -0.62, -0.06), 8: CARRY},
            fist={0: 0.35, 3: 0.25, 5: 0.5, 8: 0.35})

    def celebrate(self) -> list[Pose]:
        """Punches the air twice, then lifts the club to the crowd."""
        high, pull = (0.62, 0.42, 0.06), (0.42, -0.40, 0.20)
        return self.clip(3.6, facing={0: -55, 3.6: -55},
            bend={0: 4, 0.35: 9, 0.6: -4, 0.85: 12, 1.2: 0, 1.45: 9, 2.0: -2, 3.6: 0},
            leg={0: 0.985, 0.35: 0.965, 0.6: 0.992, 0.85: 0.955, 1.2: 0.99, 1.45: 0.97, 2.0: 0.992, 3.6: 0.99},
            look={0: (10, 0, 0), 0.6: (-6, 0, 0), 0.85: (12, 4, 6), 1.2: (0, 0, 0), 1.45: (8, 4, 4), 2.1: (-4, 0, -12),
                2.8: (-2, 0, 22), 3.6: (2, 0, 10)},
            away={0: 0, 0.6: 14, 0.85: -16, 1.2: 6, 1.45: -10, 2.1: 8, 3.6: 6},
            trail={0: DOWN, 0.2: (0.35, -0.70, 0.22), 0.6: high, 0.85: pull, 1.2: (0.60, 0.20, 0.08), 1.45: pull, 2.1: DOWN, 3.6: DOWN},
            trail_reach={0: (0.15, -1, 0), 0.6: (0.25, 1, -0.1), 0.85: (0.65, 0.75, -0.2), 1.45: (0.65, 0.75, -0.2),
                2.1: (0.15, -1, 0), 3.6: (0.15, -1, 0)},
            trail_palm={0: (0.25, 0, -1), 0.6: (-0.7, 0.1, -0.7), 0.85: (-0.6, 0.5, -0.7), 1.45: (-0.6, 0.5, -0.7),
                2.1: (0.25, 0, -1), 3.6: (0.25, 0, -1)},
            fist={0: 0.35, 0.25: 2, 1.6: 2, 2.1: 0.35, 3.6: 0.35},
            lead={0: (0.10, -0.95, -0.17), 1.5: (0.10, -0.95, -0.17), 2.3: (0.55, 0.30, -0.45), 3.0: (0.55, 0.32, -0.45), 3.6: (0.35, -0.50, -0.35)},
            shaft={0: CARRY, 1.5: CARRY, 2.3: (0.25, 0.95, -0.15), 3.0: (0.22, 0.96, -0.18), 3.6: (0.8, 0.35, -0.1)})

    def react_bad(self) -> list[Pose]:
        """Watches it go wrong, drops the head and shakes it, then puts a hand on the hip."""
        hip = (0.10, -0.80, 0.24)
        return self.clip(3.6, facing={0: -55, 3.6: -55}, bend={0: 2, 0.5: -3, 1.0: 13, 1.6: 15, 2.8: 11, 3.6: 9},
            leg={0: 0.988, 0.5: 0.992, 1.0: 0.972, 3.6: 0.98}, side={0: 0, 0.5: 5, 1.1: -2, 3.6: 2},
            sway={0: 0, 1.2: 0.02, 3.6: 0.028},
            look={0: (4, 0, 0), 0.5: (-10, 10, -6), 1.1: (44, 0, 0), 1.45: (46, 0, 22), 1.8: (46, 0, -20), 2.15: (45, 0, 15),
                2.5: (42, 0, -8), 3.0: (34, 0, 0), 3.6: (26, 2, 6)},
            trail={0: DOWN, 0.45: (0.40, -0.72, 0.36), 1.0: DOWN, 1.5: DOWN, 2.2: hip, 3.6: hip},
            trail_reach={0: (0.15, -1, 0), 0.45: (0.75, -0.35, 0.4), 1.0: (0.15, -1, 0), 1.5: (0.15, -1, 0),
                2.2: (0.55, -0.75, -0.35), 3.6: (0.55, -0.75, -0.35)},
            trail_palm={0: (0.25, 0, -1), 0.45: (0.1, 1, -0.2), 1.0: (0.25, 0, -1), 1.5: (0.25, 0, -1),
                2.2: (-0.3, 0.1, -1), 3.6: (-0.3, 0.1, -1)},
            shaft={0: CARRY, 0.45: (0.90, -0.30, -0.25), 1.05: (0.84, -0.53, -0.12), 3.6: (0.82, -0.56, -0.12)})


DOWN = (0.08, -0.95, 0.17)
CARRY = (0.74, -0.66, -0.10)


def expression(seconds: float, keys: dict) -> np.ndarray:
    return track(keys, np.arange(0, seconds + 1e-6, 1 / RATE))


def blinks(seconds: float, at: list) -> np.ndarray:
    times = np.arange(0, seconds + 1e-6, 1 / RATE)
    return np.max([np.clip(1.5 - np.abs(times - t) / 0.055, 0, 1) for t in at], axis=0)


def clip_list(solver: Solver) -> dict:
    """{clip name: (function that makes its poses, whether it loops, face shapes)}"""
    stand = Standing(solver)
    eyes_shut = {0: 0, 0.85: 0, 1.1: 1, 1.6: 1, 1.8: 0, 3.6: 0}
    out = {
        "idle": (stand.idle, True, {"blink": blinks(8, [0.9, 2.0, 4.9, 7.1])}),
        "celebrate": (stand.celebrate, False, {"blink": blinks(3.6, [0.3, 1.9]),
            "smile": expression(3.6, {0: 0, 0.5: 0.7, 0.85: 1, 3.6: 0.85})}),
        "react_bad": (stand.react_bad, False, {"blink": np.maximum(blinks(3.6, [2.7]), expression(3.6, eyes_shut)),
            "grimace": expression(3.6, {0: 0, 0.4: 0.8, 1: 1, 3.6: 0.5})}),
    }
    for kind in CLUBS:
        swing = Swing(solver, kind)
        out[f"address_{kind}"] = (swing.address, True, {"blink": blinks(3, [0.4, 2.0])})
        out[f"swing_{kind}"] = (swing.swing, False, {"blink": blinks(3, [2.0])})
    return out


def save_clip(job: tuple) -> None:
    folder, name = job
    solver = Solver(Golfer())
    make, loop, shapes = clip_list(solver)[name]
    frames = solve(solver, make(), loop)
    report(name, frames)
    (folder / f"{name}.pkl").write_bytes(pickle.dumps((frames, shapes)))


def report(name: str, frames: list[dict]) -> None:
    lines = [f"{name}: arm reach, wrist bend, forearm twist and upper-arm twist (lead / trail)"]
    for t in (0, 0.33, 0.6, 1, 1.1, 1.15, 1.2, 1.25, 1.3, 1.4, 1.5, 1.7, 2.2):
        check = frames[min(int(t * RATE + 0.5), len(frames) - 1)]["check"]
        lines.append(f"  {t:.2f}  " + "  /  ".join(" ".join(f"{float(x):.4g}" for x in check[side]) for side in "lr"))
    print("\n".join(lines), flush=True)


def main() -> None:
    folder = Path(sys.argv[1] if len(sys.argv) > 1 else "/tmp/golfer" + SUFFIX) / "clips"
    folder.mkdir(parents=True, exist_ok=True)
    names = sys.argv[2:] or list(clip_list(Solver(Golfer())))
    with multiprocessing.Pool() as pool:
        pool.map(save_clip, [(folder, n) for n in names], chunksize=1)


if __name__ == "__main__":
    main()
