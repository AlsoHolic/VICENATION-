#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="4.8-stable"
TOOLS_DIR="${TMPDIR:-/tmp}/vice-nation-godot"
TEMPLATES_DIR="$HOME/.local/share/godot/export_templates/4.8.stable"
GODOT=""

mkdir -p "$TOOLS_DIR" "$TEMPLATES_DIR"

if command -v godot4 >/dev/null 2>&1; then
  CANDIDATE="$(command -v godot4)"
  VER="$("$CANDIDATE" --version 2>/dev/null || true)"
  case "$VER" in
    4.8.stable*) GODOT="$CANDIDATE" ;;
  esac
fi

if [ -z "$GODOT" ] && [ -x "$HOME/tools/godot4/Godot_v4.8-stable_linux.x86_64" ]; then
  VER="$("$HOME/tools/godot4/Godot_v4.8-stable_linux.x86_64" --version 2>/dev/null || true)"
  case "$VER" in
    4.8.stable*) GODOT="$HOME/tools/godot4/Godot_v4.8-stable_linux.x86_64" ;;
  esac
fi

if [ -z "$GODOT" ]; then
  GODOT="$TOOLS_DIR/Godot_v4.8-stable_linux.x86_64"
  if [ ! -x "$GODOT" ]; then
    curl -fL --retry 3 "https://github.com/godotengine/godot/releases/download/$VERSION/Godot_v4.8-stable_linux.x86_64.zip" -o "$TOOLS_DIR/godot.zip"
    unzip -oq "$TOOLS_DIR/godot.zip" -d "$TOOLS_DIR"
    rm -f "$TOOLS_DIR/godot.zip"
    chmod +x "$GODOT"
  fi
fi

if [ ! -f "$TEMPLATES_DIR/web_release.zip" ] || [ ! -f "$TEMPLATES_DIR/web_nothreads_release.zip" ]; then
  curl -fL --retry 3 "https://github.com/godotengine/godot/releases/download/$VERSION/Godot_v4.8-stable_export_templates.tpz" -o "$TOOLS_DIR/templates.tpz"
  unzip -oq -j "$TOOLS_DIR/templates.tpz" -d "$TEMPLATES_DIR"
  rm -f "$TOOLS_DIR/templates.tpz"
fi

rm -rf "$ROOT/dist"
"$GODOT" --headless --path "$ROOT" --editor --quit
mkdir -p "$ROOT/dist"
"$GODOT" --headless --path "$ROOT" --export-release "Web" "$ROOT/dist/index.html"

test -s "$ROOT/dist/index.html"
test -s "$ROOT/dist/index.pck"
test -s "$ROOT/dist/index.wasm"
test -s "$ROOT/dist/index.js"
if [ -z "${VERCEL:-}" ]; then
  : > "$ROOT/dist/.gdignore"
fi
printf '\nVICE NATION Web export ready: %s\n' "$ROOT/dist/index.html"
