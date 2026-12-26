<p align="center">
  <img src="docs/icon-256.png" width="128" alt="VitalsBar icon">
</p>

<h1 align="center">VitalsBar</h1>

<p align="center">
  CPU, GPU and memory in your Mac's menu bar, and which apps are using them.
</p>

```text
C12% G4% M58%
```

Click it to see recent history. Click a metric to see the five apps using the most.

## What it shows

- **CPU**, split into user and system time.
- **GPU**, as the sum of what each app used, so the total and the list always agree.
- **Memory**, in GB, with swap. Its color follows memory pressure, macOS's own
  measure of whether memory is a problem, because a Mac with full memory is usually
  fine. In the panel it turns orange, then red. In the menu bar it only turns red.
- **The top five apps for each.** An app's helpers, tabs and web pages count as
  that app. System processes come with a short explanation.

CPU and GPU turn red after two readings in a row at 85% or more.

The gear menu sets the refresh rate (1, 2 or 5 seconds), which metrics appear in the
menu bar, and whether VitalsBar opens when you log in.

VitalsBar needs no password, no special permissions and no background helper. It
sends nothing anywhere.

## Install

Needs macOS 13 or later on a Mac with Apple silicon.

1. Download `VitalsBar.dmg` from the [latest release](../../releases/latest).
2. Open it and drag **VitalsBar** onto **Applications**.
3. Open VitalsBar from Applications. macOS will say it can't check the app, because
   VitalsBar isn't registered with Apple's paid developer program. To allow it:

   **macOS 15 or later**
   1. Click **Done** in the warning, not *Move to Trash*.
   2. Open **System Settings > Privacy & Security** and scroll down to **Security**.
   3. Click **Open Anyway** next to VitalsBar, then confirm with your
      Mac's password. (macOS is asking, not VitalsBar.) The button is there for about
      an hour after you tried to open the app.

   **macOS 13 or 14**
   1. Control-click VitalsBar in Applications and choose **Open**, then **Open** again.

You do this once for each version you download.

### Updating

Quit VitalsBar from its gear menu, then drag the new version into Applications and
choose **Replace**.

If you ever clicked *Enable GPU Helper* in an old version, open version 0.3.0 and click
**Remove Helper** before you update. If you don't have 0.3.0 any more, switch
VitalsBar off under **System Settings > General > Login Items & Extensions** (called
**Login Items** on macOS 13 and 14).

### Uninstalling

Turn off **Open at Login** in the gear menu, quit VitalsBar, and move it to the Trash.

## Questions

**Why is a number different from Activity Monitor's?** Activity Monitor counts one
full CPU core as 100%, so an app can show 300%. VitalsBar shows the share of the whole
Mac. Hover over an app in the CPU list to see both.

**Why does my own app show several processes?** macOS starts small services on an
app's behalf. VitalsBar counts them toward the app that needed them.

**What is "Other GPU work"?** GPU time that macOS reports in total but not for any
one app.

**Can I check the numbers?** Yes. This prints one measurement:

```sh
/Applications/VitalsBar.app/Contents/MacOS/VitalsBar --report
```

## Build it yourself

You need Apple's Command Line Tools 16 or later, which need macOS 14.5 or later. There
is no Xcode project and nothing else to install.

```sh
make run      # build and open the app
make test     # run the tests
make report   # build, then print one measurement
make dmg      # build the installer
```

| Folder | What's in it |
| --- | --- |
| `Sources/Core` | Calculations, grouping and wording. No system calls, covered by `make test`. |
| `Sources/Sampling` | Reads the numbers from macOS. |
| `Sources/App` | The menu bar item, the popover and settings. |
| `Tests` | Tests for `Core`. |
| `Scripts` | Draw the icon and the installer window, and build the installer. |

To release a version, change `VERSION`, add a section to `CHANGELOG.md`, and run
`make dmg`.

### Where the numbers come from

| Number | Source |
| --- | --- |
| CPU | `host_statistics` |
| CPU per app | `proc_pid_rusage`, plus coalition totals for system processes and commands that ended between readings |
| GPU | `accumulatedGPUTime` for each app's Metal queues in the IORegistry, checked against the GPU's own utilization |
| Memory | `host_statistics64`: app memory, wired and compressed, as in Activity Monitor |
| Memory per app | `ri_phys_footprint`, and `/usr/bin/top` for other users' processes while the Memory list is open |

Some of these are not documented by Apple and could change in a macOS update.

## License

[MIT](LICENSE)
