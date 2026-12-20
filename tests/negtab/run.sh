#!/bin/bash
# Build the negated-index switch test as a Windows program without relocations, convert it, run it.
# Opens no window. Passes on "negtab: PASS" and exit 0; the bug it guards against ends the run with exit code 73.
D="$(cd "$(dirname "$0")/../.." && pwd)"; T="$D/tests/negtab"; cd "$T" || exit 1; mkdir -p game run build; ln -sfn ../game run/data
i686-w64-mingw32-gcc -O1 -w -mwindows -Wl,--disable-dynamicbase,--disable-reloc-section -o game/negtab.exe negtab.c || exit 1
if i686-w64-mingw32-objdump -h game/negtab.exe | grep -q '\.reloc'; then echo "negtab.exe has relocations: the test would not test anything"; exit 1; fi
cd "$D"; rm -f tests/negtab/build/negtab
DAISY_FREETYPE=${DAISY_FREETYPE-/opt/homebrew/opt/freetype} DAISY_GUI32=1 venv/bin/python daisy/tools/build.py tests/negtab/game tests/negtab/build negtab.exe --arch arm64 2>&1 | grep -vE 'PROBLEM|UNLIFTED|problems total|@P|invokers|up to date'
[ -x tests/negtab/build/negtab ] || { echo "negtab: build failed"; exit 1; }
PE2_ROOT="$T/run" tests/negtab/build/negtab 2>&1 | grep -E '^(negtab|pe2: indirect)'; r=${PIPESTATUS[0]}
echo "exit $r"; [ "$r" -eq 0 ]
