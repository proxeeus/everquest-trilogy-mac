#!/bin/bash
# Build, bundle and open the client; print its process
cd "$(dirname "$0")/.." || exit 1
pkill -f 'EverQuest Trilogy.app/Contents/MacOS/eqgame'; scripts/build.sh || exit 1
scripts/mkapp.sh >/dev/null; open -n "EverQuest Trilogy.app"; /bin/sleep "${1:-7}"; pgrep -lf 'EverQuest Trilogy.app'
