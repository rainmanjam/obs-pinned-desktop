# Verification

## Three windows on Desktop 3 while using Desktop 5

[Watch the multi-window recording](verification/Desktop-3/Center-Multi-Window.mp4) · [Results](verification/Desktop-3/verification.json) · [Original layout](verification/Desktop-3/layout.json)

The isolated OBS 33.0.3 test used three normal windows from one test app on the 2560 × 1440 center monitor. At setup the third and fifth regular desktops were Space IDs 154 and 156. Mission Control reordered the desktops during the run. The app tracked the original IDs, checked each window's membership and logged the center display's active Space. The numbered badges refer to the initial order. The OBS script required an exact match to all three test window IDs before recording.

The orange badges span 4.10–15.43 seconds in the 1080p30 recording. While the other desktop was active, each window showed 225 distinct readings across 340 frames. A second check masked the time codes and labels and found 224 changes in each animated graphic. The longest reading held for three frames (0.10 s). All four measured edges of every window matched the original Quartz bounds scaled to the canvas across all 557 frames.

| Window | Canvas position (x, y) | Size | Maximum measured edge error |
| --- | --- | --- | --- |
| A · Orbit | 72, 84 | 840 × 900 | 0 px |
| B · Signal | 936, 84 | 912 × 426 | 0 px |
| C · Levels | 936, 558 | 912 × 426 | 0 px |

## Selecting a full-screen window after switching away

[Watch the picker recording](verification/Full-Screen-Picker/Inactive-Full-Screen.mp4) · [Results](verification/Full-Screen-Picker/verification.json) · [OBS script events](verification/Full-Screen-Picker/events.txt)

OBS 33.0.3 loaded version 0.2.0 in an isolated profile. A Lua test pressed the source's refresh and pin buttons only after the full-screen clock was off screen. The first 290 frames contained 172 distinct clock readings over 9.67 seconds before returning to the clock. All 383 frames matched the app's log. Each real OBS test session reported one unattributed memory leak at shutdown. See [the test instructions](../Tests/OBS/README.md) to recheck the clips or repeat the live tests.

## Full-screen recording in OBS on the center monitor

[Watch the recording](verification/Center-Monitor-OBS.mp4) · [Frame counts](verification/verification.json) · [Session log](verification/session.txt)

On December 16, 2026, OBS Studio 33.0.3 on macOS 27.4 (26D5036g) recorded the installed plugin in an isolated test profile. A separate clock app entered native full screen on the center monitor (2560 × 1440, display 1). The test switched that monitor to an ordinary desktop and back. The clock used AppKit to log its full-screen state, display, window ID and whether its Space was active. It drew the same information about activity and a binary time code into the picture.

| Recording time | Center monitor | Frames decoded at 1080p30 | Distinct clock readings |
| --- | --- | ---: | ---: |
| 0–4.13 s | Full-screen clock | 124 | 78 |
| 4.13–13.57 s | Other desktop, orange badge in recording | 283 | 179 |
| 13.57–16.57 s | Full-screen clock | 90 | 58 |

All 497 frames matched the [clock log](verification/clock.csv). During the switch away, the clock advanced from 00:08.25 to 00:17.65 in the recording. No reading went backward or held longer than three video frames (0.10 s) during that interval. The MP4 and the original OBS MKV have identical decoded video. The MP4 omits the silent audio track. The test used an app designed to keep drawing in the background. Other apps can behave differently.

To recheck the [decoded frames](verification/decoded.csv) offline, run `python3 Tests/OBS/verify.py --evidence` with OpenCV and NumPy installed. The OBS shutdown log separately reported one memory leak without identifying its source.

## Earlier capture and layout tests

On the development Mac Studio running macOS 27.4, the test app counted changes to the color of a moving swatch at each window's pinned location. It used AppKit to verify the source windows were outside the active Space at the start and end of the measurement.

| Test | Result while the source Space was inactive |
| --- | --- |
| Two animated windows | 57 sampled pixel changes in each window |
| One app filling a 1440 × 2560 display in full-screen mode | 55 sampled pixel changes |

These earlier tests exercised capture and compositing with the test process's own windows. Separate tests verified source creation, properties, cancellation and destruction with OBS 33.0.3's libobs. Global hotkeys and individual third-party apps' background drawing behavior remain unverified.

The recordings contain only the project’s test artwork. Published log extracts omit machine uptime, wall-clock timestamps, local names and process identifiers. The remaining Space and window IDs tie each frame to its test window.
