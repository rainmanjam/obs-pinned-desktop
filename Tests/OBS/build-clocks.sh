#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
folder=build/center-obs
source_file=Center.m
apps="CenterClock OtherDesktop"
if [[ ${1:-} == "--multi-window" ]]; then
    folder=build/multi-obs
    source_file=Spaces.m
    apps="MultiCharts MultiDestination"
elif [[ ${1:-} == "--picker" ]]; then
    folder=build/picker-obs
fi
mkdir -p "$folder"
clang -Wall -Wextra -Wno-unused-parameter -O2 -fobjc-arc -framework AppKit -framework CoreGraphics "Tests/OBS/$source_file" -o "$folder/center-clock"
for name in $apps; do
    app="$folder/$name.app"
    mkdir -p "$app/Contents/MacOS"
    cp "$folder/center-clock" "$app/Contents/MacOS/$name"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>local.obs-screens.$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
    codesign --force --sign - "$app"
done
