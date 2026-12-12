#!/usr/bin/env python3
"""threads.py <file from `sample`> [lines]: what each busy thread of the client spends its time on, waiting left out."""
import re, sys
from collections import Counter
IDLE = re.compile(r'semaphore_(timed)?wait|__workq_kernreturn|__psynch_cvwait|mach_msg2?_trap|__semwait_signal|^poll$|kevent|__ulock_wait|__psynch_mutexwait')
th, ths = None, {}
for l in open(sys.argv[1]):
    if l.startswith('Total number'): break
    m = re.match(r'^(\s*[+!:| ]*)(\d+) (.*)$', l.rstrip('\n'))
    if not m: continue
    if m[3].startswith('Thread_'): th = m[3]; ths[th] = []
    if th: ths[th].append((len(m[1]), int(m[2]), m[3]))
for th, rows in ths.items():
    own, total = Counter(), rows[0][1]
    for i, (d, n, t) in enumerate(rows):
        kids, j, cd = 0, i + 1, None
        while j < len(rows) and rows[j][0] > d:
            if cd is None: cd = rows[j][0]
            if rows[j][0] == cd: kids += rows[j][1]
            j += 1
        f = re.sub(r'\s+\(in.*', '', t); g = re.match(r'm_(\w+?)_(dll|exe)_B', f)
        own['GAME ' + g[1] if g else f] += n - kids
    busy = {f: n for f, n in own.items() if n and not IDLE.search(f)}
    if sum(busy.values()) < total * .01: continue
    wait = ', '.join(f'{f} {100 * n / total:.0f}%' for f, n in own.most_common(4) if IDLE.search(f) and n > total * .02)
    print(f"{th[:60]}\n  busy {100 * sum(busy.values()) / total:.1f}%   waiting: {wait}")
    for f, n in sorted(busy.items(), key=lambda x: -x[1])[:int(sys.argv[2]) if len(sys.argv) > 2 else 16]: print(f'  {100 * n / total:5.1f}%  {f[:90]}')
