#!/bin/bash
# Compare the client's text renderer with a Windows screenshot of the game: run.sh <screenshot.bmp>
S="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; cd "$(dirname "$0")" && F=/opt/homebrew/opt/freetype && clang -w rend.c -I$F/include/freetype2 -L$F/lib -lfreetype -o rend && python3 -I "$PWD/match.py" "$S"
