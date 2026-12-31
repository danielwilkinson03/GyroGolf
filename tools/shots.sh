#!/usr/bin/env bash
# Pictures and a clip (shots.mp4) of the cameras: flyover, drive, approach, bunker shot, putt. Look at them.
# Usage: [SIZE=1920x1080] tools/shots.sh [out-dir] [shot ...]   Needs xvfb and ffmpeg.
set -euo pipefail
source "$(dirname "$0")/env.sh"
OUT=$(realpath -m "${1:-$ROOT/build/shots}")
shift || true
SHOTS=("$@")
[ $# -gt 0 ] || SHOTS=(flyover drive approach bunker putt)
mkdir -p "$OUT"
[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
"$GODOT" --headless --path "$ROOT/game" --import >/dev/null 2>&1
SIZE=${SIZE:-360x800}                 # an upright phone
export GODOT ROOT OUT SIZE
play() {
  timeout 1500 xvfb-run -a -s "-screen 0 1920x2410x24" "$GODOT" --path "$ROOT/game" --audio-driver Dummy --resolution "$SIZE" \
    --write-movie "$OUT/$1.avi" --fixed-fps 30 res://tests/shots.tscn -- "$OUT" "$1" >"$OUT/$1.log" 2>&1 || true
  if ! grep -q "SHOTS OK" "$OUT/$1.log" || grep -A3 "SCRIPT ERROR" "$OUT/$1.log"; then echo "$1 failed"; cat "$OUT/$1.log"; return 1; fi
}
export -f play
printf '%s\n' "${SHOTS[@]}" | xargs -P 3 -I{} bash -c 'play {}'
printf "file '%s.avi'\n" "${SHOTS[@]}" >"$OUT/list.txt"
ffmpeg -loglevel error -y -f concat -i "$OUT/list.txt" -an -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2" -c:v libx264 -crf 22 -pix_fmt yuv420p "$OUT/shots.mp4"
(cd "$OUT" && rm list.txt "${SHOTS[@]/%/.avi}")
ls "$OUT"
