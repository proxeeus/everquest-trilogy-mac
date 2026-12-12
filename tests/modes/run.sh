#!/bin/bash
# The game's window at each resolution: run.sh [full | press] [seconds at each] [sizes]. Window, full screen, pointer
D="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$D/tests/modes" || exit 1; mkdir -p game run; ln -sfn ../game run/data
i686-w64-mingw32-gcc -O1 -w -o game/modetest.exe modetest.c -lgdi32 -luser32 -mwindows || exit 1
cd "$D"; rm -f tests/modes/build/modetest; DAISY_FREETYPE=${DAISY_FREETYPE-/opt/homebrew/opt/freetype} DAISY_GUI32=1 venv/bin/python daisy/tools/build.py tests/modes/game tests/modes/build modetest.exe --arch arm64 2>&1 | grep -E 'FAILED|error|linked'
X=; if [ "$1" = press ]; then shift; clang -dynamiclib -framework Cocoa -o tests/modes/run/press.dylib tests/modes/press.m || exit 1; X=$D/tests/modes/run/press.dylib; fi
if [ "$1" = full ]; then shift; defaults write modetest FullScreen -bool YES; else defaults delete modetest FullScreen 2>/dev/null; fi
S="$1"; shift; [ $# = 0 ] && set -- 640x480 1280x800 1512x945 2048x1280 3024x1890 640x480
DYLD_INSERT_LIBRARIES=$X PE2_ROOT="$D/tests/modes/run" W64_MODE_TRACE=1 tests/modes/build/modetest "${S:-1}" "$@" 2>&1 | grep -vE '^w32:|floating'
