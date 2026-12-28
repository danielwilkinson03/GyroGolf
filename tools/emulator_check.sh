#!/usr/bin/env bash
# Opens the app on a running Android emulator and lets it play the first hole by itself.
# Usage: tools/emulator_check.sh <apk> <out-dir>. Saves pictures; a person or Claude must look at them.
# No pipefail: grep -q stops reading early, which would make a match look like a failure.
set -u
APK=$1; OUT=$2; APP=app.gyrogolf.play
mkdir -p "$OUT"

fail() {
  echo "EMULATOR CHECK FAILED: $*"
  adb exec-out screencap -p >"$OUT/failed.png"
  adb logcat -d >"$OUT/logcat.txt"
  adb logcat -d -b crash | tail -60
  grep -E " godot |AndroidRuntime|ActivityTaskManager|ANR in" "$OUT/logcat.txt" | tail -80
  # The log is the only thing every checker can reach, so the last screen goes in it too.
  python3 - "$OUT/failed.png" <<'P'
import base64, io, sys
from PIL import Image
small = io.BytesIO()
Image.open(sys.argv[1]).convert("RGB").resize((800, 360)).save(small, "JPEG", quality=60)
print("failed.jpg as base64:", base64.b64encode(small.getvalue()).decode())
P
  exit 1
}
wait_for() { # stage seconds
  for _ in $(seq "$2"); do
    adb logcat -d -s godot | grep -q "AUTOPLAY $1" && return
    adb logcat -d -b crash | grep -q "$APP" && fail "the app crashed before '$1'"
    sleep 1
  done
  fail "never reached '$1' in $2 seconds"
}
picture() { # name. The app must be what is on the screen, with no pop-up over it.
  local focus
  for _ in $(seq 45); do # the emulator is slow to bring a window to the front
    focus=$(adb shell dumpsys window | grep mCurrentFocus)
    case $focus in *"$APP"*) break ;; esac
    sleep 1
  done
  adb exec-out screencap -p >"$OUT/$1.png"
  case $focus in *"$APP"*) ;; *) fail "something else covers the app at '$1': $focus" ;; esac
}

adb wait-for-device
# Godot ignores start-up arguments sent to the launcher entry. The activity behind it takes them, and only root may open it.
adb root; sleep 3; adb wait-for-device
adb shell settings put secure immersive_mode_confirmations confirmed
adb install -r "$APK" || fail "could not install"
adb logcat -c
# The emulator's software Vulkan stops drawing after a few frames, so the app runs on OpenGL here.
# This checks that the app works on Android; tools/screenshots.sh checks the real Vulkan picture.
adb shell am start -W -n "$APP/com.godot.game.GodotApp" --esa command_line_params "--rendering-method,gl_compatibility,--,--autoplay" || fail "could not open"
wait_for menu 180
sleep 3; picture 1-menu
wait_for tee 300
sleep 3; picture 2-tee
wait_for flight 120
sleep 1; picture 3-flight
wait_for landed 180
sleep 6; picture 4-next-shot
if adb logcat -d -s godot | grep -E "SCRIPT ERROR"; then fail "script errors"; fi
adb logcat -d >"$OUT/logcat.txt"
echo "EMULATOR CHECK OK"
