#!/bin/bash
# Build the network outage test as a Windows program, convert it, and run it with sends that fail on request (drop.c).
# Opens no window, uses only this Mac's own 127.0.0.1, takes about 35 seconds. Passes on "netdrop: PASS" and exit 0.
D="$(cd "$(dirname "$0")/../.." && pwd)"; T="$D/tests/netdrop"; cd "$T" || exit 1; mkdir -p game run build; ln -sfn ../game run/data
i686-w64-mingw32-gcc -O1 -w -mwindows -o game/netdrop.exe netdrop.c -lwsock32 || exit 1
cd "$D"; rm -f tests/netdrop/build/netdrop
DAISY_FREETYPE=${DAISY_FREETYPE-/opt/homebrew/opt/freetype} DAISY_GUI32=1 venv/bin/python daisy/tools/build.py tests/netdrop/game tests/netdrop/build netdrop.exe --arch arm64 2>&1 | grep -vE 'PROBLEM|UNLIFTED|problems total|@P|invokers|up to date'
[ -x tests/netdrop/build/netdrop ] || { echo "netdrop: build failed"; exit 1; }
clang -arch arm64 -dynamiclib -o tests/netdrop/build/drop.dylib tests/netdrop/drop.c || exit 1
PE2_ROOT="$T/run" DYLD_INSERT_LIBRARIES="$T/build/drop.dylib" tests/netdrop/build/netdrop 2>&1 | grep -E '^(netdrop|sock|pe2: )'; r=${PIPESTATUS[0]}
echo "exit $r"; [ "$r" -eq 0 ]
