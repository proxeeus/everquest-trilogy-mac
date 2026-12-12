#!/bin/bash
# Build the sound, music and text test as a Windows program, convert it, run it
D="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$D/tests/av" || exit 1; mkdir -p game run; ln -sfn ../game run/data
i686-w64-mingw32-gcc -O1 -w -D DCH=2 -D DBITS=16 -D DRATE=22050 -D DIGV=11 -D DIGW=32 -o game/avtest.exe avtest.c -lole32 -lgdi32 -luser32 -mwindows || exit 1
cp -c "$D"/client/{mss32.dll,synthusr.dls,airplane.xmi,eqw2.ini} game/ 2>/dev/null
cd "$D"; rm -f tests/av/build/avtest; DAISY_FREETYPE=${DAISY_FREETYPE-/opt/homebrew/opt/freetype} DAISY_GUI32=1 venv/bin/python daisy/tools/build.py tests/av/game tests/av/build avtest.exe mss32.dll --arch arm64 2>&1 | grep -vE 'PROBLEM|UNLIFTED|problems total|@P|invokers|up to date'
PE2_ROOT="$D/tests/av/run" PE2_TRACE_SND=1 PE2_SND_DUMP="$D/logs/av.f32" tests/av/build/avtest > logs/av.log 2>&1 & P=$!
for ((i=0;i<${1:-25};i++)); do kill -0 $P 2>/dev/null || break; /bin/sleep 1; done; kill $P 2>/dev/null
grep -vE '^w32:|floating' logs/av.log | cut -c1-210 | tail -55
