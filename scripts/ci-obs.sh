#!/bin/bash
# Use an isolated official OBS installation inside the hosted macOS runner.
set -euo pipefail
: "${RUNNER_TEMP:?Run on the macOS CI runner}"
[[ "$(uname -m)" == arm64 ]]
cd "$RUNNER_TEMP"
dmg=OBS-Studio-33.0.3-macOS-Apple.dmg
curl --fail --location --retry 3 --output "$dmg" "https://github.com/obsproject/obs-studio/releases/download/33.0.3/$dmg"
echo "92212873b6f84c54285203cac3f846590ac00dfad76b312cf266100ff5edf0c8  $dmg" | shasum -a 256 -c -
mount="$RUNNER_TEMP/obs-volume"
mkdir -p "$mount"
hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$dmg"
trap 'hdiutil detach "$mount"' EXIT
ditto "$mount/OBS.app" "$RUNNER_TEMP/OBS.app"
test -f "$RUNNER_TEMP/OBS.app/Contents/Frameworks/libobs.framework/libobs"
