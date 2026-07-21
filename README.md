<p align="center">
  <img src="docs/icon-256.png" width="128" alt="VitalsBar icon">
</p>

<h1 align="center">VitalsBar</h1>

<p align="center">
  A tiny native macOS menu bar meter for CPU, GPU, and memory.
</p>

```text
C12% G04% M58%
```

VitalsBar lives in your menu bar and shows live CPU, GPU, and memory percentages in a compact label. Click any metric to expand a breakdown of the top 5 apps using it — including per-app GPU usage, which most menu bar meters can't show.

## Features

- **Compact** — one small monospaced label: `C`pu, `G`pu, `M`emory.
- **Native** — pure Swift + AppKit. No Electron, no dependencies, ~1 MB.
- **No permissions, no daemon** — every metric, including GPU, is read unprivileged. Nothing to approve.
- **Per-app GPU usage** — see which apps are actually hitting the GPU, which even Activity Monitor doesn't show on Apple Silicon.
- **Top-5 breakdowns** — click CPU, GPU, or memory to see the heaviest apps with icons.
- **Red alert** — any metric at 85%+ turns red in the menu bar.

## Install

1. Download `VitalsBar.dmg` from the [latest release](../../releases/latest) (or build it yourself — see below).
2. Open the DMG and drag **VitalsBar** into **Applications**.
3. **First launch:** VitalsBar isn't notarized by Apple (indie app, no $99 developer subscription), so macOS will warn you on first open. **Right-click VitalsBar.app in Applications → Open → Open** to launch it anyway — you only have to do this once. The meter appears in your menu bar.

That's it. There is no helper to enable, nothing to approve, and no background daemon.

> **How does it read GPU stats without privileges?** Overall utilization comes from the accelerator's `PerformanceStatistics` in the IORegistry. Per-app usage comes from the `accumulatedGPUTime` counter the accelerator keeps for each process's Metal command queues — sampled twice, divided by elapsed time. Both are readable by any process.
>
> Earlier versions shipped a privileged `powermetrics` daemon for this. It turned out to be unnecessary *and* ineffective: `--show-process-gpu` is documented as "only available on certain hardware" and reports nothing on Apple Silicon.

### Requirements

- macOS 13 (Ventura) or later
- Apple Silicon

## Uninstall

1. Quit VitalsBar and delete it from Applications.
2. If you enabled the GPU helper, remove it in **System Settings → General → Login Items & Extensions**, or run:

   ```sh
   sudo launchctl bootout system/com.imnotbink.VitalsBar.GPUHelper
   ```

## Build from source

Only Xcode Command Line Tools are required — no Xcode project, no package manager:

```sh
make app    # builds build/VitalsBar.app (+ signed zip)
make dmg    # builds the drag-to-install build/VitalsBar.dmg
make test   # runs the unit test suite
make run    # builds and launches the app
```

The app icon is drawn in code; regenerate it with:

```sh
swift Scripts/GenerateIcon.swift docs/icon.png
```

## Project layout

```text
Sources/App/        Menu bar app (SwiftUI/AppKit, sampling, breakdowns)
Sources/Core/       Shared logic (math, powermetrics parsing, XPC protocol)
Sources/GPUHelper/  Privileged LaunchDaemon that runs powermetrics
Resources/          Info.plist, helper launchd plist, app icon
Scripts/            Icon generator
Tests/              Dependency-free unit tests (make test)
```

## Troubleshooting

- **GPU shows `--%`, or the top-5 list is empty** — neither should happen anymore; both read from the IORegistry and need no permissions. If you see it, please open an issue.
- **The GPU list briefly says "Measuring GPU usage…"** — expected. Per-app usage is a rate, so it needs two samples before it can show anything.
- **I enabled the old GPU helper and want it gone** — click **Remove Helper** in the popover. If macOS still lists it, remove VitalsBar under System Settings → General → Login Items & Extensions and reboot.
- **Run VitalsBar from Applications, not from the DMG**, so it isn't running off a volume you'll eject.
- **Helper approval fails on other Macs** — this Makefile ad-hoc signs the app, which is fine locally. For public distribution, sign with a Developer ID certificate and notarize.

## License

[MIT](LICENSE)
