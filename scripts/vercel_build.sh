#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="4.8-stable"
TOOLS_DIR="${TMPDIR:-/tmp}/vice-nation-godot"
TEMPLATES_DIR="$HOME/.local/share/godot/export_templates/4.8.stable"
GODOT="$TOOLS_DIR/Godot_v4.8-stable_linux.x86_64"

mkdir -p "$TOOLS_DIR" "$TEMPLATES_DIR" "$ROOT/dist"

if [ ! -x "$GODOT" ]; then
  curl -fL --retry 3 "https://github.com/godotengine/godot/releases/download/$VERSION/Godot_v4.8-stable_linux.x86_64.zip" -o "$TOOLS_DIR/godot.zip"
  unzip -oq "$TOOLS_DIR/godot.zip" -d "$TOOLS_DIR"
  chmod +x "$GODOT"
fi

if [ ! -f "$TEMPLATES_DIR/web_release.zip" ]; then
  curl -fL --retry 3 "https://github.com/godotengine/godot/releases/download/$VERSION/Godot_v4.8-stable_export_templates.tpz" -o "$TOOLS_DIR/templates.tpz"
  unzip -oq -j "$TOOLS_DIR/templates.tpz" -d "$TEMPLATES_DIR"
fi

"$GODOT" --headless --path "$ROOT" --editor --quit
"$GODOT" --headless --path "$ROOT" --export-release "Web" "$ROOT/dist/index.html"

test -s "$ROOT/dist/index.html"
test -s "$ROOT/dist/index.pck"
printf '\nVICE NATION Web export ready: %s\n' "$ROOT/dist/index.html"
