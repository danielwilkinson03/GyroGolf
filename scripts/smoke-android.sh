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
fail() {
  echo "SMOKE FAIL: $*"
  $ADB exec-out screencap -p > "$OUT/fail.png" 2>/dev/null
  $ADB logcat -d > "$OUT/logcat.txt" 2>/dev/null
  exit 1
}
wait_stage() { # stage timeout_s -> prints the JSON
  for _ in $(seq "$2"); do
    local line
    line=$($ADB logcat -d -s GyroGolfSmoke:I | grep "\"stage\":\"$1\"" | tail -1)
    if [ -n "$line" ]; then echo "${line#*GyroGolfSmoke: }"; return 0; fi
    if $ADB logcat -d -b crash | grep -q "app.gyrogolf"; then return 2; fi
    sleep 1
  done
  return 1
}
field() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2], {}, {'d': d}))" "$1" "$2"; }

$ADB wait-for-device
$ADB install -r "$APK" || fail "install"
$ADB logcat -c
$ADB shell am force-stop app.gyrogolf
T0=$(date +%s)
$ADB shell am start -W -n app.gyrogolf/com.godot.game.GodotApp || fail "launch"

MENU=$(wait_stage menu 300) || fail "start menu never appeared (stuck on Starting…?)"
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
