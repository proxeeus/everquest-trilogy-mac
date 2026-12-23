#!/bin/bash
# Functions lifted whole against the same functions lifted a block at a time (whole.c), on made-up memory. Opens no window.
# Then the time three of them take on a character's mesh laid out as the engine has it (speed.c).
# Needs the client in client/. run.sh [cases] [function...]: default 1500 cases of every function in runtime/whole
D="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$D" || exit 1; B=tests/whole/build; mkdir -p $B; BASE=0x10a0000; N=${1:-1500}; shift
LIST=daisy/runtime/whole/3b6211f3.txt; py="venv/bin/python -I -B"
lift() {   # name, DAISY_A64_WHOLE, what it depends on
    local n=$1 w=$2; shift 2; local k; k=$(cat "$@" client/eqgfx_dx7.dll | shasum); [ "$(cat "$B/$n.key" 2>/dev/null)" = "$k" ] && return
    mkdir -p "$B/$n"; rm -f "$B/$n"/*.c; DAISY_A64_WHOLE=$w $py daisy/pe2mac/lift_a64.py client/eqgfx_dx7.dll "$n" "$B/$n" --base $BASE | grep -E 'whole|Error'; echo "$k" > "$B/$n.key"
}
lift old 0 daisy/pe2mac/*.py & lift new 1 daisy/pe2mac/*.py $LIST & wait
$py tests/whole/build.py $B/old $B/new || exit 1
Z=$($py tests/whole/image.py client/eqgfx_dx7.dll $BASE $B/image) || exit 1
cc=(clang -target arm64-apple-macos13 -O2 -w -fno-strict-aliasing -Idaisy/runtime/arm64 -Idaisy/runtime); NEW=$(ls $B/new/new_*.o | grep -v _whole)
# shellcheck disable=SC2086
"${cc[@]}" -o $B/time tests/whole/whole.c $B/old/old_*.o $NEW $B/new/new_whole.o & "${cc[@]}" -o $B/cover tests/whole/whole.c $B/old/old_*.o $NEW $B/new/cover.o & wait
F=("$@"); [ ${#F[@]} = 0 ] && while read -r a o; do [[ $a =~ ^[0-9a-f]{8}$ ]] && [[ $o != *only-inline* ]] && F+=("$a"); done < $LIST
rm -f $B/*.seen $B/*.out
# shellcheck disable=SC2086
printf '%s\n' "${F[@]}" | xargs -P 7 -I A sh -c "WHOLE_SEEN=$B/A.seen $B/cover $B/image $BASE $N A $(echo $Z) > $B/A.out 2>&1; echo \$? >> $B/A.out"
bad=0; for a in "${F[@]}"; do sed '$d' "$B/$a.out"; [ "$(tail -1 "$B/$a.out")" = 0 ] || { bad=1; echo "$a FAILED"; }; done
$py - $B/new/new_whole.c $B "${F[@]}" <<'P'
import glob, re, sys
s = open(sys.argv[1]).read(); own = []; name = None
for m in re.finditer(r'^(?:__attribute__\S*\s+|static\s+)*void new_W([0-9a-f]{8})\(cpu_t \*restrict c\) \{|A64_AT\((?!a\))', s, re.M):
    if m[1]: name = f'{int(m[1], 16) - 0x10a0000 + 0x10000000:08x}'
    else: own.append(name)
seen = {int(x) for f in glob.glob(sys.argv[2] + '/*.seen') for x in open(f)}; low = []
for f in dict.fromkeys(own):
    ids = [i for i, o in enumerate(own) if o == f]; got = sum(i in seen for i in ids)
    if f in sys.argv[3:] and got < len(ids): low.append((got / len(ids), f'{f} {got}/{len(ids)}'))
print(f'places in the code reached: {len(seen)} of {len(own)}; not all of: ' + ', '.join(t for _, t in sorted(low)))
P
# shellcheck disable=SC2086
"${cc[@]}" -Itests/whole -o $B/speed tests/whole/speed.c $B/old/old_*.o $NEW $B/new/new_whole.o && $B/speed $B/image $BASE
[ $bad = 0 ] && echo "whole: all the same" || { echo "whole: FAILED"; exit 1; }
