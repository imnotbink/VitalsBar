#!/bin/bash
# Redraws the app icon and everything made from it.
# Usage: Scripts/make-icon.sh
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vitalsbar-icon.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"

swift Scripts/GenerateIcon.swift docs/icon.png
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" docs/icon.png --out "$SET/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" docs/icon.png --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
sips -z 256 256 docs/icon.png --out docs/icon-256.png >/dev/null
echo "Updated Resources/AppIcon.icns, docs/icon.png and docs/icon-256.png"
