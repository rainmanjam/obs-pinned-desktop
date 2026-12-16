# Windows and Linux feasibility

The native plugin is macOS-only. The [Windows and Linux prototype](../prototypes/README.md) uses existing OBS captures and arranges them in the current scene. The key experiment on each desktop environment is whether every app keeps supplying **new pixels** after the workspace switch. A successful first frame alone cannot answer that question.

| Environment | Window choice and placement | What needs a live test |
| --- | --- | --- |
| Windows 11 | Use the current virtual desktop's windows and save their positions in physical pixels. Start one Windows Graphics Capture session per window. | Do apps keep producing frames as the shell hides the first desktop? Can a new session start on an inactive desktop? |
| Linux with X11 | Read window manager desktop properties, stacking order and geometry. Capture redirected windows with XComposite. | Does the window manager unmap the windows at the switch? Do the app and compositor keep the image current? |
| Linux with Wayland | Request window streams through the ScreenCast portal and PipeWire. Provide manual layout or saved slots. | Can the portal select multiple windows? Does each stream stay live on a different workspace in GNOME and KDE? |

## Windows first

[IVirtualDesktopManager](https://learn.microsoft.com/en-us/windows/win32/api/shobjidl_core/nn-shobjidl_core-ivirtualdesktopmanager) can check desktop membership. Snapshot eligible top-level windows when the countdown ends. Save each HWND, owner PID, stacking order and [frame bounds](https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute) relative to the selected monitor. Test mixed display scaling and negative origins.

Use [CreateForWindow](https://learn.microsoft.com/en-us/windows/win32/api/windows.graphics.capture.interop/nf-windows-graphics-capture-interop-igraphicscaptureiteminterop-createforwindow) with [Windows Graphics Capture](https://learn.microsoft.com/en-us/windows/apps/develop/media-authoring-processing/screen-capture). Start with a single animated window and switch desktops before building a multi-window compositor. Check the window identity again on creation and close. If an app stops drawing, surface its last-frame age. Never switch to capturing the active monitor as a fallback.

## X11

Read [EWMH desktop membership and stacking order](https://specifications.freedesktop.org/wm/latest-single/) and translate client coordinates to the root window. [XCompositeNameWindowPixmap](https://manpages.debian.org/bullseye/libxcomposite-dev/XCompositeNameWindowPixmap.3.en.html) requires a viewable redirected window. A retained pixmap can outlive a window being unmapped. Its continued existence does not establish that it contains fresh content. Detect map and resize changes and reacquire the pixmap as needed. Record tested window managers separately.

## Wayland

Use the [XDG ScreenCast portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.ScreenCast.html) with window selection and multiple streams where supported. The user chooses what to share. The standard portal only advertises `position` for monitor streams. Individual window streams lack a portable desktop position and stacking order. Offer an OBS layout editor with saved positions. Describe any desktop-specific automatic arrangement separately.

## What counts as support

1. Record three animated windows with independent time codes and contrasting borders at 1080p30. Save their original geometry and order. Include a case with overlapping windows.
2. Switch to a different workspace on the same monitor for at least ten seconds. Confirm the workspace change independently. Return to the original workspace.
3. Decode the file and check each graphic, time code and edge. Record the longest hold, number of distinct readings and maximum position error. Check for unrelated content, including during transitions.
4. Separately test choosing a full-screen window **after** switching away. Report a freeze, a black frame and a rejected selection as different outcomes.
5. Test a closed window, reused handles, a minimized app, multiple monitors and capture permission denial. Confirm cleanup on stop and source removal.

The [macOS recording tests](../Tests/OBS/README.md) supply reference clips and measurements. Running their video decoder on another OS verifies the clips, not a capture implementation on that OS.
