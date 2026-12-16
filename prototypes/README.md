# Pinned Desktop • Windows and Linux prototype

This experimental Python script positions **existing** OBS window captures. It does not start a stream or recording, ask for desktop permissions, or launch a capture process. OBS and the operating system provide the images. A workspace change can still cause a source to stall or go black. Live background recording has only been verified with the separate macOS plugin.

## Setup

1. Use OBS Studio 33 with [Python scripting support](https://docs.obsproject.com/scripting). Open **Tools → Scripts**. If needed, configure a compatible Python installation under **Python Settings**. Add `pinned_desktop.py` with **+**.
2. Use a new or duplicated test scene containing 1–16 visible, unlocked, uncropped window captures. Add one per app window and let the sources finish loading. Do not include groups, a camera or a display capture. Keep recording and streaming off while arranging.
3. Follow the platform instructions. Check **Script Log** for status. The script locks the new positions. **Restore previous layout** restores the previous transforms, stacking order and locks while the script is loaded and the scene items are unchanged. Reloading the script discards the in-memory backup. Changes to the scene itself persist in OBS.
4. Check the preview. Start a local recording and switch workspaces for ten seconds. Review the saved file for movement, unexpected content and freezes.

## Windows

Choose **Window Capture**, explicitly set the capture method to **Windows Graphics Capture**, and select a unique, stable window title. Use strict title matching where available. Arrange the target windows fully inside one monitor. Press **Pin desktop positions after delay** and switch to the target virtual desktop before the timer expires. The helper reads visible Win32 window bounds or the client area and matches title, window class and executable. Minimized, hidden, ambiguous and renamed windows can fail the check. The helper does not force an app to draw on an inactive desktop.

## Linux with X11

Choose **Window Capture (Xcomposite)** for each window. Use an EWMH-compatible window manager and install `xprop`, `xwininfo` and `xrandr` (Debian/Ubuntu packages `x11-utils` and `x11-xserver-utils`). The tools must be available in the OBS process environment. Flatpak isolation may prevent access. Keep each client fully on the same monitor. Click **Pin desktop positions after delay** and switch to the target workspace. XComposite may stop updating if the window manager unmaps a client. Reselect targets if an app restarts.

## Linux with Wayland

Use a separate **Screen Capture (PipeWire)** source for each window and choose **Window** in the system picker. Check that each source shows one intended window. The script cannot distinguish a monitor stream from a window picked through the same PipeWire source. Click **Tile selected window sources now**. The portable portal omits window positions. Unlock and arrange the results manually if desired. One source fits inside the full canvas.

The script preserves aspect ratio and adds no audio. Existing OBS sources retain their own audio and cursor settings. OBS may rematch a capture after a window closes. Review your recording before sharing.

[Report a reproducible issue](https://github.com/rainmanjam/obs-pinned-desktop/issues/new/choose) · [Platform design and limitations](https://github.com/rainmanjam/obs-pinned-desktop/blob/main/docs/platforms.md)

Released under GPL-2.0-or-later. See LICENSE.
