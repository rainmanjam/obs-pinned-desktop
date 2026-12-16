#!/bin/bash
set -eu
cd "$(dirname "$0")/../../build/multi-obs"
if [[ "$(cat state)" != ready || -e pin || -e finish || -e desktop.pid ]]; then
    echo 'Expected a fresh, ready multi-window OBS test instance.' >&2
    exit 1
fi
./MultiDestination.app/Contents/MacOS/MultiDestination --destination >desktop.log 2>&1 &
desk=$!
for ((i=0;i<50;i++)); do
    if [[ -s desktop.pid ]]; then break; fi
    sleep 0.15
done
if [[ -e desktop.pid && "$(cat desktop.pid)" == "$desk" ]]; then
    ./MultiCharts.app/Contents/MacOS/MultiCharts >clock.log 2>&1 || echo aborted >finish
else
    echo aborted >finish
fi
wait "$desk"
cat desktop.log clock.log events.txt
[[ "$(cat finish)" == Finished ]]
