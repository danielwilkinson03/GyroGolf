#!/usr/bin/env bash
# Films a replay with the game's own video code: replay.mp4 with sound, and its frames. Look at them.
# Usage: tools/replay_pictures.sh out-dir [drive|approach|putt] [angle] [slow|normal] [every nth frame] [height]
# Every frame at full size takes hours without a graphics chip, hence the last two. The angles are
# listed in game/stage/replay_director.gd. Needs xvfb and ffmpeg.
set -euo pipefail
source "$(dirname "$0")/env.sh"
OUT=$(realpath -m "$1"); SHOT=${2:-drive}; ANGLE=${3:-highlight}; SPEED=${4:-normal}; EVERY=${5:-10}; HEIGHT=${6:-360}
mkdir -p "$OUT"
rm -f "$OUT"/[0-9][0-9][0-9][0-9].jpg
[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
xvfb-run -a -s "-screen 0 640x360x24" "$GODOT" --path "$ROOT/game" --audio-driver Dummy --resolution 640x360 \
  res://tests/replay_pictures.tscn -- "$OUT" "$SHOT" "$ANGLE" "$SPEED" "$EVERY" "$HEIGHT" >"$OUT/log" 2>&1 || true
if ! grep -q "REPLAY PICTURES OK" "$OUT/log" || grep -A3 "SCRIPT ERROR" "$OUT/log"; then tail -30 "$OUT/log"; echo FAILED; exit 1; fi
ffmpeg -loglevel error -y -framerate "30/$EVERY" -i "$OUT/%04d.jpg" -f f32le -ar "$(cat "$OUT/rate")" -ac 2 -i "$OUT/sound.f32" \
  -c:v libx264 -crf 20 -pix_fmt yuv420p -r 30 -c:a aac -b:a 160k -movflags +faststart "$OUT/replay.mp4"
rm "$OUT/sound.f32" "$OUT/rate"
ls "$OUT" | tail -3
