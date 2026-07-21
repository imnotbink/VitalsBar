# Changelog

## 0.3.0 — 2026-07-21

- **Per-app GPU usage now works, and no longer needs the privileged helper.**
  `powermetrics --show-process-gpu` is documented as "only available on certain
  hardware" and returns an empty table on Apple Silicon, so the top-5 list was
  always empty no matter how healthy the helper was. Usage now comes from the
  `accumulatedGPUTime` counters the accelerator publishes per Metal command
  queue, sampled twice and divided by elapsed time.
- **The privileged helper is gone from the data path entirely.** Nothing in the
  app depends on it now. If you enabled it previously, the popover offers a
  **Remove Helper** button to unregister the daemon from your system.

## 0.2.0 — 2026-07-21

- **GPU percentage no longer needs the privileged helper.** It now comes from
  the accelerator's `PerformanceStatistics` in the IORegistry, which any process
  can read, so the meter works immediately with no approval and can't be broken
  by a stale daemon registration. The helper is now only used for the per-app
  top-5 breakdown, which has no unprivileged equivalent.
- Installer DMG is now a proper drag-to-install window: app on the left,
  Applications shortcut on the right, instructions in the background.
- Replaced macOS's generic "The operation couldn't be completed" helper error
  with the actual cause and the steps that fix it.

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
