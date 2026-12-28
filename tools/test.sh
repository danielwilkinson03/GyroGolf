#!/usr/bin/env bash
# All automated tests, or only files whose name contains $1. Fails on any script error.
set -euo pipefail
source "$(dirname "$0")/env.sh"
LOG=$(mktemp)
"$GODOT" --headless --path "$ROOT/game" --import >"$LOG" 2>&1 || { cat "$LOG"; exit 1; }
if grep -E "SCRIPT ERROR|Parse Error" -A3 "$LOG"; then exit 1; fi
"$GODOT" --headless --path "$ROOT/game" -s res://tests/run.gd -- "$@" 2>&1 | tee "$LOG"
if grep -qE "SCRIPT ERROR|Parse Error" "$LOG"; then echo "Script errors above"; exit 1; fi
