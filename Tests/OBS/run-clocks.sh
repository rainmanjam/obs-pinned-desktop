#!/bin/bash
set -eu
folder=center-obs
if [[ ${1:-} == "--picker" ]]; then folder=picker-obs; fi
cd "$(dirname "$0")/../../build/$folder"
if [[ "$(cat state)" != ready || -e pin || -e finish ]]; then
    echo 'Prepare a new run and wait for the isolated OBS session to become ready.' >&2
    exit 1
fi
./OtherDesktop.app/Contents/MacOS/OtherDesktop --desktop >desktop.log 2>&1 &
desk=$!
for ((i=0;i<40;i++)); do
    if [[ -s desktop.pid ]]; then break; fi
    sleep 0.15
done
if [[ -e desktop.pid && "$(cat desktop.pid)" == "$desk" ]]; then
    ./CenterClock.app/Contents/MacOS/CenterClock >clock.log 2>&1
else
    echo 'No regular desktop window' >&2
    echo aborted > finish
fi
wait "$desk"
cat desktop.log clock.log events.txt
ls -l recordings
