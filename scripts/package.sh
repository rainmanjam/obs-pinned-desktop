#!/bin/bash
# Package only the reviewed plugin, script and notices. Keep all build/test profiles private.
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="${1:-build/cmake-arm64/pinned-desktop.plugin}"
version="$(plutil -extract CFBundleShortVersionString raw Sources/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist")" == "$version" ]]
[[ "$(lipo -archs "$bundle/Contents/MacOS/pinned-desktop")" == arm64 ]]
codesign --verify --strict "$bundle"
base="obs-pinned-desktop-$version"
mac="$base-macos-arm64"
proto="$base-windows-linux-prototype"
mkdir -p build dist
work="$(mktemp -d "$PWD/build/package.XXXXXXXX")"
mkdir "$work/$mac" "$work/$proto" "$work/$mac/docs"
ditto "$bundle" "$work/$mac/pinned-desktop.plugin"
cp LICENSE NOTICE "$work/$mac/"
cp docs/SIMDe-LICENSE "$work/$mac/docs/"
cp docs/INSTALL.md "$work/$mac/INSTALL.md"
cp LICENSE prototypes/pinned_desktop.py prototypes/README.md "$work/$proto/"
(
    cd "$work"
    /usr/bin/zip -q -X -r "$mac.zip" "$mac"
    /usr/bin/zip -q -X -r "$proto.zip" "$proto"
    /usr/bin/unzip -q "$mac.zip" -d checked
    codesign --verify --strict "checked/$mac/pinned-desktop.plugin"
    /usr/bin/unzip -tq "$proto.zip"
    shasum -a 256 "$mac.zip" "$proto.zip" > SHA256SUMS.txt
    shasum -a 256 -c SHA256SUMS.txt
)
cp "$work/$mac.zip" "$work/$proto.zip" "$work/SHA256SUMS.txt" dist/
