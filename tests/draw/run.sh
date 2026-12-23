#!/bin/bash
# Direct3D 7 drawing against an earlier version of it: every pixel of made-up crowds has to be the same. Opens no window.
# run.sh [times] [commit]: the version to compare with (default: the last one before draws were packed); with "times" the
# time each takes too, one after the other ("as it was" is that version untouched).
# "before" gets a vertex buffer it cannot fill. With its own 32 MB it stopped in the middle of the big frames, and where
# see-through triangles lie over each other a pass cut in two comes out differently in a few pixels (25 of 1024000): the
# GPU's rounding, not the drawing.
D="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$D" || exit 1; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0
times=; [ "$1" = times ] && { times=1; shift; }
git show "${1:-3cfe1b0}:daisy/runtime/d3d7.m" > "$T/was.m" || exit 1; cp daisy/runtime/d3d7.m "$T/now.m"
sed 's/^#define RING (32u << 20)/#define RING (512u << 20)/' "$T/was.m" > "$T/before.m"
grep -q '^#define RING (512u << 20)' "$T/before.m" || { echo "draw: the buffer's size was not found"; exit 1; }
for v in was before now; do clang -O2 -w -fno-objc-arc -arch arm64 -Idaisy/runtime -DVERSION="\"$T/$v.m\"" -o "$T/$v" tests/draw/drawtest.m -framework Metal -framework Foundation -framework IOSurface -framework CoreGraphics -framework CoreText -framework AppKit & done; wait
scenes=("10 1280 800 1" "90 1280 800 1" "90 1280 800 .1" "140 1280 800 1" "90 3024 1890 .5")
# shellcheck disable=SC2086
for i in "${!scenes[@]}"; do for v in before now; do "$T/$v" ${scenes[i]} > "$T/$v.$i" 2>/dev/null & done; done; wait
for i in "${!scenes[@]}"; do
    b=$(cat "$T/before.$i"); n=$(cat "$T/now.$i"); r=DIFFERENT
    if [[ ${n%% *} =~ ^[0-9a-f]{16}$ ]] && [ "${b%% *}" = "${n%% *}" ]; then r="same pixels"; else bad=1; fi
    n=${n#* }; echo "$r: ${n%%:*}"
done
# shellcheck disable=SC2086
[ -n "$times" ] && for a in "${scenes[@]}"; do for v in was now; do printf '%-10s' "${v/was/as it was}"; "$T/$v" $a 2>/dev/null | cut -d' ' -f2-; done; done
sed -n '/^int pe2_eq_page/,/^}/p' daisy/runtime/eqclient.c > "$T/page.h"   # the real one, tried by page.m
for t in overflow blt page; do clang -O2 -w -fno-objc-arc -arch arm64 -Idaisy/runtime -Itests/draw -DVERSION="\"$T/now.m\"" -DPAGE="\"$T/page.h\"" -o "$T/$t" tests/draw/$t.m -framework Metal -framework Foundation -framework IOSurface -framework CoreGraphics -framework CoreText && "$T/$t" 2>"$T/err" || { bad=1; grep -v '^d3d7: vertices' "$T/err" | head -5; }; done
[ $bad = 0 ] && echo "draw: all the same" || { echo "draw: FAILED"; exit 1; }
