#!/usr/bin/env bash
# Pictures of the real app (menu, tee, ball in flight, second shot) without a phone. Look at them.
# Usage: [SIZE=1920x1080] tools/screenshots.sh [out-dir]   Needs xvfb and a software Vulkan driver.
set -euo pipefail
source "$(dirname "$0")/env.sh"
OUT=$(realpath -m "${1:-$ROOT/build/screenshots}")
mkdir -p "$OUT"
[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
"$GODOT" --headless --path "$ROOT/game" --import >/dev/null 2>&1
SIZE=${SIZE:-540x1205}                 # an upright phone
timeout 480 xvfb-run -a -s "-screen 0 ${SIZE}x24" "$GODOT" --path "$ROOT/game" --audio-driver Dummy --resolution "$SIZE" \
  res://tests/screenshots.tscn -- "$OUT"
ls -la "$OUT"
