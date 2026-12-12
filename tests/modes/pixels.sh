#!/bin/bash
# 2D drawing on surfaces, checked pixel by pixel; opens no window
D="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$D/tests/modes" || exit 1; mkdir -p game2 run2; ln -sfn ../game2 run2/data
i686-w64-mingw32-gcc -O1 -w -o game2/pixels.exe pixels.c -lgdi32 -luser32 -mwindows || exit 1
cd "$D"; rm -f tests/modes/build2/pixels; DAISY_FREETYPE=${DAISY_FREETYPE-/opt/homebrew/opt/freetype} DAISY_GUI32=1 venv/bin/python daisy/tools/build.py tests/modes/game2 tests/modes/build2 pixels.exe --arch arm64 2>&1 | grep -E 'FAILED|error'
PE2_ROOT="$D/tests/modes/run2" tests/modes/build2/pixels 2>&1 | grep -vE '^w32:'
