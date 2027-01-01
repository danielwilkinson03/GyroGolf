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
  # Why Android says the app last stopped, if it did: a crash, too little memory, or its own doing.
  adb shell dumpsys activity exit-info "$APP" | head -30
  grep -E " godot |AndroidRuntime|ActivityTaskManager|ANR in" "$OUT/logcat.txt" | tail -80
  # The log is the only thing every checker can reach, so the last screen goes in it too.
  python3 - "$OUT/failed.png" <<'P'
import base64, io, sys
from PIL import Image
small = io.BytesIO()
Image.open(sys.argv[1]).convert("RGB").resize((360, 800)).save(small, "JPEG", quality=60)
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
blank() { # picture. A drawn screen has hundreds of colours, even in the menu.
  python3 -c '
import sys
from PIL import Image
colours = Image.open(sys.argv[1]).convert("RGB").resize((270, 600)).getcolors(200)
sys.exit(0 if colours else 1)' "$1"
}
try_tap() { # what it says. Presses it if it is on the screen.
  local at
  adb shell uiautomator dump /sdcard/window.xml >/dev/null 2>&1
  at=$(adb exec-out cat /sdcard/window.xml | python3 -c '
import re, sys
for node in re.findall(r"<node [^>]*>", sys.stdin.read()):
    text = re.search(r" text=\"([^\"]*)\"", node)
    box = re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", node)
    if text and box and re.fullmatch(sys.argv[1], text[1], re.I):
        a, b, c, d = map(int, box.groups())
        print((a + c) // 2, (b + d) // 2)
        break' "$1")
  [ -n "$at" ] && adb shell input tap $at
}
tap() { # the same, once it is there
  for _ in $(seq 20); do try_tap "$1" && return; sleep 1; done
  fail "nothing on the screen says '$1'"
}
look() { # Puts the window in front in FOCUS. Our app must never hang.
  FOCUS=$(adb shell dumpsys window | grep mCurrentFocus)
  case $FOCUS in
    *"Not Responding: $APP"*) fail "the app stopped responding" ;;
    # This machine is so slow that Android's own screens can time out. That says nothing about the app.
    *"Not Responding"*) echo "Android was too slow, waiting: $FOCUS"; try_tap "wait" ;;
  esac
}
close_share() { # The Back key can reach the share sheet while it is still opening, which leaves it stuck over the app.
  adb shell am force-stop com.android.intentresolver; sleep 3
}
shape() { # picture shape: upright phone, or flat to fill a TV
  python3 -c '
import sys
from PIL import Image
wide, tall = Image.open(sys.argv[1]).size
sys.exit(0 if (wide > tall) == (sys.argv[2] == "wide") else 1)' "$OUT/$1.png" "$2" || fail "the picture '$1' is not $2"
}
picture() { # name. The app must be what is on the screen, drawn, with no pop-up over it.
  for _ in $(seq 45); do # the emulator is slow to bring a window to the front
    look
    case $FOCUS in *"$APP"*) break ;; esac
    sleep 1
  done
  case $FOCUS in *"$APP"*) ;; *) fail "something else covers the app at '$1': $FOCUS" ;; esac
  for _ in $(seq 10); do
    adb exec-out screencap -p >"$OUT/$1.png"
    blank "$OUT/$1.png" || return 0
    sleep 1
  done
  fail "the screen is blank at '$1'"
}

adb wait-for-device
# Godot ignores start-up arguments sent to the launcher entry. The activity behind it takes them, and only root may open it.
adb root; sleep 3; adb wait-for-device
adb shell settings put secure immersive_mode_confirmations confirmed
# "Booted" comes before "unlocked" on a slow machine, and until then an app can't reach its own files.
for _ in $(seq 120); do
  adb shell am get-started-user-state 0 | grep -q RUNNING_UNLOCKED && break
  sleep 1
done
adb shell am get-started-user-state 0 | grep -q RUNNING_UNLOCKED || fail "the emulator never finished starting"
# Even then Android is still telling its services, and an app opened meanwhile can be closed again.
for _ in $(seq 120); do
  adb logcat -d | grep -q "onCompletedEventUser-0_{|.*Unlocked" && break
  sleep 1
done
adb install -r "$APK" || fail "could not install"
adb logcat -c
# The emulator's software Vulkan can't show Godot's frames ("Couldn't present to Vulkan queue"), so the app runs on OpenGL here.
# This checks that the app works on Android; tools/screenshots.sh checks the real Vulkan picture.
adb shell am start -W -n "$APP/com.godot.game.GodotApp" --esa command_line_params "--rendering-method,gl_compatibility,--,--autoplay" || fail "could not open"
wait_for menu 180
sleep 3; picture 1-menu; shape 1-menu upright
wait_for tee 300
sleep 3; picture 2-tee; shape 2-tee upright
wait_for flight 120
sleep 1; picture 3-flight
wait_for landed 180
sleep 6; picture 4-next-shot

# The phone's own features, each started by a join link.
check() { adb shell am start -a android.intent.action.VIEW -d "gyrogolf://join?check=$1" -n "$APP/com.godot.game.GodotAppLauncher" >/dev/null; }
log_has() { # text what-failed
  for _ in $(seq 40); do adb logcat -d -s godot | grep -qE "$1" && return; sleep 1; done
  fail "$2"
}
covered_by() { # name window: Android's own screen must open over the app. It slides in slowly here.
  for _ in $(seq 20); do
    look
    grep -v "Not Responding" <<<"$FOCUS" | grep -qiE "$2" && { sleep 8; adb exec-out screencap -p >"$OUT/$1.png"; return; }
    sleep 1
  done
  fail "$1 did not open"
}
check motion
log_has "\[motion\] [0-9]+ samples" "no motion samples"
MOTION=$(adb logcat -d -s godot | grep -m1 -oE "\[motion\] .*")
echo "$MOTION"
# The game stood still for 500 ms at a time: a gap anywhere near that means lost samples.
echo "$MOTION" | grep -qE "longest gap [0-9]{1,2}\.[0-9] ms" || fail "motion samples were lost"
adb shell settings put global overlay_display_devices 1280x720/213
log_has "\[cast\] on" "a second screen was not noticed"
# Android shows its pretend TV as a window over the phone's picture, so each picture has both. Look at the TV in it.
log_has "\[tv\] own picture, " "the game did not move to the TV"
sleep 20; picture 18-aim-on-tv; shape 18-aim-on-tv upright
check stance
wait_for "stance" 180
sleep 5; picture 16-stance-on-tv; shape 16-stance-on-tv upright
wait_for "stance over" 300 # the game's clock runs several times slower here
log_has "\[tv\] [0-9]+ pictures a second" "no pictures were sent to the TV"
adb shell settings put global overlay_display_devices none
log_has "\[cast\] off" "a removed screen was not noticed"
log_has "\[tv\] own picture ended" "the game did not come back to the phone"
sleep 5; picture 17-back-on-phone; shape 17-back-on-phone upright
check cast
covered_by 5-cast-picker "com.android.settings"
adb shell input keyevent BACK; sleep 3
check video
# Drawn and encoded without a graphics chip, so it takes minutes here.
for _ in $(seq 100); do adb logcat -d -s godot | grep -q "\[video\] saved\|\[video\] failed" && break; sleep 5; done
adb logcat -d -s godot | grep -q "\[video\] saved" || fail "no video was saved"
picture 14-video-saved
adb pull "/data/data/$APP/files/gyrogolf-replay.mp4" "$OUT/replay.mp4" >/dev/null || fail "the video is missing"
adb shell content query --uri content://media/external/video/media --projection _display_name:relative_path | grep -q "GyroGolf .*mp4.*Movies/GyroGolf" || fail "the video is not in the gallery"
# Plays it from start to end on another program, and looks at what is in it.
pip install --quiet --break-system-packages imageio-ffmpeg || fail "no ffmpeg to check the video with"
FFMPEG=$(python3 -c "import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())")
"$FFMPEG" -hide_banner -xerror -i "$OUT/replay.mp4" -af volumedetect -f null - >"$OUT/replay.txt" 2>&1 || { cat "$OUT/replay.txt"; fail "the video does not play"; }
grep -E "Stream|frame=|max_volume" "$OUT/replay.txt"
grep -q "Audio: aac" "$OUT/replay.txt" || fail "the video has no sound"
grep -E "max_volume: -([0-9]|[1-3][0-9])\." "$OUT/replay.txt" >/dev/null || fail "the video is silent"
"$FFMPEG" -loglevel error -y -i "$OUT/replay.mp4" -vf "fps=1,scale=480:-1,tile=4x4" -frames:v 1 "$OUT/15-video-frames.png"
blank "$OUT/15-video-frames.png" && fail "the video is blank"

check logs
covered_by 6-share-logs "chooser|resolver"
close_share

# Counting as build 1 here, the game must find the published download.
answers() { adb logcat -d -s godot | grep -oE "\[update\] (newer version|no answer).*"; }
for _ in 1 2 3; do
  before=$(answers | wc -l) # a build of the default branch has already looked by itself
  check update
  for _ in $(seq 40); do [ "$(answers | wc -l)" -gt "$before" ] && break; sleep 1; done
  [ "$(answers | wc -l)" -gt "$before" ] || fail "the search for a newer version never ended"
  FOUND=$(answers | tail -1)
  case $FOUND in *"no answer"*) sleep 20 ;; *) break ;; esac
done
echo "$FOUND"
if [[ $FOUND == *"no answer"* ]]; then
  # GitHub being out of reach, or tired of this shared machine, says nothing about the app.
  echo "NOT CHECKED: finding a newer version"
elif [[ $FOUND != *"newer version: 0."* ]] && ! curl -fsL "https://api.github.com/repos/${GITHUB_REPOSITORY:?}/releases/tags/latest" | grep '\.apk"' >/dev/null; then
  # A release that lost its app must not stop the build that would repair it.
  echo "NOT CHECKED: finding a newer version, because the release holds no app"
else
  [[ $FOUND == *"newer version: 0."* ]] || fail "no newer version found"
  sleep 3; picture 7-update
  check get-update
  covered_by 8-update-browser "chrome|browser|resolver"
  log_has "\[update\] download opened: true" "the download did not open"
  adb shell input keyevent BACK; sleep 3 # out of the browser: without one, Back would leave the game
fi
adb shell cat "/data/data/$APP/files/gyrogolf-log.txt" >"$OUT/gyrogolf-log.txt"
grep -qF "$MOTION" "$OUT/gyrogolf-log.txt" || fail "the shared log is incomplete"
check card
covered_by 9-share-card "chooser|resolver"
adb exec-out cat "/data/data/$APP/files/share/GyroGolf scorecard.png" >"$OUT/10-scorecard.png"
blank "$OUT/10-scorecard.png" && fail "the scorecard picture is blank"
close_share
# A backup goes out through Android's own file picker and comes back the same way.
check save
covered_by 11-save-backup "documentsui"
tap "save"
log_has "\[backup\] saved: true" "the backup was not saved"
check restore
covered_by 12-pick-backup "documentsui"
tap "GyroGolf backup.*"
log_has "\[backup\] restored: [0-9]+ rounds" "the backup did not come back"
sleep 3; picture 13-restored
if adb logcat -d -s godot | grep -E "SCRIPT ERROR"; then fail "script errors"; fi
adb logcat -d >"$OUT/logcat.txt"
echo "EMULATOR CHECK OK"
