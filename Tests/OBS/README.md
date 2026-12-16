# Center monitor recording tests

## Recheck the saved recordings

Run these commands from the project root with Python, OpenCV and NumPy. They decode the MP4 files, compare the data with the original MKV analyses and verify the captured window states against the helper apps' logs. No live screen access is required.

```sh
python3 Tests/OBS/verify-spaces.py
python3 Tests/OBS/verify.py --picker --evidence
python3 Tests/OBS/verify.py --evidence
```

## Repeat a live test

Use a Mac with three side-by-side displays, a 2560 × 1440 center screen, Xcode and OBS 33.0.3 with screen capture permission. Start outside a broadcast. The tests activate windows, switch Spaces and record locally. Use a fresh test directory for each run. To preserve a previous run, close the **CenterTest** instance and move its directory aside first.

Select one row. The default test uses an empty mode string.

| Mode | Test directory | Action |
| --- | --- | --- |
| `--multi-window` | `build/multi-obs` | Place three test windows on the third ordinary center desktop, pin them, switch to the fifth ordinary desktop and return |
| `--picker` | `build/picker-obs` | Create a full-screen clock, switch away, then select it from the list and start recording |
| Empty | `build/center-obs` | Pin a full-screen clock before switching away and returning |

For the multi-window run, create at least five regular desktops on the center display and keep the third empty. The helpers use undocumented macOS interfaces to assign only their own windows and observe Space membership. Numbering is relative to the initial list of ordinary center desktops. macOS can reorder the list as windows activate. All checks after setup use the original Space IDs. The test stops if another eligible window is present at pin time. The isolated OBS script also checks the exact window IDs and absence of audio devices before recording.

Use a terminal in the project root. The example selects the multi-window test. For either clock run, use `mode=--picker` or `mode=` instead. Use the freshly compiled Center helper to read the display UUID. The installed plugin is copied into a temporary OBS home. Add `--local-build` to the prepare command to test the plugin in `build/` instead.

```sh
mode=--multi-window
Tests/OBS/build-clocks.sh &&
display="$(build/center-obs/center-clock --center-uuid)" &&
Tests/OBS/build-clocks.sh ${mode} &&
python3 Tests/OBS/prepare.py ${mode} "$display" &&
Tests/OBS/launch.sh ${mode}
```

Wait for the test directory's `state` file to read `ready`. In a second terminal at the project root run the matching pair of commands. Leave the center monitor alone until the helpers close.

```sh
# Multi-window
Tests/OBS/run-spaces.sh &&
python3 Tests/OBS/verify-spaces.py build/multi-obs/recordings/*.mkv

# Picker
Tests/OBS/run-clocks.sh --picker &&
python3 Tests/OBS/verify.py --picker

# Full screen with a countdown
Tests/OBS/run-clocks.sh &&
python3 Tests/OBS/verify.py
```

Close only the CenterTest instance when finished. The MKV, logs, decoded frames and summary stay in the test directory. The original evidence in `docs/verification/` is unchanged. The proof of concept does not measure long-term resource usage or guarantee that an arbitrary app keeps drawing while off screen.
