#!/usr/bin/env bash
# On-device smoke test for the phone game (CI runs it on an Android emulator before every release;
# it works on a real phone too):
#   launch -> start menu fully on screen -> tap "Start round" -> hole 1 with READY/mini-map on screen.
# The game logs one GyroGolfSmoke JSON line per milestone with on-screen rectangles in screen pixels.
# Usage: scripts/smoke-android.sh <apk> <out-dir> [adb serial]
set -uo pipefail
APK=$1; OUT=$2; SERIAL=${3:-}
ADB="adb ${SERIAL:+-s $SERIAL}"
mkdir -p "$OUT"
dump_logs() {
  $ADB logcat -d > "$OUT/logcat-$1.txt" 2>/dev/null
  echo "---- crash buffer ----"; $ADB logcat -d -b crash 2>/dev/null | tail -60
  echo "---- game log (first 80 lines, then last 40 perf lines) ----"
  $ADB logcat -d 2>/dev/null | grep -E "GyroGolf(Core|Smoke|JS)|GyroGolf:| godot |AndroidRuntime|FATAL|chromium|Console" | grep -v GyroGolfPerf | head -80
  $ADB logcat -d 2>/dev/null | grep GyroGolfPerf | tail -5
}
fail() {
  echo "SMOKE FAIL: $*"
  $ADB exec-out screencap -p > "$OUT/fail.png" 2>/dev/null
  dump_logs fail
  exit 1
}
wait_stage() { # stage timeout_s -> prints the JSON
  for _ in $(seq "$2"); do
    local line
    line=$($ADB logcat -d | grep "GyroGolfSmoke: " | grep "\"stage\":\"$1\"" | tail -1)
    if [ -n "$line" ]; then echo "${line#*GyroGolfSmoke: }"; return 0; fi
    if $ADB logcat -d -b crash | grep -q "app.gyrogolf"; then return 2; fi
    sleep 1
  done
  return 1
}
field() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2], {}, {'d': d}))" "$1" "$2"; }

$ADB wait-for-device
$ADB install -r "$APK" || fail "install"

# Optional Godot arguments for the run, e.g. SMOKE_ARGS="--rendering-driver opengl3" (emulators whose
# software Vulkan can't run the game). Passed the way Godot's Android activity reads them.
launch() {
  $ADB logcat -c; $ADB logcat -b crash -c 2>/dev/null
  $ADB shell am force-stop app.gyrogolf
  if [ -n "${SMOKE_ARGS:-}" ]; then
    $ADB shell am start -W -n app.gyrogolf/com.godot.game.GodotApp --esa command_line_params "$(echo "$SMOKE_ARGS" | tr ' ' ',')"
  else
    $ADB shell am start -W -n app.gyrogolf/com.godot.game.GodotApp
  fi
}
T0=$(date +%s)
launch || fail "launch"
MENU=$(wait_stage menu 300)
RC=$?
if [ $RC -ne 0 ] && [ -n "${SMOKE_FALLBACK_ARGS:-}" ]; then
  echo "first launch failed (rc=$RC: 2 = app crashed); logs:"; dump_logs first
  echo "retrying with: $SMOKE_FALLBACK_ARGS"
  SMOKE_ARGS="$SMOKE_FALLBACK_ARGS"; T0=$(date +%s); launch
  MENU=$(wait_stage menu 300); RC=$?
fi
[ $RC -eq 0 ] || fail "start menu never appeared (rc=$RC: 1 = timeout / stuck on Starting…, 2 = app crashed)"
echo "menu after $(( $(date +%s) - T0 )) s: $MENU"
$ADB exec-out screencap -p > "$OUT/smoke-menu.png"
[ "$(field "$MENU" "d['ok']")" = "True" ] || fail "start menu not fully on screen: $MENU"

X=$(field "$MENU" "int(d['start']['x'] + d['start']['w'] / 2)")
Y=$(field "$MENU" "int(d['start']['y'] + d['start']['h'] / 2)")
echo "tapping Start round at $X,$Y"
$ADB shell input tap "$X" "$Y"

TURN=$(wait_stage turn 600) || fail "hole 1 never became playable after tapping Start"
echo "hole 1 ready after $(( $(date +%s) - T0 )) s: $TURN"
sleep 3
$ADB exec-out screencap -p > "$OUT/smoke-hole1.png"
[ "$(field "$TURN" "d['ok']")" = "True" ] || fail "hole 1 HUD not fully on screen: $TURN"
$ADB logcat -d -s GyroGolfSmoke GyroGolfCore GyroGolfPerf godot > "$OUT/logcat.txt"
echo "SMOKE PASS"
