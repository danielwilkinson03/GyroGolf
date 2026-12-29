#!/usr/bin/env bash
# All automated tests, or only files whose name contains $1. Each file runs on its own, several at
# once. Fails on any script error.
set -euo pipefail
source "$(dirname "$0")/env.sh"
LOGS=$(mktemp -d)
"$GODOT" --headless --path "$ROOT/game" --import >"$LOGS/import" 2>&1 || { cat "$LOGS/import"; exit 1; }
if grep -E "SCRIPT ERROR|Parse Error" -A3 "$LOGS/import"; then exit 1; fi

run_file() {
  local name=$1 log=$LOGS/$1.log ok=1 start=$SECONDS
  # Its own user:// folder, so files that run side by side can't change each other's saves.
  XDG_DATA_HOME="$LOGS/$name" "$GODOT" --headless --path "$ROOT/game" -s res://tests/run.gd -- "$name" >"$log" 2>&1 || ok=
  if grep -qE "SCRIPT ERROR|Parse Error" "$log"; then ok=; fi
  if [ -n "$ok" ]; then
    echo "ok   $name: $(tail -n 50 "$log" | grep -E '^[0-9]+ tests,'), $((SECONDS - start)) s"
  else
    echo "FAIL $name"; cat "$log"; return 1
  fi
}
export -f run_file; export GODOT ROOT LOGS
find "$ROOT/game/tests" -name "test_*${1:-}*.gd" ! -name test_case.gd -printf '%f\n' | sort |
  xargs -P "$(nproc)" -I{} bash -c 'run_file {}' && echo "ALL TESTS PASSED" || { echo "TESTS FAILED"; exit 1; }
