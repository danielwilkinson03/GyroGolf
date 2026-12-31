#!/usr/bin/env bash
# A picture of every screen and menu, on the phone and on a TV, and a check for anything cut off,
# overlapping or too small to tap. Look at the pictures.
# Usage: tools/ui_pictures.sh [out-dir] [part of a screen's name]
set -uo pipefail
source "$(dirname "$0")/env.sh"
OUT=$(realpath -m "${1:-$ROOT/build/ui}")
mkdir -p "$OUT/phone" "$OUT/tv"
[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
"$GODOT" --headless --path "$ROOT/game" --import >/dev/null 2>&1
shoot() { # folder size
  timeout 540 xvfb-run -a -s "-screen 0 $2x24" "$GODOT" --path "$ROOT/game" --audio-driver Dummy --resolution "$2" \
    res://tests/ui_pictures.tscn -- "$OUT/$1" "$1" ${3:-}
}
# Half the size of a Pixel 9 Pro. The second time a TV shows the game and the phone is the remote.
shoot phone 540x1205 "${2:-}" & A=$!
shoot tv 540x1205 "${2:-}" & B=$!
wait $A; X=$?
wait $B; Y=$?
exit $((X | Y))
