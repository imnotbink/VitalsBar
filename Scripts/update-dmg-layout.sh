#!/bin/bash
# Redraws the installer background and records the window layout into
# Resources/dmg. Only needed after changing how the installer looks. It opens a
# Finder window for a few seconds and asks for permission to control Finder.
#
# Usage: Scripts/update-dmg-layout.sh   (after `make app`)
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -e /Volumes/VitalsBar ]; then
    echo "Eject the VitalsBar disk image first." >&2
    exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vitalsbar-layout.XXXXXX")"
DEVICE=""
cleanup() {
    if [ -n "$DEVICE" ]; then
        for _ in 1 2 3; do
            if hdiutil detach "$DEVICE" -quiet 2>/dev/null; then DEVICE=""; break; fi
            sleep 1
        done
        # Safe to force: the layout is already copied and the image is thrown away.
        if [ -n "$DEVICE" ] && ! hdiutil detach "$DEVICE" -force -quiet; then
            echo "Could not eject the VitalsBar disk image. Eject it in Finder, then delete $WORK" >&2
            exit 1
        fi
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p Resources/dmg
swift Scripts/GenerateDMGBackground.swift "$WORK/background.png" 1
swift Scripts/GenerateDMGBackground.swift "$WORK/background@2x.png" 2
# One file holding both sizes, so the picture is sharp on Retina displays.
tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" -out "$WORK/plain.tiff" 2>/dev/null
tiffutil -lzw "$WORK/plain.tiff" -out Resources/dmg/background.tif 2>/dev/null

ROOT="$WORK/root"
mkdir -p "$ROOT/.background"
ditto build/VitalsBar.app "$ROOT/VitalsBar.app"
ln -s /Applications "$ROOT/Applications"
cp Resources/dmg/background.tif "$ROOT/.background/background.tif"
hdiutil create -srcfolder "$ROOT" -volname VitalsBar -fs HFS+ -format UDRW "$WORK/rw.dmg" >/dev/null 2>&1
DEVICE="$(hdiutil attach "$WORK/rw.dmg" -readwrite -noverify -noautoopen 2>/dev/null | awk '/^\/dev\//{print $1; exit}')"

osascript <<'APPLESCRIPT'
with timeout of 30 seconds
    tell application "Finder"
        tell disk "VitalsBar"
            open
            set win to container window
            set current view of win to icon view
            set toolbar visible of win to false
            set statusbar visible of win to false
            set the bounds of win to {200, 120, 800, 520}
            set options to the icon view options of win
            set arrangement of options to not arranged
            set icon size of options to 128
            set text size of options to 13
            set background picture of options to file ".background:background.tif"
            set position of item "VitalsBar.app" of win to {150, 190}
            set position of item "Applications" of win to {450, 190}
            delay 1
            close
            open
            set the bounds of container window to {200, 120, 800, 520}
            set position of item "VitalsBar.app" of container window to {150, 190}
            set position of item "Applications" of container window to {450, 190}
            delay 2
            close
        end tell
    end tell
end timeout
APPLESCRIPT

sync
sleep 1
cp /Volumes/VitalsBar/.DS_Store Resources/dmg/DS_Store
echo "Updated Resources/dmg. Run 'make dmg' and look at the result."
