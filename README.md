# Pinned Desktop for OBS Studio

Keep showing one macOS workspace while you work in another. Pin a group of windows in their current positions, or pick a full-screen app on another Space. OBS keeps the same sources in the scene when you switch desktops.

[![Build and release](https://github.com/rainmanjam/obs-pinned-desktop/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/rainmanjam/obs-pinned-desktop/actions/workflows/build.yml)
[![License](https://img.shields.io/badge/license-GPL--2.0--or--later-blue)](LICENSE)

**[Download the prerelease](https://github.com/rainmanjam/obs-pinned-desktop/releases) · [Install on Mac](docs/INSTALL.md) · [Windows and Linux prototypes](prototypes/README.md) · [Watch the demo](docs/verification/Desktop-3/Center-Multi-Window.mp4)**

![OBS recording of an orbit, a waveform and level meters. The badges show that another desktop is active.](docs/multi-window.png)

Three windows pinned on Desktop 3 while Desktop 5 was active. In this 1080p recording, all three graphics kept changing for 11.33 seconds with zero measured displacement. [See the frame checks and two full-screen recordings.](docs/verification.md)

## Choose your download

| Environment | Download | What works today |
| --- | --- | --- |
| macOS 15+ on Apple Silicon | [Mac ZIP · v0.2.0](https://github.com/rainmanjam/obs-pinned-desktop/releases/download/v0.2.0/obs-pinned-desktop-0.2.0-macos-arm64.zip) | Native OBS video source. Tested with OBS Studio 33.0.3 on macOS 27.4. |
| Windows | [Prototype ZIP · v0.2.0](https://github.com/rainmanjam/obs-pinned-desktop/releases/download/v0.2.0/obs-pinned-desktop-0.2.0-windows-linux-prototype.zip) | Experimental Python script to position existing Windows Graphics Capture sources. |
| Linux on X11 | Same prototype | Reads XComposite window positions and stacking order for a scene. |
| Linux on Wayland | Same prototype | Tiles existing PipeWire sources. Select individual windows in the portal. |

[Verify the downloads](https://github.com/rainmanjam/obs-pinned-desktop/releases/download/v0.2.0/SHA256SUMS.txt). The Mac build is ad hoc signed and **not notarized**. macOS may block it. [Build locally](docs/INSTALL.md#build-from-source) if needed. Windows and Linux still need end-to-end recording tests on real workspaces. [Platform details and test plan](docs/platforms.md).

## Try it in OBS on a Mac

1. Add **Sources → + → Pinned Desktop (macOS)** to a test scene and select the physical display.
2. **Multiple windows** — Arrange the windows on your target desktop. Click **Pin after delay**, switch there and wait for the countdown to finish. Leave **Only pin one display-sized window** off.
3. **One full-screen app** — Alternatively, click **Refresh full-screen apps** and use **Pin** next to the app. You can stay on the current desktop.
4. Check the OBS preview, switch desktops and start recording. Use **Check window frames** to see which windows are updating. Click **Cancel / clear pin** to end capture.

**Check for private windows before going live.** The countdown includes covered windows. They can become visible if a window in front disappears. Hiding the source leaves its streams running. Clear the pin to stop them.

## How it works

The Mac plugin snapshots the eligible windows at pin time. Each gets a separate [ScreenCaptureKit window stream](https://developer.apple.com/documentation/screencapturekit/sccontentfilter/init%28desktopindependentwindow%3A%29). Core Image composites the frames at the original positions, sizes and stacking order. Empty areas are black. There is no automatic fallback to the desktop in front of you.

- The plugin captures video only. It excludes the pointer, wallpaper, Dock and menu bar. Windows opened later need a new pin.
- An app may stop drawing in the background. Protected content, minimized windows or a changed window identity can give a frozen or black picture.
- The full-screen picker uses optional undocumented, read-only macOS metadata. When unavailable, the size-based list can also include maximized windows. The picker targets a single app window. Split View and separate dialogs can require a multi-window pin.
- Pins are cleared when OBS restarts. The plugin does not save window identifiers or images to disk.
- The isolated OBS test sessions reported one unattributed memory leak at shutdown. Long recordings and a broad range of third-party apps remain unverified.

[Installation and troubleshooting](docs/INSTALL.md) · [Report a bug](https://github.com/rainmanjam/obs-pinned-desktop/issues/new/choose) · [Contribute](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md)

This community plugin is independent of the OBS Project. Distributed under [GPL-2.0-or-later](LICENSE). See [third-party notices](NOTICE).
