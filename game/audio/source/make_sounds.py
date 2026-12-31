"""Makes every sound in game/audio/sounds from real recordings.

    pip install numpy scipy pyarrow requests && python3 game/audio/source/make_sounds.py

Needs ffmpeg. Every recording is a Freesound clip its author released under CC0 (public domain).
They are fetched once from a public copy of Freesound into ~/.cache/gyrogolf-sounds, and the
script stops if the copy does not label a clip CC0. LICENSES/ASSETS.md lists them for people.
How loud each sound plays is decided in game_audio.gd.
"""
import io
import os
import subprocess
import wave
from fractions import Fraction
from pathlib import Path

import numpy as np
import pyarrow.parquet as pq
import requests
from scipy.signal import butter, resample_poly, sosfiltfilt

RATE = 44100
OUT = Path(__file__).parent.parent / "sounds"
CACHE = Path.home() / ".cache/gyrogolf-sounds"
COPY = "https://huggingface.co/datasets/benjamin-paine/freesound-laion-640k/resolve/main/data/"
CC0 = 0

# Freesound id -> where the copy keeps it: file, row group, row.
CLIPS = {
    75203: ("test-00038-of-00123", 2, 8), 75204: ("train-01286-of-01352", 0, 71), 75205: ("train-01116-of-01352", 3, 27),
    75206: ("train-01028-of-01352", 0, 96), 75207: ("test-00113-of-00123", 3, 21), 75209: ("test-00021-of-00123", 0, 74),
    75210: ("train-01157-of-01352", 3, 25), 75212: ("train-00754-of-01352", 0, 72), 75218: ("train-00014-of-01352", 0, 64),
    21877: ("train-00751-of-01352", 1, 48), 622414: ("train-00425-of-01352", 1, 26), 622415: ("train-01099-of-01352", 0, 79),
    620196: ("train-00347-of-01352", 2, 26), 408260: ("train-00829-of-01352", 2, 94), 119451: ("train-01131-of-01352", 2, 88),
    408261: ("train-01037-of-01352", 3, 8), 479962: ("train-00890-of-01352", 1, 17), 593482: ("train-00254-of-01352", 1, 33),
    319222: ("train-00833-of-01352", 3, 7), 319229: ("test-00018-of-00123", 3, 48), 150490: ("test-00046-of-00123", 1, 54),
    570976: ("train-01054-of-01352", 0, 37), 570972: ("train-01102-of-01352", 2, 95), 570966: ("train-00645-of-01352", 1, 54),
    327894: ("train-00359-of-01352", 2, 29), 330646: ("train-00897-of-01352", 3, 22), 422590: ("train-00721-of-01352", 2, 48),
    543508: ("train-00474-of-01352", 0, 84), 586185: ("train-00440-of-01352", 2, 4), 505168: ("train-00288-of-01352", 0, 34),
    340307: ("train-00409-of-01352", 0, 46), 321477: ("train-00734-of-01352", 1, 66), 544365: ("train-01077-of-01352", 0, 45),
    164593: ("train-00240-of-01352", 1, 6), 164595: ("train-00443-of-01352", 1, 23), 164596: ("train-00379-of-01352", 2, 74),
    98451: ("train-00278-of-01352", 3, 16), 504459: ("train-00102-of-01352", 1, 66), 406281: ("test-00065-of-00123", 1, 97),
    479967: ("train-00515-of-01352", 0, 71), 480682: ("test-00033-of-00123", 3, 96),
    562249: ("test-00065-of-00123", 1, 77), 574404: ("test-00038-of-00123", 2, 64), 616963: ("test-00054-of-00123", 2, 56),
    574550: ("test-00121-of-00123", 3, 80), 81793: ("test-00029-of-00123", 1, 1), 399275: ("train-00519-of-01352", 0, 97),
    527500: ("test-00006-of-00123", 1, 78), 522298: ("test-00096-of-00123", 3, 47), 392485: ("test-00007-of-00123", 1, 95),
    572428: ("test-00036-of-00123", 2, 25), 373577: ("test-00069-of-00123", 2, 37), 373578: ("test-00052-of-00123", 1, 5),
    373586: ("test-00058-of-00123", 1, 19), 503273: ("train-00074-of-01352", 2, 1), 531851: ("test-00113-of-00123", 0, 54),
    57918: ("train-00118-of-01352", 1, 23), 629852: ("test-00106-of-00123", 3, 78),
    88530: ("train-00186-of-01352", 2, 86), 324890: ("train-00297-of-01352", 0, 60), 397434: ("test-00104-of-00123", 2, 42),
    400586: ("train-00384-of-01352", 1, 78),
}

# One hit each: (clip, seconds where it happens, seconds to keep, keep only above this many Hz).
HITS = {
    "strike_driver": [(75206, 0.11, 0.45, 30), (75209, 0.055, 0.28, 30), (75212, 0.095, 0.5, 30)],
    "strike_wood": [(75207, 0.075, 0.33, 30), (75210, 0.04, 0.26, 30), (75218, 0.055, 0.35, 30)],
    "strike_iron": [(75203, 0.06, 0.34, 30), (75204, 0.03, 0.17, 30), (75205, 0.05, 0.25, 30)],
    "strike_wedge": [(622415, 0.74, 0.3, 30), (622414, 1.765, 0.3, 30), (21877, 1.02, 0.3, 30)],
    "strike_putter": [(408260, 1.195, 0.4, 60), (408260, 2.205, 0.4, 60), (119451, 0.59, 0.4, 60)],
    "strike_mishit": [(620196, 1.095, 0.3, 60), (622414, 0.54, 0.3, 60)],
    "lie_turf": [(319222, 0.28, 0.35, 50), (319229, 0.34, 0.35, 50), (150490, 31.485, 0.4, 50)],
    "lie_sand": [(586185, 8.545, 0.7, 60), (586185, 15.02, 0.7, 60), (586185, 11.39, 0.7, 60)],
    "land_turf": [(570976, 0.045, 0.35, 50), (570972, 0.11, 0.4, 50), (570966, 0.05, 0.35, 50)],
    "land_sand": [(505168, 17.66, 0.5, 60), (586185, 34.975, 0.6, 60), (340307, 0.455, 0.6, 60)],
    "land_water": [(164596, 0.53, 1.6, 50), (164595, 0.91, 1.6, 50), (164593, 0.13, 1.4, 50), (98451, 0.06, 1.8, 50)],
    "cup": [(593482, 1.045, 0.9, 80), (593482, 4.345, 0.8, 80), (593482, 9.795, 1.0, 80)],
    "flag": [(57918, 0.005, 0.45, 150)],
    "ui_club": [(408261, 22.855, 0.5, 150)],
    "ui_tap": [(503273, 0.005, 0.2, 80)],
    "ui_tick": [(531851, 0.0, 0.07, 150)],
}
# Two hits heard as one: a list of (hit, loudness) for each take.
RUSTLE_A, RUSTLE_B, RUSTLE_C = (327894, 0.05, 0.5, 300), (330646, 0.0, 0.5, 300), (422590, 23.8, 0.5, 300)
LEAVES = (543508, 0.36, 1.1, 300)
MIXES = {
    "lie_rough": [[(RUSTLE_A, 0.8), (HITS["lie_turf"][0], 0.6)], [(RUSTLE_B, 0.8), (HITS["lie_turf"][1], 0.6)], [(RUSTLE_C, 0.8), (HITS["lie_turf"][2], 0.6)]],
    "lie_path": [[((321477, 0.01, 0.35, 150), 1.0)], [((544365, 0.415, 0.2, 150), 0.7), ((321477, 0.01, 0.35, 150), 0.6)]],
    "land_tree": [[((504459, 0.05, 0.5, 80), 0.8), (LEAVES, 0.4)], [((406281, 0.0, 0.28, 80), 0.8), (LEAVES, 0.4), (RUSTLE_B, 0.25)]],
}
WHOOSHES = [(479962, 1.66), (479962, 12.06), (479962, 21.285), (479962, 31.68)]
# Longer pieces: (clip, from, to, keep only above this many Hz).
PIECES = {
    "clap_small": [(479967, 0.3, 5.4, 120), (479967, 8.7, 13.6, 120)],
    "clap_big": [(629852, 12.0, 21.5, 120), (480682, 0.0, 7.5, 120)],
    "bird": [(616963, 1.6, 6.6, 1500), (616963, 16.6, 20.4, 1500), (574404, 1.7, 5.4, 1200), (574404, 13.7, 17.5, 1200), (574404, 32.6, 37.3, 1200)],
    "crowd_roar": [(400586, 2.6, 7.3, 150), (397434, 1.2, 8.5, 150)],
    "crowd_groan": [(324890, 0.75, 4.2, 120), (324890, 6.2, 9.6, 120)],
    "thunder": [(392485, 1.5, 14.0, 25), (572428, 2.5, 14.0, 25), (572428, 26.5, 39.0, 25)],
}
LOOP_SECONDS = 36.0
LOOP_FADE = 4.0
# (clip, start, keep only above this many Hz).
LOOPS = {
    "breeze": (574550, 30.0, 80), "gale": (81793, 20.0, 80), "rain": (399275, 4.0, 100), "downpour": (527500, 24.0, 60),
    "crickets": (522298, 100.0, 400), "birds": (562249, 18.0, 500), "crowd": (88530, 30.0, 150),
}

# Notes on a real marimba: Freesound clip and the pitch it was measured at.
MARIMBA = [(373577, 247.25), (373586, 782.9), (373578, 987.75)]
D4, A4, B4, D5, E5, FS5, A5, D6 = 293.66, 440.0, 493.88, 587.33, 659.26, 739.99, 880.0, 1174.66
# (pitch, start, loudness)
TUNES = {
    "ui_turn": [(A4, 0, 0.8), (D5, 0.12, 1)],
    "ui_ready": [(D5, 0, 1)],
    "ui_address": [(A5, 0, 0.8), (D6, 0.08, 1)],
    "ui_missed": [(A4, 0, 1), (D4, 0.14, 0.9)],
    "ui_penalty": [(D5, 0, 0.8), (B4, 0.17, 0.8), (FS5 / 2, 0.34, 1)],
    "ui_notice": [(E5, 0, 0.8), (E5, 0.15, 1)],
    "ui_done": [(D5, 0, 0.7), (FS5, 0.1, 0.8), (A5, 0.2, 1)],
    "ui_hole": [(D4, 0, 0.7), (A4, 0.14, 0.75), (D5, 0.28, 0.85), (FS5, 0.42, 0.9)],
    "ui_scorecard": [(A4, 0, 0.7), (D5, 0.11, 0.8), (E5, 0.22, 0.9)],
    "ui_round_over": [(D4, 0, 0.8), (A4, 0.02, 0.6), (D5, 0.2, 0.8), (FS5, 0.4, 0.8), (A5, 0.6, 0.9),
                      (D4, 1.0, 0.8), (A4, 1.02, 0.7), (FS5, 1.04, 0.8), (D6, 1.06, 0.9)],
}


# --- Getting the recordings ---

class RemoteFile(io.RawIOBase):
    """Reads parts of a file on the web, so one clip does not cost a 500 MB download."""

    def __init__(self, url):
        self.url, self.at = url, 0
        self.size = int(self._get("bytes=-8").headers["content-range"].split("/")[-1])

    def _get(self, span):
        reply = requests.get(self.url, headers={"Range": span}, timeout=300)
        reply.raise_for_status()
        return reply

    def readable(self):
        return True

    def seekable(self):
        return True

    def tell(self):
        return self.at

    def seek(self, offset, whence=0):
        self.at = [0, self.at, self.size][whence] + offset
        return self.at

    def read(self, count=-1):
        end = self.size if count < 0 else min(self.size, self.at + count)
        if end <= self.at:
            return b""
        data = self._get(f"bytes={self.at}-{end - 1}").content
        self.at = end
        return data


def fetch(clip):
    found = list(CACHE.glob(f"{clip}.*"))
    if found:
        return found[0]
    file, group, row = CLIPS[clip]
    print("fetching", clip, flush=True)
    table = pq.ParquetFile(RemoteFile(f"{COPY}{file}.parquet")).read_row_group(group, columns=["freesound_id", "license", "audio"])
    if table["freesound_id"][row].as_py() != clip or table["license"][row].as_py() != CC0:
        raise SystemExit(f"clip {clip} is not where expected, or is not CC0")
    audio = table["audio"][row].as_py()
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / f"{clip}{os.path.splitext(audio['path'])[1]}"
    path.write_bytes(audio["bytes"])
    return path


def cut(clip, start, seconds, above):
    """Part of a recording in stereo, without the rumble below `above` Hz. Silence where it runs out."""
    pcm = subprocess.run(["ffmpeg", "-v", "error", "-i", fetch(clip), "-f", "f32le", "-ac", "2", "-ar", str(RATE), "-"], capture_output=True, check=True).stdout
    x = np.frombuffer(pcm, "<f4").reshape(-1, 2).astype(float)
    x = sosfiltfilt(butter(2, above, "highpass", fs=RATE, output="sos"), x, axis=0)
    first, count = int(start * RATE), int(seconds * RATE)
    x = x[max(first, 0):first + count]
    return np.pad(x, ((max(-first, 0), 0), (0, 0)))[:count] if first < 0 else np.pad(x, ((0, count - len(x)), (0, 0)))


# --- Shaping ---

def unit(x):
    return x / np.abs(x).max()


def fade(x, fade_in, fade_out):
    n, m = max(1, int(fade_in * RATE)), max(1, int(fade_out * RATE))
    x = x.copy()
    x[:n] *= np.linspace(0, 1, n)[:, None]
    x[-m:] *= (np.cos(np.linspace(0, np.pi, m))[:, None] + 1) / 2
    return x


def hit(clip, at, seconds, above):
    """One strike in mono, starting 4 ms before it is loudest so it is heard the moment it is played."""
    x = cut(clip, at - 0.03, seconds + 0.09, above).mean(axis=1, keepdims=True)
    loud = np.abs(x[:int(0.09 * RATE)])
    begin = max(0, int(np.argmax(loud > 0.5 * loud.max())) - int(0.004 * RATE))
    x = x[begin:begin + int(seconds * RATE)]
    return unit(fade(x, 0.002, seconds * 0.3))


def mix(parts):
    out = np.zeros((max(len(x) for x, _ in parts), 1))
    for x, level in parts:
        out[:len(x)] += x * level
    return unit(out)


def whoosh(clip, at):
    """Loudest 0.24 s in, about when a normal downswing meets the ball."""
    x = cut(clip, at - 0.5, 1.2, 150).mean(axis=1, keepdims=True)
    smooth = np.convolve(np.abs(x[:, 0]), np.ones(1000) / 1000, "same")
    begin = max(0, int(np.argmax(smooth)) - int(0.24 * RATE))
    return unit(fade(x[begin:begin + int(0.5 * RATE)], 0.1, 0.15))


def loop(clip, start, above):
    """A seamless loop: the end is folded back over the beginning."""
    x = cut(clip, start, LOOP_SECONDS + LOOP_FADE, above)
    n, m = int(LOOP_SECONDS * RATE), int(LOOP_FADE * RATE)
    f = np.linspace(0, np.pi / 2, m)[:, None]
    x = np.concatenate([x[:m] * np.sin(f) + x[n:n + m] * np.cos(f), x[m:n]])
    # Steady sounds are matched by loudness, not peak, so one stray crackle can't make a loop quiet.
    return np.tanh(x / np.sqrt((x ** 2).mean()) * 0.12)


def tune(notes):
    out = np.zeros((int((max(at for _, at, _ in notes) + 0.9) * RATE), 1))
    for pitch, at, level in notes:
        clip, recorded = min(MARIMBA, key=lambda m: abs(np.log(m[1] / pitch)))
        ratio = Fraction(recorded / pitch).limit_denominator(200)
        x = hit(clip, first_sound(clip), 1.2, 100)
        x = resample_poly(x, ratio.numerator, ratio.denominator, axis=0)[:int(0.9 * RATE)]
        begin = int(at * RATE)
        out[begin:begin + len(x)] += fade(x, 0.001, 0.4)[:len(out) - begin] * level
    return unit(out)


def first_sound(clip):
    x = np.abs(cut(clip, 0, 2.0, 100)).max(axis=1)
    return float(np.argmax(x > 0.5 * x.max())) / RATE


# --- Saving ---

def save(name, x, peak=0.7):
    pcm = (x * peak * 32767).astype("<i2").tobytes()
    channels = x.shape[1]
    if len(x) > 1.5 * RATE:
        subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "s16le", "-ar", str(RATE), "-ac", str(channels), "-i", "-",
                        "-c:a", "libvorbis", "-q:a", "5", "-flags", "+bitexact", "-fflags", "+bitexact",
                        "-serial_offset", "1", OUT / f"{name}.ogg"], input=pcm, check=True)
        return
    with wave.open(str(OUT / f"{name}.wav"), "wb") as f:
        f.setnchannels(channels)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm)


def main():
    OUT.mkdir(exist_ok=True)
    for old in [*OUT.glob("*.wav"), *OUT.glob("*.ogg")]:
        old.unlink()
    for name, takes in HITS.items():
        for i, take in enumerate(takes, 1):
            save(f"{name}_{i}", hit(*take))
    for name, takes in MIXES.items():
        for i, parts in enumerate(takes, 1):
            save(f"{name}_{i}", mix([(hit(*h), level) for h, level in parts]))
    for i, take in enumerate(WHOOSHES, 1):
        save(f"whoosh_{i}", whoosh(*take))
    for name, takes in PIECES.items():
        for i, (clip, start, end, above) in enumerate(takes, 1):
            save(f"{name}_{i}", unit(fade(cut(clip, start, end - start, above), 0.15, min(2.5, (end - start) * 0.3))))
    for name, notes in TUNES.items():
        save(f"{name}_1", tune(notes))
    for name, source in LOOPS.items():
        save(f"loop_{name}", loop(*source), 1.0)


if __name__ == "__main__":
    main()
