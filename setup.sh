#!/bin/bash
# setup.sh <EverQuest Trilogy folder>
# Build the native Mac client from your own copy of the game. The game folder is only read: a copy is made in client/.
set -e
DAISY_COMMIT=ad7f83d2211cc0b3f91a06b75d45bbc4fe5d2886
GAME_SHA=ee124a75d46aa61197e9160598c567237573bd656a32865637765165274b3cfa   # eqgame.exe, 21 August 2001
cd "$(dirname "$0")"; D="$PWD"; GAME="$1"
die() { echo "setup: $*" >&2; exit 1; }
[ -f "$GAME/eqgame.exe" ] || die "give the folder that holds eqgame.exe: ./setup.sh \"/path/to/EverQuest Trilogy\""
[ "$(uname -m)" = arm64 ] || die "an Apple silicon Mac is needed"
command -v clang >/dev/null || die "install Apple's command line tools: xcode-select --install"
PY=$(command -v python3.14 || command -v python3.13 || command -v python3.12) || die "Python 3.12 or later is needed: brew install python@3.13"
FT=${DAISY_FREETYPE-/opt/homebrew/opt/freetype}   # empty: build without it
[ -z "$FT" ] || [ -f "$FT/lib/libfreetype.a" ] || die "FreeType is needed: brew install freetype"
[ -z "$FT" ] || [ -f "$(dirname "$FT")/libpng/lib/libpng16.a" ] || die "libpng is needed: brew install libpng"
for f in eqmain.dll eqgfx_dx7.dll eaxman.dll mss32.dll smackw32.dll; do [ -f "$GAME/$f" ] || die "$f is missing from the game folder"; done
[ "$(shasum -a 256 "$GAME/eqgame.exe" | cut -c1-64)" = "$GAME_SHA" ] || echo "setup: this eqgame.exe is not the one this was made for; pointer syncing will be off and other things may break"

if [ ! -d daisy ]; then
  echo "== DAISY, at the commit the patch was made for"
  git init -q daisy; git -C daisy fetch -q --depth 1 https://github.com/nullmoth/daisy.git $DAISY_COMMIT; git -C daisy checkout -q -b eq-client FETCH_HEAD
  git -C daisy apply "$D/patches/daisy-eq.patch"
fi
[ -x venv/bin/python ] || { echo "== Python with Capstone"; "$PY" -m venv venv; venv/bin/pip install -q --disable-pip-version-check capstone==5.0.9; }
if [ ! -d client ]; then
  echo "== a copy of the game, without Windows-only wrappers, hooks and patchers' leftovers"
  mkdir client; for f in "$GAME"/*; do n=$(basename "$f"); [ -f "$f/setup.sh" ] && continue   # this project, kept inside the game folder
    case "$n" in D3D8.dll|D3D9.dll|D3DImm.dll|DDraw.dll|d3drm.dll|wsock32.dll|eqw.dll|eqw.exe|eqwgfix.exe|eqmain.backup.dll|dgVoodoo*|testeqgame.exe|testeverquest.exe|tutorial.exe|EQ0*.bmp) ;;
      *) cp -Rcp "$f" client/ 2>/dev/null || cp -Rp "$f" client/ ;; esac; done
fi
mkdir -p run logs build; ln -sfn ../client run/data
echo "== converting the game to Apple silicon (a few minutes the first time)"; scripts/build.sh; scripts/mkapp.sh
echo "== done: open \"$D/EverQuest Trilogy.app\""
