#!/bin/bash
# Builds the drag-to-install VitalsBar.dmg: a Finder window with the app on the
# left, an Applications shortcut on the right, and a background telling the user
# to drag between them.
#
# Usage: Scripts/make-dmg.sh <App.app> <output.dmg> <background.png> <background@2x.png>
set -euo pipefail

APP_BUNDLE="$1"
OUTPUT_DMG="$2"
BACKGROUND="$3"
BACKGROUND_2X="${4:-}"

APP_NAME="$(basename "$APP_BUNDLE" .app)"
VOLUME_NAME="$APP_NAME"
STAGING="$(mktemp -d)"
RW_DMG="$(mktemp -u).dmg"

cleanup() {
    hdiutil detach "/Volumes/$VOLUME_NAME" -quiet 2>/dev/null || true
    rm -rf "$STAGING" "$RW_DMG"
}
trap cleanup EXIT

# A volume left mounted from an earlier build (or from testing the shipped DMG)
# claims the volume name and makes this build fail partway through.
hdiutil detach "/Volumes/$VOLUME_NAME" -quiet 2>/dev/null || true

# --- Stage contents --------------------------------------------------------
ditto "$APP_BUNDLE" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"
mkdir -p "$STAGING/.background"
cp "$BACKGROUND" "$STAGING/.background/background.png"
if [ -n "$BACKGROUND_2X" ] && [ -f "$BACKGROUND_2X" ]; then
    cp "$BACKGROUND_2X" "$STAGING/.background/background@2x.png"
fi

# --- Create a writable image we can style ----------------------------------
rm -f "$OUTPUT_DMG"
hdiutil create -srcfolder "$STAGING" -volname "$VOLUME_NAME" \
    -fs HFS+ -format UDRW -ov "$RW_DMG" >/dev/null

MOUNT_OUTPUT="$(hdiutil attach "$RW_DMG" -readwrite -noverify -noautoopen)"
DEVICE="$(echo "$MOUNT_OUTPUT" | grep -E '^/dev/' | head -1 | awk '{print $1}')"
sleep 2

# --- Lay out the Finder window ---------------------------------------------
osascript <<APPLESCRIPT
tell application "Finder"
    tell disk "$VOLUME_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set sidebar width of container window to 0

        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 128
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.png"

        set position of item "$APP_NAME.app" of container window to {150, 190}
        set position of item "Applications" of container window to {450, 190}

        -- Size the window last: earlier property changes (and the reopen below)
        -- can make Finder re-fit the window, discarding a bounds set up front.
        set the bounds of container window to {200, 120, 800, 520}
        update without registering applications
        delay 2

        close
        open
        delay 1
        set the bounds of container window to {200, 120, 800, 520}
        update without registering applications
        delay 3
        close
    end tell
end tell
APPLESCRIPT

# Hide the background folder from the window.
SetFile -a V "/Volumes/$VOLUME_NAME/.background" 2>/dev/null || true

sync
hdiutil detach "$DEVICE" -quiet
sleep 1

# --- Compress to the final read-only image ---------------------------------
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$OUTPUT_DMG" >/dev/null

echo "Built $OUTPUT_DMG"
