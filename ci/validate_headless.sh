#!/usr/bin/env bash
# Validate the complete Godot project (including autoloads) and export Android APK.
set -Eeuo pipefail

GODOT_BIN="${1:-godot}"
BUILD_DIR="build"
APK="$BUILD_DIR/DYM-debug.apk"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if ! command -v "$GODOT_BIN" >/dev/null 2>&1 && [[ ! -x "$GODOT_BIN" ]]; then
  echo "ERROR: Godot executable not found: $GODOT_BIN" >&2
  exit 2
fi

echo "== Godot version =="
"$GODOT_BIN" --version

echo "== Project asset import =="
if ! "$GODOT_BIN" --headless --path . --import >"$TMP_DIR/import.log" 2>&1; then
  cat "$TMP_DIR/import.log"
  exit 1
fi
tail -n 25 "$TMP_DIR/import.log"

echo "== Project-wide parse (editor context, autoload-aware) =="
# Do not invoke --check-only --script for each source file. That runs scripts
# outside the project context, so autoload singletons such as Settings, Store
# and Music are not registered and produce false compile failures.
if ! "$GODOT_BIN" --headless --path . --editor --quit >"$TMP_DIR/editor.log" 2>&1; then
  cat "$TMP_DIR/editor.log"
  exit 1
fi
tail -n 40 "$TMP_DIR/editor.log"

# The first --import process can report a transient "No loader found" message
# for the project custom font before it has completed reimporting the OTF files.
# That import log confirms all fonts are reimported; the fresh editor process
# below is the authoritative resource-load check. Script/parse errors are
# checked in both processes, while font loader errors are checked post-import.
SCRIPT_ERROR_PATTERN='SCRIPT ERROR:|Parse Error:|Compile Error:|Failed to load script'
if grep -E "$SCRIPT_ERROR_PATTERN" "$TMP_DIR/import.log" "$TMP_DIR/editor.log"; then
  echo "ERROR: Godot reported script errors; APK export skipped." >&2
  exit 1
fi

RESOURCE_ERROR_PATTERN='No loader found for resource|Error loading custom project font'
if grep -E "$RESOURCE_ERROR_PATTERN" "$TMP_DIR/editor.log"; then
  echo "ERROR: Godot could not load a project font/resource after import; APK export skipped." >&2
  exit 1
fi

echo "== Android debug export =="
mkdir -p "$BUILD_DIR"
rm -f "$APK"
if ! "$GODOT_BIN" --headless --path . --export-debug "Android" "$APK" >"$TMP_DIR/export.log" 2>&1; then
  cat "$TMP_DIR/export.log"
  exit 1
fi
tail -n 30 "$TMP_DIR/export.log"

if [[ ! -s "$APK" ]]; then
  echo "ERROR: APK was not created." >&2
  exit 1
fi
unzip -tq "$APK"
echo "SUCCESS: $APK"
