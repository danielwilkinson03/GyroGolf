# Sourced by build.sh: Godot plus its Android export files and the Android SDK packages it needs.
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
TEMPLATES=$HOME/.local/share/godot/export_templates/${GODOT_VERSION}.stable
if [ ! -f "$TEMPLATES/android_source.zip" ]; then
  mkdir -p "$TEMPLATES"
  curl -fsSL --retry 5 --retry-all-errors -o /tmp/templates.tpz "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_export_templates.tpz"
  unzip -oqj /tmp/templates.tpz 'templates/android_*' templates/version.txt -d "$TEMPLATES" && rm /tmp/templates.tpz
fi
export ANDROID_HOME=${ANDROID_HOME:-$HOME/android-sdk}
SDKMANAGER=$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager
if [ ! -x "$SDKMANAGER" ]; then
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  curl -fsSL --retry 5 --retry-all-errors -o /tmp/cmdline-tools.zip https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip
  unzip -oq /tmp/cmdline-tools.zip -d "$ANDROID_HOME/cmdline-tools" && rm /tmp/cmdline-tools.zip
  mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
fi
