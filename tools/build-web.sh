#!/usr/bin/env bash
# Builds the web version for iPhone browsers into build/web/. Needs Python 3 with pillow.
# Optional environment: VERSION_CODE, as for tools/build.sh. Works on a copy of the game, because its pictures are made smaller first.
set -euo pipefail
source "$(dirname "$0")/env.sh"
TEMPLATES=$HOME/.local/share/godot/export_templates/${GODOT_VERSION}.stable
if [ ! -f "$TEMPLATES/web_release.zip" ]; then
  mkdir -p "$TEMPLATES"
  curl -fsSL --retry 3 -o /tmp/templates.tpz "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_export_templates.tpz"
  unzip -oqj /tmp/templates.tpz 'templates/web_*' templates/version.txt -d "$TEMPLATES" && rm /tmp/templates.tpz
fi
COPY=$ROOT/build/web-game
OUT=$ROOT/build/web
mkdir -p "$COPY" "$OUT"
# .godot stays, so only pictures that changed are converted again.
find "$COPY" -mindepth 1 -maxdepth 1 ! -name .godot -exec rm -rf {} +
(cd "$ROOT/game" && tar cf - --exclude=./.godot --exclude=./tests .) | tar xf - -C "$COPY"
python3 "$ROOT/tools/web/shrink.py" "$COPY"
"$GODOT" --headless --path "$COPY" --import >"$ROOT/build/web-import.log" 2>&1
find "$OUT" -mindepth 1 -delete
"$GODOT" --headless --path "$COPY" --export-release Web "$OUT/index.html" >"$ROOT/build/web-export.log" 2>&1 || true
if [ ! -s "$OUT/index.pck" ]; then tail -60 "$ROOT/build/web-export.log"; echo "BUILD FAILED"; exit 1; fi
# Web hosts send the program itself packed.
SIZE=$((($(stat -c %s "$OUT/index.pck") + $(gzip -c "$OUT/index.wasm" | wc -c)) / 1000000))
sed -i "s/__VERSION__/0.${VERSION_CODE:-0}/; s/__SIZE__/$SIZE/" "$OUT/index.html"
ls -la "$OUT"
