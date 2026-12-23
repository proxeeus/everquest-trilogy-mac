"""build.py <lifted folder>...: compile what a lift wrote, only the files whose text changed since their object was made"""
import hashlib, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
CC = 'clang -target arm64-apple-macos13 -O2 -w -fno-strict-aliasing -Idaisy/runtime/arm64 -Idaisy/runtime'.split()
sha = lambda *p: hashlib.sha1(b''.join(open(x, 'rb').read() for x in p)).hexdigest()
jobs = []
for d in sys.argv[1:]:
    hs = [f'{d}/{f}' for f in sorted(os.listdir(d)) if f.endswith('.h')] + ['daisy/runtime/arm64/x86cpu.h', __file__]
    for f in sorted(os.listdir(d)):
        if not f.endswith('.c'): continue
        jobs.append((f'{d}/{f}', f'{d}/{f[:-2]}.o', [], hs))
        if f.endswith('_whole.c'): jobs.append((f'{d}/{f}', f'{d}/cover.o', ['-DA64_AT(a)=whole_at(__COUNTER__)', '-include', 'tests/whole/at.h'], hs))
    keep = {os.path.basename(o) for _, o, _, _ in jobs}
    for f in os.listdir(d):
        if f.endswith('.o') and f not in keep: os.remove(f'{d}/{f}')     # of a file the lift no longer writes
def one(j):
    c, o, more, hs = j; k = sha(c, *hs)
    if os.path.exists(o) and os.path.exists(o + '.key') and open(o + '.key').read() == k: return 0
    r = subprocess.run(CC + more + [f'-I{os.path.dirname(c)}', '-c', c, '-o', o]).returncode
    if not r: open(o + '.key', 'w').write(k)
    return r or -1
r = list(ThreadPoolExecutor(8).map(one, sorted(jobs, key=lambda j: -os.path.getsize(j[0]))))
print(f'compiled {sum(x == -1 for x in r)} of {len(r)} files'); sys.exit(any(x > 0 for x in r))
