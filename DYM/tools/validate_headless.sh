#!/usr/bin/env bash
# Import, parse all project scripts, and export a clean Android debug APK.
# Run from the Godot project root: bash tools/validate_headless.sh /path/to/godot
set -Eeuo pipefail

GODOT_BIN="${1:-godot}"
BUILD_DIR="build"
APK="$BUILD_DIR/DYM-debug.apk"
FAIL=0
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if ! command -v "$GODOT_BIN" >/dev/null 2>&1 && [[ ! -x "$GODOT_BIN" ]]; then
  echo "ERROR: Godot executable not found: $GODOT_BIN" >&2
  exit 2
fi

printf '%s\n' '== Godot version =='
"$GODOT_BIN" --version

printf '%s\n' '== project import =='
if "$GODOT_BIN" --headless --path . --import >"$TMP_DIR/import.log" 2>&1; then
  tail -n 20 "$TMP_DIR/import.log"
else
  cat "$TMP_DIR/import.log"
  FAIL=1
fi
if grep -E 'SCRIPT ERROR|Parse Error|ERROR:' "$TMP_DIR/import.log"; then
  FAIL=1
fi

printf '%s\n' '== parse every GDScript file =='
mapfile -t scripts < <(find scripts -type f -name '*.gd' | sort)
if [[ ${#scripts[@]} -eq 0 ]]; then
  echo 'ERROR: no GDScript files found.' >&2
  FAIL=1
fi
for file in "${scripts[@]}"; do
  log="$TMP_DIR/$(printf '%s' "$file" | tr '/' '_').log"
  if ! "$GODOT_BIN" --headless --path . --check-only --script "res://$file" >"$log" 2>&1; then
    echo "FAIL: $file"
    cat "$log"
    FAIL=1
  elif grep -E 'SCRIPT ERROR|Parse Error|ERROR:' "$log"; then
    echo "FAIL: $file"
    FAIL=1
  fi
done

if [[ "$FAIL" -ne 0 ]]; then
  echo 'ERROR: Godot import/script validation failed; APK export skipped.' >&2
  exit 1
fi

printf '%s\n' '== Android debug export =='
mkdir -p "$BUILD_DIR"
rm -f "$APK"
if ! "$GODOT_BIN" --headless --path . --export-debug 'Android' "$APK" >"$TMP_DIR/export.log" 2>&1; then
  cat "$TMP_DIR/export.log"
  exit 1
fi
tail -n 25 "$TMP_DIR/export.log"
if [[ ! -s "$APK" ]]; then
  echo 'ERROR: APK was not created.' >&2
  exit 1
fi

unzip -tq "$APK"
echo "SUCCESS: $APK"
