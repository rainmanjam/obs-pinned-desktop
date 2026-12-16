#!/bin/bash
set -eu
case ${1:-} in
    --multi-window) folder=multi-obs ;;
    --picker) folder=picker-obs ;;
    "") folder=center-obs ;;
    *) exit 2 ;;
esac
cd "$(dirname "$0")/../../build/$folder"
test -f record.lua && test -d home && test ! -e state || exit 1
export HOME="$PWD/home" CFFIXED_USER_HOME="$PWD/home" PD_OBS_TEST="$PWD/"
echo $$ >obs-test.pid
exec /Applications/OBS.app/Contents/MacOS/OBS --multi --disable-updater --disable-missing-files-check --profile CenterTest --collection CenterTest >launch.log 2>&1
