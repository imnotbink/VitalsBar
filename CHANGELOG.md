# Changelog

## 0.4.1 — 2026-12-25

- **Smaller in the menu bar.** The percent signs are gone, and a one-digit number no
  longer leaves an empty space after it.
- New app icon: three solid bars that stay clear at small sizes.

## 0.4.0 — 2026-12-25

A rebuild of the app around one question: are the numbers true?

**Fixed**

- **The lists now show apps.** Chrome, its helpers and its tabs are one row, not
  three. A web page inside an app counts toward that app, a build in Terminal is
  listed by its own name, and other apps are no longer labelled "Background
  system process".
- **GPU no longer drops to 0 or jumps for no reason.** The old source restarts
  whenever any other program reads it. The number is now the sum of what each app
  used, so it always matches the list.
- **GPU use no longer disappears** when an app closes one of its GPU queues, and
  names are no longer cut to 16 characters.
- **Memory sizes match Activity Monitor.** The old list ignored compressed memory
  and could miss the largest app entirely.
- **CPU per app covers the whole refresh interval**, including most of the time used
  by commands that started and finished in between, and kernel_task is listed.
- **Much less work in the background.** The closed popover was redrawn on every
  refresh, and a list left open kept launching `ps` after you closed it.
- Opening the popover no longer produces a random reading, and nothing shows 0%
  before it has been measured.
- The chosen refresh rate applies from launch, not from the first click.
- The menu bar text follows the menu bar's own light or dark appearance and keeps
  a constant width.
- A crash after about 248 days of uptime.
- The app reports its real version. Every release so far called itself 0.1.0.

**New**

- A small graph of recent history for each metric, and a line of detail: user and
  system CPU, the main GPU user, memory and swap in GB.
- Choose which metrics appear in the menu bar.
- `VitalsBar --report` prints one measurement in Terminal.
- VoiceOver reads the menu bar item and the popover.

**Changed**

- Memory changes color when macOS reports memory pressure, not at 85%: orange, then
  red in the panel, and red in the menu bar. Full memory is normal on a Mac. CPU and
  GPU turn red after two readings in a row at 85% or more.
- Open at Login asks first, says so when macOS blocks it, and is never switched back
  on after you remove VitalsBar from Login Items.
- The privileged GPU helper is gone from the app. If you ever enabled it, click
  **Remove Helper** in 0.3.0 before updating.
- First-launch instructions for macOS 15 and later, where right-click > Open no
  longer works.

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
