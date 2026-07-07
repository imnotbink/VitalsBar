# VitalsBar

VitalsBar is a tiny native macOS menu bar meter for CPU, GPU, and memory percentages. The menu bar label stays compact:

```text
C12% G04% M58%
```

CPU and memory sampling are unprivileged. GPU sampling is routed through a bundled privileged LaunchDaemon helper because `/usr/bin/powermetrics` requires superuser privileges on macOS.

## Build

This project is intentionally buildable with Command Line Tools only:

```sh
make app
```

The built app is written to:

```text
build/VitalsBar.app
```

The build also writes a signed zip archive to:

```text
build/VitalsBar.app.zip
```

Run it with:

```sh
open build/VitalsBar.app
```

## Test

```sh
make test
```

The tests cover compact label formatting, CPU delta math, memory percentage math, stale GPU display, and `powermetrics` GPU residency parsing.

## GPU Helper

The app includes `Contents/Library/LaunchDaemons/com.imnotbink.VitalsBar.GPUHelper.plist` and `VitalsBarGPUHelper`. Use the popover's `Enable GPU Helper` button to register it. macOS may require approval in System Settings before the helper can run.

For local development this Makefile ad-hoc signs the app. For reliable helper approval outside a dev machine, sign the app and helper with a proper Developer ID identity before distribution.
