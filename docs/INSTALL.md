# Installing Pinned Desktop on macOS

Use an Apple Silicon Mac running macOS 15 or newer and native [OBS Studio 33.0.3](https://github.com/obsproject/obs-studio/releases/tag/33.0.3). This prerelease was tested on macOS 27.4. Intel builds, OBS under Rosetta and earlier OBS releases have not been tested.

## Install the download

1. Quit OBS. Download the **macos-arm64** ZIP and `SHA256SUMS.txt` from the [release page](https://github.com/rainmanjam/obs-pinned-desktop/releases). GitHub's source archives are for building the plugin.
2. To check the download, run `shasum -a 256` followed by a space and the path to the ZIP in Terminal. Compare the output with the matching line in `SHA256SUMS.txt`.
3. Unzip the archive. In Finder press **Shift-Command-G** and open `~/Library/Application Support/obs-studio/plugins/`. Create the `plugins` folder if needed. Move **pinned-desktop.plugin** from the archive into that folder. For an upgrade, keep the previous bundle outside the plugin folder until you have tested the new version.
4. Start OBS. Allow OBS in **System Settings → Privacy & Security → Screen & System Audio Recording** if prompted, then relaunch OBS. Add **Pinned Desktop (macOS)** from the Sources menu.

The ZIP uses a local ad hoc signature. It has no Developer ID signature or Apple notarization. [macOS may block downloaded plug-ins](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). If blocked, use the source build below. Leave system security protections enabled.

## First capture

Start with an empty test scene and no live output. Select the display with your windows. Use **Pin after delay** and move to that desktop before the countdown expires. Allow a couple of seconds for the streams to start. Switch away and check that a clock or animation continues to change. Click **Check window frames** twice, several seconds apart. Static images can hold their last frame.

To select a single app off screen, put it into native full screen first, return to OBS, then choose **Refresh full-screen apps → Pin**. Choose by app name and window number. If the list is empty, refresh after a desktop transition or use **Only pin one display-sized window** with the countdown. This picks the frontmost regular window covering at least 95% of both display dimensions. A maximized window can also qualify.

Optional shortcuts live under **Settings → Hotkeys**. **Pin visible windows now** skips the countdown. **Clear pinned windows** stops the streams. Use the countdown when global shortcuts are unavailable.

## Troubleshooting

- **Missing source** — Check the [OBS plugin directory](https://obsproject.com/kb/plugins-guide), architecture and OBS version. The path should end with `plugins/pinned-desktop.plugin/Contents/Info.plist`. Check **Help → Log Files → View Current Log** for loading errors.
- **Stale or black capture** — Check the screen recording permission and try an animated clock. Re-pin after moving, resizing, relaunching or entering full screen. Applications can pause off screen.
- **Unexpected windows** — Clear the pin. The countdown includes windows behind other windows. Separate private windows before pinning and check the preview again.
- **High resource use** — Each window has its own stream. Reduce the number of pinned windows or try a 15 fps limit.
- **Remove or roll back** — Quit OBS and move only `pinned-desktop.plugin` out of the plugin folder. Restore the previous copy if needed. Relaunch OBS.

## Build from source

Install Xcode with its command-line tools, Git and OBS in `/Applications/OBS.app`. Download the matching GitHub source archive, unpack it and open Terminal in its root. Review the source before running the build. The build fetches pinned OBS and SIMDe headers. A local signature is applied on your Mac.

```sh
make
make test
make install
```

Run the tests from a logged-in graphical session. Quit OBS before `make install`. For the CMake preset and packaging workflow, see [CONTRIBUTING.md](https://github.com/rainmanjam/obs-pinned-desktop/blob/main/CONTRIBUTING.md).
