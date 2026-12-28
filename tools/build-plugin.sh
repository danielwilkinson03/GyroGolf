#!/usr/bin/env bash
# Tests and builds the native phone plugin into game/addons/gyrogolf/bin. Run before exporting the app.
# Needs Java 17+ and ANDROID_HOME (an Android SDK with platform 36).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
"$ROOT/android/gradlew" -p "$ROOT/android" --console=plain :plugin:testReleaseUnitTest :plugin:assembleRelease
mkdir -p "$ROOT/game/addons/gyrogolf/bin"
cp "$ROOT/android/plugin/build/outputs/aar/plugin-release.aar" "$ROOT/game/addons/gyrogolf/bin/gyrogolf.aar"
ls -la "$ROOT/game/addons/gyrogolf/bin"
