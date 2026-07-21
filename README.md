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
- **GPU with no permissions** — overall GPU utilization is read from the IORegistry, so it works the moment you launch.
- **Per-app GPU usage** — see which apps are actually hitting the GPU, powered by Apple's `powermetrics`.
- **Top-5 breakdowns** — click CPU, GPU, or memory to see the heaviest apps with icons.
- **Red alert** — any metric at 85%+ turns red in the menu bar.

## Install

1. Download `VitalsBar.dmg` from the [latest release](../../releases/latest) (or build it yourself — see below).
2. Open the DMG and drag **VitalsBar** into **Applications**.
3. **First launch:** VitalsBar isn't notarized by Apple (indie app, no $99 developer subscription), so macOS will warn you on first open. **Right-click VitalsBar.app in Applications → Open → Open** to launch it anyway — you only have to do this once. The meter appears in your menu bar.
4. *(Optional)* For the **per-app** GPU breakdown, click the meter → **Enable GPU Helper** and approve it in **System Settings → General → Login Items & Extensions**. CPU, memory, and the overall GPU percentage all work without it.

> **Why is the per-app breakdown the only privileged part?** Overall GPU utilization is published to every process in the IORegistry, so VitalsBar reads it directly — no helper, no approval. Per-process GPU time has no unprivileged equivalent; it only comes from `/usr/bin/powermetrics`, which requires root, so that one feature is routed through a small bundled LaunchDaemon over XPC.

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

- **GPU shows `--%`** — this shouldn't happen anymore; the percentage is read straight from the IORegistry and needs no permissions. If you do see it, please open an issue.
- **Top-5 GPU list says the helper is needed** — that breakdown is the one privileged feature. Click **Enable GPU Helper** and approve it in System Settings.
- **Run VitalsBar from Applications, not from the DMG.** The GPU helper registration records wherever the app currently lives, so launching straight from the mounted disk image registers a helper that dies the moment you eject it.
- **"Enable GPU Helper" seems to do nothing, and Login Items already shows it enabled** — macOS is holding a registration for an older copy of the app (one that moved or was deleted). Click **Repair Helper** in the popover; it unregisters the stale record and re-registers from the current app. If it still won't take, remove the VitalsBar entry in System Settings → Login Items & Extensions, then click Repair again.
- **GPU stats look stale after updating the app** — the helper daemon keeps running the old version until it restarts. Reboot, or toggle the helper off and on in System Settings → Login Items & Extensions.
- **Helper approval fails on other Macs** — this Makefile ad-hoc signs the app, which is fine locally. For public distribution, sign with a Developer ID certificate and notarize.

## License

[MIT](LICENSE)
