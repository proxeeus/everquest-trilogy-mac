#!/bin/bash
# Rebuild the client (only what changed is recompiled). Fails if the link fails.
cd "$(dirname "$0")/.." || exit 1
rm -f build/eqgame
export DAISY_FREETYPE=${DAISY_FREETYPE-/opt/homebrew/opt/freetype}
venv/bin/python daisy/tools/build.py client build eqgame.exe --auto --arch arm64 2>&1 | grep -vE 'PROBLEM|UNLIFTED|problems total|@P|invokers|up to date|^modules:|^rewriting|^window layer'
[ -x build/eqgame ]
