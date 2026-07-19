# Changelog

## 0.1.0 — 2026-07-19

Initial public release.

- Menu bar meter for CPU, GPU, and memory percentages (`C12% G04% M58%`).
- Click any metric for a top-5 per-app breakdown with app icons.
- Per-app GPU usage via a bundled privileged `powermetrics` helper (XPC LaunchDaemon).
- Fixed the GPU top-5 list showing a bogus "Boot time" entry (powermetrics preamble was parsed as a process row).
- Fixed GPU frequently showing `--%` (helper now serves cached samples instantly and refreshes in the background instead of racing the app's XPC timeout).
- Recognize Apple Silicon's `GPU HW active residency` powermetrics label.
- Drag-to-install DMG (`make dmg`) and code-drawn app icon (`Scripts/GenerateIcon.swift`).
