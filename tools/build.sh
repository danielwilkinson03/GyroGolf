#!/usr/bin/env bash
# Builds the Android app: tools/build.sh [arm64|x86_64] -> build/gyrogolf-<arch>.apk
# x86_64 is only for emulators, and is a debug build so that script errors show in the log. Optional environment:
#   VERSION_CODE   whole number, must grow with every build people install
#   KEYSTORE, KEYSTORE_PASSWORD   signing key (alias gyrogolf). Without them a throwaway key is made,
#   and that app can only be updated by uninstalling it first.
set -euo pipefail
source "$(dirname "$0")/android_env.sh"
ARCH=${1:-arm64}
VERSION_CODE=${VERSION_CODE:-1}
yes 2>/dev/null | "$SDKMANAGER" --licenses >/dev/null 2>&1 || true
"$SDKMANAGER" "platforms;android-36" "build-tools;36.1.0" "platform-tools" >/dev/null
JAVA=${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v javac || command -v java)")")")}
export JAVA_HOME=$JAVA

mkdir -p "$ROOT/build" "$HOME/.config/godot"
cat >"$HOME/.config/godot/editor_settings-$(cut -d. -f1,2 <<<"$GODOT_VERSION").tres" <<S
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$ANDROID_HOME"
export/android/java_sdk_path = "$JAVA_HOME"
S

if [ -z "${KEYSTORE:-}" ]; then
  KEYSTORE=$HOME/.cache/gyrogolf-throwaway.p12
  KEYSTORE_PASSWORD=throwaway
  [ -f "$KEYSTORE" ] || "$JAVA_HOME/bin/keytool" -genkeypair -keystore "$KEYSTORE" -storetype PKCS12 -storepass throwaway -alias gyrogolf \
    -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=GyroGolf test" 2>/dev/null
fi
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=$KEYSTORE GODOT_ANDROID_KEYSTORE_RELEASE_USER=gyrogolf GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$KEYSTORE_PASSWORD
export GODOT_ANDROID_KEYSTORE_DEBUG_PATH=$KEYSTORE GODOT_ANDROID_KEYSTORE_DEBUG_USER=gyrogolf GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=$KEYSTORE_PASSWORD
MODE=--export-release

# The native plugin, once the phone piece has added it.
if [ -x "$ROOT/tools/build-plugin.sh" ]; then "$ROOT/tools/build-plugin.sh"; fi

# Export from a copy of the preset, so a build never leaves changes in the repo.
PRESET=$ROOT/game/export_presets.cfg
cp "$PRESET" "$ROOT/build/presets.bak"
trap 'cp "$ROOT/build/presets.bak" "$PRESET"' EXIT
sed -i "s/^version\/code=.*/version\/code=$VERSION_CODE/; s/^version\/name=.*/version\/name=\"0.$VERSION_CODE\"/" "$PRESET"
# Only builds of the default branch look for updates: a pull request's build has work the newest
# published version lacks. The game reads this as OS.has_feature("updates").
case ${GITHUB_EVENT_NAME:-local} in
  push | workflow_dispatch) sed -i '0,/^runnable=true$/s//runnable=true\ncustom_features="updates"/' "$PRESET" ;;
esac
if [ "$ARCH" = x86_64 ]; then
  MODE=--export-debug
  sed -i 's/^architectures\/arm64-v8a=.*/architectures\/arm64-v8a=false/; s/^architectures\/x86_64=.*/architectures\/x86_64=true/' "$PRESET"
fi
APK=$ROOT/build/gyrogolf-$ARCH.apk
rm -f "$APK"
"$GODOT" --headless --path "$ROOT/game" --import >/dev/null 2>&1
LOG=$ROOT/build/export-$ARCH.log
for try in 1 2 3; do
  "$GODOT" --headless --path "$ROOT/game" --install-android-build-template $MODE Android "$APK" >"$LOG" 2>&1 || true
  # Library servers sometimes refuse for a moment; what was downloaded is kept.
  if [ -s "$APK" ] || ! grep -qE "status code (429|5..)" "$LOG"; then break; fi
  sleep 20
done
if [ ! -s "$APK" ]; then tail -60 "$LOG"; echo "BUILD FAILED"; exit 1; fi
"$ANDROID_HOME/build-tools/36.1.0/apksigner" verify --print-certs "$APK" | grep "SHA-256 digest" | head -1
ls -la "$APK"
