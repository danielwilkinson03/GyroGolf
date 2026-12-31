# Sourced by the other tools: downloads the right Godot once and sets GODOT.
# Not older: 4.7 can freeze for good while it loads a course (godotengine/godot#123060).
GODOT_VERSION=4.8
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
GODOT_DIR=${GODOT_DIR:-$HOME/.cache/gyrogolf-godot}
GODOT=$GODOT_DIR/Godot_v${GODOT_VERSION}-stable_linux.x86_64
if [ ! -x "$GODOT" ]; then
  mkdir -p "$GODOT_DIR"
  curl -fsSL --retry 5 --retry-all-errors -o "$GODOT_DIR/godot.zip" "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip"
  unzip -oq "$GODOT_DIR/godot.zip" -d "$GODOT_DIR" && rm "$GODOT_DIR/godot.zip"
fi
