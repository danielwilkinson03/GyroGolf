"""Makes the background music in game/audio/music from public-domain (CC0) recordings.

    pip install requests && python3 game/audio/source/make_music.py

Needs ffmpeg. The pieces come from the Free Music Archive, through a public copy that records each
one's licence; the script stops if a piece is not labelled CC0. LICENSES/ASSETS.md lists them.
Their order here is their number in the game: keep Music.PIECES the same as the length of the list.
"""
import json
import re
import subprocess
from pathlib import Path

import requests

OUT = Path(__file__).resolve().parent.parent / "music"
CACHE = Path.home() / ".cache/gyrogolf-music"
SOURCE = "https://huggingface.co/datasets/Lucasgitguy-co/FMA-CC0-Text-to-Music/resolve/main/"
CC0 = "http://creativecommons.org/publicdomain/zero/1.0/"
LOUDNESS = -20.0  # LUFS
PIECES = [152647, 133438, 152615, 65669, 152296, 133442, 152618, 152297]


def main() -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(exist_ok=True)
    listed = [json.loads(line) for line in requests.get(SOURCE + "metadata.jsonl", timeout=60).text.splitlines()]
    known = {d["fma_track_id"]: d for d in listed}
    for i, track in enumerate(PIECES, 1):
        piece = known[track]
        if piece["license_url"] != CC0:
            raise SystemExit(f"{track} is not CC0")
        path = CACHE / f"{track}.mp3"
        if not path.exists():
            r = requests.get(SOURCE + piece["file_name"], timeout=120)
            r.raise_for_status()
            path.write_bytes(r.content)
        heard = subprocess.run(["ffmpeg", "-i", str(path), "-af", "ebur128", "-f", "null", "-"], capture_output=True, check=True).stderr.decode()
        gain = LOUDNESS - float(re.findall(r"I:\s+(-?[\d.]+) LUFS", heard)[-1])
        end = piece["duration_s"]
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(path), "-map", "0:a", "-map_metadata", "-1", "-ar", "44100", "-ac", "2",
            "-af", f"volume={gain}dB,alimiter=limit=0.89:level=false,afade=t=in:d=0.3,afade=t=out:st={end - 4}:d=4",
            "-c:a", "libvorbis", "-q:a", "2", str(OUT / f"music_{i}.ogg")], check=True)
        print(i, piece["artist"], "-", piece["title"], f"{gain:+.1f} dB")


if __name__ == "__main__":
    main()
