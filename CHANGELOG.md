# Changelog

## 0.1.1 — 2026-07-21

- Fixed **Enable GPU Helper** doing nothing when macOS reported the helper as
  awaiting approval. The button returned early instead of registering, so a
  stale approval record left the helper permanently stuck.
- Added **Repair Helper**, which unregisters and re-registers the daemon. This
  recovers from a registration pointing at an older copy of the app.
- The popover no longer claims "GPU helper active" when the helper is enabled
  but not answering XPC; it now reports "Not responding" and offers Repair.
- Warn when the app is launched from a disk image or the build folder, where
  helper registration cannot survive.

## 0.1.0 — 2026-07-19

Initial public release.

- Menu bar meter for CPU, GPU, and memory percentages (`C12% G04% M58%`).
- Click any metric for a top-5 per-app breakdown with app icons.
- Per-app GPU usage via a bundled privileged `powermetrics` helper (XPC LaunchDaemon).
- Fixed the GPU top-5 list showing a bogus "Boot time" entry (powermetrics preamble was parsed as a process row).
- Fixed GPU frequently showing `--%` (helper now serves cached samples instantly and refreshes in the background instead of racing the app's XPC timeout).
- Recognize Apple Silicon's `GPU HW active residency` powermetrics label.
- Drag-to-install DMG (`make dmg`) and code-drawn app icon (`Scripts/GenerateIcon.swift`).
