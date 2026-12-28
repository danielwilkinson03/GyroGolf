#!/usr/bin/env bash
# Pictures of the golfer in the game engine, or with "clip" a film of every animation (golfer.mp4). Look at them.
# Usage: tools/golfer_pictures.sh [out-dir] [clip]   Needs xvfb, and ffmpeg for the film.
set -euo pipefail
source "$(dirname "$0")/env.sh"
OUT=$(realpath -m "${1:-$ROOT/build/golfer}")
mkdir -p "$OUT"
[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
"$GODOT" --headless --path "$ROOT/game" --import >/dev/null 2>&1
SCENE=(res://tests/golfer_pictures.tscn -- "$OUT")
run() { xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --path "$ROOT/game" --audio-driver Dummy --resolution 1280x720 "$@"; }
if [ "${2:-}" = clip ]; then
  run --write-movie "$OUT/golfer.avi" --fixed-fps 30 "${SCENE[@]}" clip
  ffmpeg -loglevel error -y -i "$OUT/golfer.avi" -an -c:v libx264 -crf 21 -pix_fmt yuv420p "$OUT/golfer.mp4"
  rm "$OUT/golfer.avi"
else
  run "${SCENE[@]}"
fi
ls "$OUT"
