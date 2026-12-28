"""Makes every sound in game/audio/sounds from physical models, so no sound needs a licence.

    pip install numpy scipy && python3 game/audio/source/make_sounds.py

Needs ffmpeg for the Ogg files. The same code always gives the same sounds. Every file is
normalised to the same peak; how loud each one plays is decided in game_audio.gd.
"""
import subprocess
import wave
import zlib
from pathlib import Path

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt, sosfiltfilt

RATE = 44100
PEAK = 0.7
OUT = Path(__file__).parent.parent / "sounds"
rng = np.random.default_rng(0)


# --- Building blocks ---

def silence(seconds):
    return np.zeros(int(seconds * RATE))


def clock(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def noise(seconds):
    return rng.standard_normal(int(seconds * RATE))


def band(x, low, high, order=2):
    """Keeps low..high Hz. Either end may be None."""
    if low is None:
        sos = butter(order, high, "lowpass", fs=RATE, output="sos")
    elif high is None:
        sos = butter(order, low, "highpass", fs=RATE, output="sos")
    else:
        sos = butter(order, [low, high], "bandpass", fs=RATE, output="sos")
    return sosfilt(sos, x)


def decay(seconds, t60, attack=0.0005):
    """An envelope that rises in `attack` and falls 60 dB in `t60` seconds."""
    t = clock(seconds)
    return np.minimum(t / attack, 1.0) * np.exp(-6.91 * t / t60)


def unit(x):
    return x / (np.abs(x).max() + 1e-12)


def add(base, x, at=0.0, gain=1.0):
    """Mixes x into base at a time, cutting off whatever runs past the end."""
    i = int(at * RATE)
    n = min(len(x), len(base) - i)
    if n > 0:
        base[i:i + n] += gain * x[:n]
    return base


def ring(seconds, modes, contact_ms):
    """A struck object: decaying partials (Hz, level, t60), pushed by a contact lasting contact_ms.
    A longer contact excites the high partials less, which is what makes a soft hit sound soft."""
    t = clock(seconds)
    out = silence(seconds)
    for hz, level, t60 in modes:
        hz *= rng.uniform(0.99, 1.01)
        out += level * rng.uniform(0.8, 1.2) * np.sin(2 * np.pi * hz * t) * np.exp(-6.91 * t / t60)
    push = np.sin(np.pi * np.linspace(0, 1, max(3, int(contact_ms / 1000 * RATE))))
    return fftconvolve(out, push / push.sum())[:len(t)]


def burst(seconds, low, high, t60, attack=0.0005):
    return unit(band(noise(seconds), low, high) * decay(seconds, t60, attack))


def grains(seconds, rate, low, high, grain_ms, envelope):
    """Many tiny clicks at random times: leaves, sand, rain. `envelope` (0..1) sets how dense and loud."""
    n = int(seconds * RATE)
    shape = np.interp(np.arange(n), np.linspace(0, n, len(envelope)), envelope)
    hits = (rng.random(n) < rate / RATE * shape) * rng.exponential(1.0, n) * rng.choice([-1, 1], n) * shape
    grain = rng.standard_normal(int(grain_ms / 1000 * RATE)) * np.exp(-np.linspace(0, 6, int(grain_ms / 1000 * RATE)))
    return unit(band(fftconvolve(hits, grain)[:n], low, high))


def outdoors(x, level=0.05, seconds=0.5, tone=2500):
    """The faint wash of trees and ground answering a sound outside."""
    tail = band(noise(seconds), 200, tone) * decay(seconds, seconds, 0.03)
    wet = unit(fftconvolve(x, tail)) * np.abs(x).max() * level
    wet[:len(x)] += x
    return wet


def pan(x, where, delay_ms=0.5):
    """Mono to stereo, -1 left .. 1 right, by loudness and by which ear hears it first."""
    angle = (where + 1) * np.pi / 4
    late = np.pad(x, (int(abs(where) * delay_ms / 1000 * RATE), 0))[:len(x)]
    return np.stack([np.cos(angle) * (late if where > 0 else x), np.sin(angle) * (late if where < 0 else x)], 1)


def slow_noise(seconds, points_per_second, low, high):
    """A wandering control value that ends where it began, so loops don't jump."""
    count = max(4, int(seconds * points_per_second))
    knots = rng.uniform(low, high, count)
    x = np.arange(int(seconds * RATE)) / RATE * count / seconds
    i = x.astype(int)
    f = (1 - np.cos(np.pi * (x - i))) / 2
    return knots[i % count] * (1 - f) + knots[(i + 1) % count] * f


def loop(make, seconds, fade=2.0):
    """Turns a texture into a seamless loop by folding an extra `fade` seconds back over the start."""
    x = make(seconds + fade)
    n, m = int(seconds * RATE), int(fade * RATE)
    f = np.linspace(0, np.pi / 2, m).reshape(-1, *[1] * (x.ndim - 1))
    head = x[:m] * np.sin(f) + x[n:n + m] * np.cos(f)
    return np.concatenate([head, x[m:n]])


def save(name, x, ogg=False):
    x = x - x.mean(axis=0)
    x = x / np.abs(x).max() * PEAK
    if not name.startswith("loop"):
        end = min(len(x), int(0.01 * RATE))
        x[-end:] *= np.linspace(1, 0, end).reshape(-1, *[1] * (x.ndim - 1))
    pcm = (x * 32767).astype("<i2").tobytes()
    channels = x.ndim
    if ogg:
        subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "s16le", "-ar", str(RATE), "-ac", str(channels), "-i", "-",
                        "-c:a", "libvorbis", "-q:a", "4", "-flags", "+bitexact", "-fflags", "+bitexact",
                        "-serial_offset", "1", OUT / f"{name}.ogg"], input=pcm, check=True)
        return
    with wave.open(str(OUT / f"{name}.wav"), "wb") as f:
        f.setnchannels(channels)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm)


def variants(name, count, make, ogg=False):
    global rng
    for i in range(count):
        # Seeded by name, so changing one sound leaves the others alone.
        rng = np.random.default_rng(zlib.crc32(f"{name}{i}".encode()))
        save(f"{name}_{i + 1}", make(), ogg)


# --- The club on the ball ---

def ball_click(seconds, bright):
    """The ball squashing against the face: a very short crack with a little body."""
    return ring(seconds, [(1150 * bright, 0.7, 0.018), (2300 * bright, 1.0, 0.014), (3900 * bright, 0.8, 0.010), (6100 * bright, 0.4, 0.007)], 0.18) \
        + 0.35 * burst(seconds, 1500, 9000, 0.012, 0.0001)


def strike_driver():
    s = 0.6
    head = ring(s, [(520, 0.35, 0.05), (1240, 0.3, 0.07), (3180, 0.55, 0.16), (4150, 0.6, 0.20), (5260, 0.35, 0.15), (6900, 0.2, 0.09)], 0.22)
    x = unit(ball_click(s, 1.0)) + 0.75 * unit(head) + 0.45 * burst(s, 120, 480, 0.07)
    return outdoors(np.tanh(1.6 * x), 0.10, 0.7)


def strike_wood():
    s = 0.5
    head = ring(s, [(430, 0.5, 0.05), (980, 0.5, 0.05), (2350, 0.5, 0.08), (3400, 0.35, 0.09), (4700, 0.15, 0.06)], 0.28)
    x = unit(ball_click(s, 0.85)) + 0.7 * unit(head) + 0.5 * burst(s, 100, 400, 0.08)
    return outdoors(np.tanh(1.5 * x), 0.08, 0.6)


def strike_iron():
    s = 0.45
    head = ring(s, [(760, 0.4, 0.03), (1900, 0.5, 0.035), (3300, 0.5, 0.05), (5400, 0.25, 0.045)], 0.2)
    x = unit(ball_click(s, 0.95)) + 0.5 * unit(head) + 0.55 * burst(s, 70, 260, 0.09)
    return outdoors(np.tanh(1.4 * x), 0.07, 0.5)


def strike_wedge():
    s = 0.4
    head = ring(s, [(620, 0.5, 0.03), (1500, 0.6, 0.03), (2700, 0.35, 0.03)], 0.35)
    x = 0.8 * unit(ball_click(s, 0.75)) + 0.5 * unit(head) + 0.5 * burst(s, 80, 300, 0.08) + 0.25 * burst(s, 900, 5000, 0.07, 0.004)
    return outdoors(np.tanh(1.2 * x), 0.05, 0.4)


def strike_putter():
    s = 0.2
    return unit(ring(s, [(840, 0.8, 0.030), (1720, 1.0, 0.026), (2950, 0.35, 0.02), (4400, 0.12, 0.012)], 0.55)) + 0.08 * burst(s, 200, 900, 0.03)


def strike_mishit():
    """Added when the ball is caught off centre: a dead clank with no ring."""
    s = 0.3
    return unit(ring(s, [(340, 0.8, 0.05), (690, 1.0, 0.045), (1430, 0.5, 0.03), (2080, 0.3, 0.02)], 0.5)) + 0.3 * burst(s, 100, 700, 0.05)


# --- What the club goes through ---

def lie_turf():
    s = 0.45
    x = burst(s, 50, 200, 0.14, 0.002)
    return add(x, grains(0.35, 900, 700, 5000, 3, [1, 0.5, 0.15, 0.03, 0]), 0.01, 0.45)


def lie_rough():
    s = 0.6
    x = 0.5 * burst(s, 60, 240, 0.12, 0.003)
    x += 0.8 * unit(band(noise(s), 1200, 7000) * decay(s, 0.28, 0.02))
    return add(x, grains(0.55, 1500, 1500, 9000, 2.5, [0.6, 1, 0.5, 0.2, 0.06, 0]), 0, 0.8)


def lie_sand():
    s = 0.9
    x = 0.8 * burst(s, 60, 300, 0.16, 0.002) + 0.9 * unit(band(noise(s), 500, 4500) * decay(s, 0.25, 0.004))
    # The spray falling back.
    return add(x, grains(0.7, 2600, 2000, 10000, 1.2, [0.2, 0.8, 1, 0.6, 0.3, 0.12, 0.03, 0]), 0.12, 0.35)


def lie_path():
    s = 0.35
    return unit(ring(s, [(1900, 0.6, 0.05), (3700, 1.0, 0.07), (5900, 0.8, 0.08), (8100, 0.4, 0.05)], 0.08)) + 0.5 * burst(s, 800, 8000, 0.03)


# --- The swing ---

def whoosh():
    """Shaft and head through the air. Loudest 0.24 s in, about when a normal downswing meets the ball."""
    s = 0.5
    t = clock(s)
    rise = np.exp(-(((t - 0.24) / np.where(t < 0.24, 0.085, 0.07)) ** 2))
    low, mid, high = (band(noise(s), a, b) for a, b in [(250, 600), (600, 1400), (1400, 3200)])
    return (low + mid * rise + 0.8 * high * rise ** 2) * rise


# --- The ball meeting the world ---

def land_turf():
    s = 0.3
    x = burst(s, 60, 230, 0.10, 0.001) + 0.3 * unit(ring(s, [(210, 1, 0.05), (390, 0.5, 0.03)], 1.6))
    return x + 0.22 * burst(s, 700, 3500, 0.04, 0.002)


def land_sand():
    s = 0.5
    x = 0.7 * burst(s, 80, 350, 0.09, 0.001) + 0.8 * burst(s, 700, 5000, 0.10, 0.003)
    return add(x, grains(0.4, 2000, 2500, 10000, 1.2, [0.7, 1, 0.4, 0.15, 0.04, 0]), 0.05, 0.3)


def bubble(hz, t60):
    """A bubble rings and climbs in pitch as it nears the surface."""
    t = clock(t60 * 1.2)
    return np.sin(2 * np.pi * hz * (t + 1.1 * t * t / t60 * 0.25)) * np.exp(-6.91 * t / t60) * np.minimum(t / 0.001, 1)


def land_water():
    s = 1.6
    x = silence(s)
    add(x, burst(0.3, 150, 900, 0.12, 0.002), 0, 0.8)
    add(x, unit(band(noise(0.9), 900, 7000) * decay(0.9, 0.5, 0.025)), 0.01, 0.6)
    add(x, bubble(rng.uniform(260, 340), 0.22), 0.07, 0.7)
    for _ in range(70):
        at = 0.08 + rng.gamma(2.0, 0.14)
        add(x, bubble(np.exp(rng.uniform(np.log(450), np.log(3800))), rng.uniform(0.02, 0.07)), at, rng.uniform(0.03, 0.22) * np.exp(-1.5 * at))
    add(x, grains(1.1, 500, 1800, 9000, 2, [0.1, 0.8, 1, 0.5, 0.2, 0.08, 0]), 0.2, 0.2)
    return outdoors(x, 0.06, 0.5)


def land_tree():
    s = 1.1
    x = silence(s)
    knock = ring(0.25, [(410, 1.0, 0.07), (880, 0.8, 0.05), (1460, 0.5, 0.035), (2300, 0.25, 0.02)], 0.6)
    add(x, unit(knock), 0, 1.0)
    add(x, unit(knock), rng.uniform(0.09, 0.16), 0.3)
    return outdoors(add(x, grains(1.0, 900, 1500, 9000, 4, [0.5, 1, 0.7, 0.45, 0.25, 0.12, 0.05, 0]), 0.01, 0.5), 0.10, 0.5)


def cup():
    """Lip, liner, then the rattle dying at the bottom."""
    s = 0.9
    x = silence(s)
    at, gap, level = 0.0, 0.105, 1.0
    while gap > 0.012 and at < 0.7:
        modes = [(470, 0.8, 0.09), (1120, 1.0, 0.06), (1890, 0.7, 0.045), (3150, 0.3, 0.025)]
        add(x, unit(ring(0.2, modes, 0.45)), at, level)
        at += gap * rng.uniform(0.85, 1.15)
        gap *= 0.74
        level *= 0.72
    return x + 0.08 * burst(s, 100, 300, 0.1)


# --- People ---

def applause(people, seconds):
    out = np.zeros((int((seconds + 0.3) * RATE), 2))
    for _ in range(people):
        # Each person's hands have their own size, speed, place and staying power.
        hz = rng.uniform(700, 1900)
        gap = rng.uniform(0.19, 0.31)
        near = rng.uniform(0.25, 1.0)
        hands = [band(noise(0.06), hz * 0.7, min(hz * 2.4, 6000)) * decay(0.06, rng.uniform(0.015, 0.035), 0.0008) for _ in range(3)]
        line = silence(seconds + 0.3)
        t, stop = rng.uniform(0.0, 0.5), seconds * rng.uniform(0.45, 0.95)
        while t < stop:
            tired = min(1.0, (stop - t) / (seconds * 0.35))
            add(line, hands[rng.integers(3)], t, near * rng.uniform(0.6, 1.0) * (0.25 + 0.75 * tired))
            t += gap * rng.uniform(0.88, 1.12) * (1.25 - 0.25 * tired)
        out += pan(line, rng.uniform(-0.8, 0.8))
    sides = np.stack([outdoors(out[:, i], 0.25, 0.6, 3000) for i in (0, 1)], 1)
    # A few near claps would otherwise set the peak and leave the rest of the crowd too quiet.
    return np.tanh(3.0 * unit(sides))


# --- Birds: each call is a list of notes (start, length, from Hz, to Hz, level, flutter Hz) ---

def notes(calls):
    x = silence(max(c[0] + c[1] for c in calls) + 0.05)
    for at, length, a, b, level, flutter in calls:
        t = clock(length)
        f = t / length
        hz = a * (b / a) ** (f * f * (3 - 2 * f)) * (1 + 0.004 * np.sin(2 * np.pi * 31 * t))
        phase = 2 * np.pi * np.cumsum(hz) / RATE
        tone = np.sin(phase) + 0.12 * np.sin(2 * phase) + 0.04 * np.sin(3 * phase)
        if flutter:
            tone *= 0.55 + 0.45 * np.sin(2 * np.pi * flutter * t)
        add(x, tone * np.sin(np.pi * f) ** 0.6 * level, at)
    return x


def chirps():
    hz, count = rng.uniform(3600, 5200), rng.integers(3, 7)
    return [(i * rng.uniform(0.15, 0.18), 0.07, hz * 1.25, hz * 0.85, rng.uniform(0.6, 1), 0) for i in range(count)]


def two_tone():
    hz = rng.uniform(3300, 4100)
    return [(i * 0.42 + j * 0.2, 0.16, hz * r, hz * r * 0.985, 1, 0) for i in range(rng.integers(2, 4)) for j, r in enumerate((1.0, 0.81))]


def warble():
    out, at = [], 0.0
    for _ in range(rng.integers(7, 13)):
        length = rng.uniform(0.05, 0.16)
        a = rng.uniform(2200, 5200)
        out.append((at, length, a, a * rng.uniform(0.7, 1.4), rng.uniform(0.4, 1), rng.choice([0, 0, 45])))
        at += length + rng.uniform(0.02, 0.09)
    return out


def trill():
    hz = rng.uniform(3800, 5600)
    return [(i * 0.055, 0.042, hz * 1.15, hz * 0.9, 0.35 + 0.65 * np.sin(np.pi * (i + 1) / 20), 0) for i in range(18)]


def whistle():
    hz = rng.uniform(2000, 2600)
    return [(0, 0.32, hz, hz * 1.04, 0.8, 0), (0.4, 0.24, hz * 1.35, hz * 1.3, 1, 0), (0.7, 0.42, hz * 1.12, hz * 0.88, 0.8, 0)]


def dove():
    hz = rng.uniform(470, 540)
    return [(0, 0.28, hz * 0.9, hz, 0.5, 0), (0.36, 0.55, hz * 1.15, hz, 1, 0), (1.15, 0.4, hz, hz * 0.97, 0.8, 0), (1.75, 0.4, hz, hz * 0.96, 0.7, 0)]


BIRDS = [chirps, two_tone, warble, trill, whistle, dove, warble, chirps, trill, two_tone]


def bird(call):
    far = rng.uniform(0.0, 1.0)
    x = notes(call())
    x = band(x, None, 11000 - 5000 * far)
    x = outdoors(np.pad(x, (0, int(0.2 * RATE))), 0.3 + 0.7 * far, 0.9, 6000)
    return pan(x, rng.uniform(-0.85, 0.85))


# --- Weather and night ---

def wind(low, high, whistle_level):
    def make(seconds):
        sides = []
        for _ in range(2):
            x = noise(seconds)
            body = band(x, low, high, 1) * slow_noise(seconds, 0.7, 0.35, 1.0)
            leaves = band(noise(seconds), 1800, 6500, 1) * slow_noise(seconds, 0.9, 0.05, 1.0) ** 2
            sides.append(unit(body) + whistle_level * unit(leaves))
        # Each ear shares part of the other, or it sounds like two separate winds.
        a, b = sides
        return np.stack([a + 0.5 * b, b + 0.5 * a], 1)
    return make


def rain(drops, hiss):
    def make(seconds):
        sides = []
        for _ in range(2):
            bed = band(noise(seconds), 500, 9000, 1) * slow_noise(seconds, 0.5, 0.85, 1.0)
            near = grains(seconds, drops, 900, 8000, 5, [1, 1])
            sides.append(hiss * unit(bed) + 0.6 * near)
        return np.stack(sides, 1)
    return make


def crickets(seconds):
    out = np.zeros((int(seconds * RATE), 2))
    t = clock(seconds)
    for _ in range(9):
        hz, rate, near = rng.uniform(3900, 4900), rng.uniform(1.6, 2.6), rng.uniform(0.15, 1.0)
        phase = (t * rate + rng.random()) % 1.0
        # Three quick wing strokes, then a rest.
        pulses = np.clip(np.sin(2 * np.pi * phase * 9), 0, 1) ** 1.5 * (phase < 1 / 3)
        out += pan(np.sin(2 * np.pi * hz * t) * pulses * near, rng.uniform(-0.9, 0.9))
    return out


def thunder():
    s = 7.0
    x = silence(s)
    for _ in range(9):
        at = rng.gamma(2.0, 0.55)
        length = rng.uniform(1.0, 2.6)
        add(x, unit(band(noise(length), 28, rng.uniform(90, 260)) * decay(length, length, rng.uniform(0.04, 0.3))), at, rng.uniform(0.3, 1.0) * np.exp(-0.25 * at))
    x *= np.minimum(1, np.linspace(s, 0, len(x)) / 2.0)
    return np.stack([x, np.roll(x, int(0.011 * RATE))], 1)


# --- Interface: soft wooden and glassy notes, so they sit with the course ---

def mallet(hz, seconds=0.5, soft=1.2):
    return unit(ring(seconds, [(hz, 1.0, seconds * 0.9), (hz * 2, 0.25, seconds * 0.5), (hz * 3.93, 0.22, seconds * 0.2), (hz * 9.2, 0.05, 0.03)], soft))


def tune(sequence, soft=1.2):
    x = silence(max(at + length for _, at, length, _ in sequence))
    for hz, at, length, level in sequence:
        add(x, mallet(hz, length, soft), at, level)
    return x


D4, A4, B4, D5, E5, FS5, A5, D6 = 293.66, 440.0, 493.88, 587.33, 659.26, 739.99, 880.0, 1174.66

INTERFACE = {
    "ui_tap": lambda: tune([(D6, 0, 0.09, 1)], 0.8),
    "ui_tick": lambda: unit(ring(0.03, [(2600, 1, 0.012), (4100, 0.5, 0.008)], 0.3)),
    "ui_club": lambda: add(unit(ring(0.2, [(2900, 0.7, 0.07), (4700, 1, 0.09), (7100, 0.4, 0.05)], 0.25)), mallet(A5, 0.12), 0, 0.5),
    "ui_turn": lambda: tune([(A4, 0, 0.4, 0.8), (D5, 0.11, 0.5, 1)]),
    "ui_ready": lambda: tune([(D5, 0, 0.25, 1)]),
    "ui_address": lambda: tune([(A5, 0, 0.22, 0.8), (D6, 0.07, 0.35, 1)]),
    "ui_missed": lambda: tune([(A4, 0, 0.3, 1), (D4, 0.12, 0.4, 0.9)], 2.0),
    "ui_penalty": lambda: tune([(D5, 0, 0.35, 0.8), (B4, 0.16, 0.35, 0.8), (FS5 / 2, 0.32, 0.7, 1)], 2.0),
    "ui_notice": lambda: tune([(E5, 0, 0.3, 0.8), (E5, 0.14, 0.4, 1)], 1.6),
    "ui_done": lambda: tune([(D5, 0, 0.35, 0.7), (FS5, 0.09, 0.4, 0.8), (A5, 0.18, 0.7, 1)]),
    "ui_hole": lambda: tune([(D4, 0, 1.4, 0.6), (A4, 0.13, 1.3, 0.7), (D5, 0.26, 1.3, 0.8), (FS5, 0.39, 1.5, 0.9)], 1.6),
    "ui_scorecard": lambda: tune([(A4, 0, 0.7, 0.7), (D5, 0.1, 0.7, 0.8), (E5, 0.2, 1.0, 0.9)]),
    "ui_round_over": lambda: tune([(D4, 0, 1.6, 0.8), (A4, 0.02, 1.6, 0.6), (D5, 0.2, 1.2, 0.8), (FS5, 0.4, 1.2, 0.8), (A5, 0.6, 1.2, 0.9),
                                   (D4, 1.0, 2.6, 0.8), (A4, 1.02, 2.6, 0.7), (FS5, 1.04, 2.6, 0.8), (D6, 1.06, 2.6, 0.9)], 1.4),
}


def main():
    global rng
    OUT.mkdir(exist_ok=True)
    for old in [*OUT.glob("*.wav"), *OUT.glob("*.ogg")]:
        old.unlink()
    for make in [strike_driver, strike_wood, strike_iron, strike_wedge, strike_putter, lie_turf, lie_rough, lie_sand, whoosh, land_turf, land_sand]:
        variants(make.__name__, 3, make)
    for make in [strike_mishit, lie_path, land_tree, cup]:
        variants(make.__name__, 2, make)
    variants("land_water", 2, land_water, ogg=True)
    variants("clap_small", 2, lambda: applause(9, 2.6), ogg=True)
    variants("clap_big", 2, lambda: applause(70, 5.0), ogg=True)
    variants("thunder", 3, thunder, ogg=True)
    for i, call in enumerate(BIRDS):
        rng = np.random.default_rng(100 + i)
        save(f"bird_{i + 1}", bird(call), ogg=True)
    for name, make in INTERFACE.items():
        variants(name, 1, make, ogg=name == "ui_round_over")
    loops = {"breeze": wind(90, 420, 0.25), "gale": wind(110, 800, 0.5), "rain": rain(90, 0.5), "downpour": rain(500, 1.0), "crickets": crickets}
    for i, (name, make) in enumerate(loops.items()):
        rng = np.random.default_rng(200 + i)
        save(f"loop_{name}", loop(make, 24.0), ogg=True)


if __name__ == "__main__":
    main()
