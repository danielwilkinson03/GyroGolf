#!/usr/bin/env bash
# Pictures of the real app (menu, tee, ball in flight, second shot) without a phone. Look at them.
# Usage: tools/screenshots.sh [out-dir]   Needs xvfb and a software Vulkan driver.
set -euo pipefail
source "$(dirname "$0")/env.sh"
OUT=$(realpath -m "${1:-$ROOT/build/screenshots}")
mkdir -p "$OUT"
[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
"$GODOT" --headless --path "$ROOT/game" --import >/dev/null 2>&1
xvfb-run -a -s "-screen 0 1920x1080x24" "$GODOT" --path "$ROOT/game" --audio-driver Dummy --resolution 1920x1080 \
  -s res://tests/screenshots.gd -- "$OUT"
ls -la "$OUT"
