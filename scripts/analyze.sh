#!/bin/bash
# Full auto-analysis of the three client modules; writes function inventories to out/.
cd "$(dirname "$0")/.." || exit 1
export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
GH=$(ls -d /opt/homebrew/Cellar/ghidra/*/libexec | tail -1)
"$GH/support/analyzeHeadless" "$PWD/ghidra" EQTrilogy -import orig/eqgame.exe orig/eqmain.dll orig/eqgfx_dx7.dll -overwrite \
  -scriptPath "$PWD/scripts" -postScript ExportInventory.java "$PWD/out" -max-cpu 8
