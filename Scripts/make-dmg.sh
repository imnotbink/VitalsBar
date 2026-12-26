#!/bin/bash
# Builds the drag-to-install disk image. The window layout comes from a saved
# file (Resources/dmg/DS_Store), so this opens no windows and needs no Finder.
#
# Usage: Scripts/make-dmg.sh <VitalsBar.app> <output.dmg>
set -euo pipefail

APP="$1"
OUTPUT="$2"
RESOURCES="$(cd "$(dirname "$0")/../Resources/dmg" && pwd)"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vitalsbar-dmg.XXXXXX")"
WORK="$(cd "$WORK" && pwd -P)" # as `mount` prints it
MOUNT="$WORK/mount"
cleanup() {
    if mount | grep -q "$MOUNT"; then hdiutil detach "$MOUNT" -force -quiet || true; fi
    if ! mount | grep -q "$MOUNT"; then rm -rf "$WORK"; fi
}
trap cleanup EXIT

ROOT="$WORK/root"
mkdir -p "$ROOT/.background"
ditto "$APP" "$ROOT/VitalsBar.app"
ln -s /Applications "$ROOT/Applications"
cp "$RESOURCES/background.tif" "$ROOT/.background/background.tif"
cp "$RESOURCES/DS_Store" "$ROOT/.DS_Store"
chflags hidden "$ROOT/.background"
codesign --verify --strict "$ROOT/VitalsBar.app"

# The layout file refers to the volume by name, so it must stay "VitalsBar".
hdiutil create -srcfolder "$ROOT" -volname VitalsBar -fs HFS+ \
    -format UDZO -imagekey zlib-level=9 -ov "$WORK/out.dmg" >/dev/null 2>"$WORK/log" \
    || { cat "$WORK/log" >&2; exit 1; }
hdiutil verify -quiet "$WORK/out.dmg"

# Look inside: macOS silently drops a layout file it can't read.
mkdir "$MOUNT"
hdiutil attach "$WORK/out.dmg" -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" >/dev/null 2>&1
cmp "$RESOURCES/DS_Store" "$MOUNT/.DS_Store"
cmp "$RESOURCES/background.tif" "$MOUNT/.background/background.tif"
codesign --verify --strict "$MOUNT/VitalsBar.app"
test "$(readlink "$MOUNT/Applications")" = /Applications
for _ in 1 2 3 4 5; do hdiutil detach "$MOUNT" -quiet 2>/dev/null && break; sleep 1; done

# Replace the previous image only now that the new one is known to be good.
mv -f "$WORK/out.dmg" "$OUTPUT"
echo "Built $OUTPUT"
