#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Only the public headers are needed. Link to the local OBS installation.
fetch_headers() {
    local path=".deps/$1" url="$2" tag="$3" revision="$4" subdir="$5"
    if [[ ! -d "$path" ]]; then
        git clone --depth 1 --branch "$tag" --filter=blob:none --sparse "$url" "$path"
    fi
    if [[ "$(git -C "$path" rev-parse HEAD)" != "$revision" ]]; then
        echo "Unexpected revision in $path. Expected $tag ($revision)." >&2
        exit 1
    fi
    if [[ ! -d "$path/$subdir" ]]; then
        git -C "$path" sparse-checkout set "$subdir"
    fi
}
fetch_headers obs-studio https://github.com/obsproject/obs-studio.git 33.0.3 f2aa9ce69caa7239ef26660b5889de4f53d9880e libobs
fetch_headers simde https://github.com/simd-everywhere/simde.git v0.8.2 71fd833d9666141edcd1d3c109a80e228303d8d7 simde
