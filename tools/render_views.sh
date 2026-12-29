#!/usr/bin/env bash
# Pictures of the course only, from typical camera positions and in different weather. Look at them.
# Usage: [SIZE=1920x1080] [DATE=2026-10-25,...] tools/render_views.sh out-dir [views|all] [weather,...] [course file] [hole]
# See game/tests/render_views.gd.
set -euo pipefail
source "$(dirname "$0")/env.sh"
OUT=$(realpath -m "$1")
mkdir -p "$OUT"
[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
SIZE=${SIZE:-1280x720}
timeout ${LIMIT:-280} xvfb-run -a -s "-screen 0 ${SIZE}x24" "$GODOT" --path "$ROOT/game" --audio-driver Dummy --resolution "$SIZE" \
  res://tests/render_views.tscn -- "$OUT" "${2:-all}" "${3:-partly}" "${4:-}" "${5:-1}"
