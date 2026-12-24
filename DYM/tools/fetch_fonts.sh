#!/usr/bin/env bash
# Download the exact Inter 4.0 static OTF weights used by this project.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FONT_DIR="$ROOT/assets/fonts"
BASE_URL="https://github.com/rsms/inter/releases/download/v4.0/Inter-4.0.zip"
mkdir -p "$FONT_DIR"

required=(Inter-Regular Inter-Bold Inter-ExtraBold)
missing=0
for style in "${required[@]}"; do
  file="$FONT_DIR/$style.otf"
  if [[ ! -s "$file" ]]; then missing=1; fi
done
if [[ "$missing" -eq 0 ]]; then
  echo "Inter 4.0 fonts already present."
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ARCHIVE="$TMP/Inter-4.0.zip"
echo "Downloading Inter 4.0 (SIL Open Font License 1.1)..."
curl -fL --retry 3 --retry-delay 2 "$BASE_URL" -o "$ARCHIVE"
unzip -tq "$ARCHIVE"

for style in "${required[@]}"; do
  entry="$(unzip -Z1 "$ARCHIVE" | grep -E "(^|/)${style}\\.otf$" | head -n 1 || true)"
  if [[ -z "$entry" ]]; then
    echo "Missing $style.otf inside the official Inter 4.0 archive." >&2
    exit 1
  fi
  unzip -p "$ARCHIVE" "$entry" > "$FONT_DIR/$style.otf"
  test -s "$FONT_DIR/$style.otf"
done

echo "Inter 4.0 Regular, Bold and ExtraBold are ready."
