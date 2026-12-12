#!/bin/bash
# stuck.sh <file.xmi> [sequence]: does the music synthesiser fall silent after the track?
D="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$D/tests/av"; mkdir -p game2 run2; ln -sfn ../game2 run2/data; cp -c "$D"/client/{mss32.dll,synthusr.dls} game2/ 2>/dev/null; cp -c "$D"/client/*.xmi game2/ 2>/dev/null
i686-w64-mingw32-gcc -O1 -w -o game2/stuck.exe stuck.c -luser32 -mwindows || exit 1; cd "$D"
[ -n "$NOBUILD" ] || DAISY_FREETYPE= DAISY_GUI32=1 venv/bin/python daisy/tools/build.py tests/av/game2 tests/av/build2 stuck.exe mss32.dll --arch arm64 2>&1 | grep -E 'FAILED|error'
PE2_ROOT="$D/tests/av/run2" PE2_TRACE_SND=1 PE2_SND_DUMP="$D/logs/stuck.f32" tests/av/build2/stuck "$@" 2>&1 | grep -E 'SEQ|peak'
