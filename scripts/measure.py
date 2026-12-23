#!/usr/bin/env python3
"""measure.py [now | <minutes to wait>]: in the zone the client is in, or once it has entered one from now on, its processor use and what each
thread spends it on. Settles for 20 seconds first, so loading is not counted."""
import os, re, subprocess, sys, time
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'); now = sys.argv[1:] == ['now']; t0 = 0 if now else time.time(); end = time.time() + 60 * (1 if now else float(sys.argv[1] if len(sys.argv) > 1 else 20))
run = lambda *a: subprocess.run(a, capture_output=True, text=True).stdout
def pid(): p = run('pgrep', '-x', 'eqgame').split(); return p[-1] if p else None
def zone():      # the last zone entered after t0
    z = None
    for m in re.finditer(r'\[(\w+ \w+ +\d+ [\d:]+ \d+)\]\S*Start world done\. \((\w+)\)', open(os.path.join(D, 'client/dbg.txt'), errors='replace').read()):
        t = time.mktime(time.strptime(m[1])); z = (m[2], t) if t >= t0 - 1 else z
    return z if z and z[0] != 'load' else None
while time.time() < end:
    p, z = pid(), zone()
    if not p or not z or time.time() - z[1] < 20: time.sleep(2); continue
    cpu = [l.split() for l in run('top', '-l', '8', '-s', '2', '-pid', p, '-stats', 'pid,cpu,mem').split('\n') if l.startswith(p)][1:]
    fps = os.path.expanduser('~/Library/Logs/DAISY/fps'); fps = open(fps).read().strip() if os.path.exists(fps) and time.time() - os.path.getmtime(fps) < 30 else 'frames not counted (an older client?)'   # before the profile, which pauses the client
    f = os.path.join(D, 'logs/sample.txt'); os.path.exists(f) and os.remove(f); run('sample', p, '5', '-file', f)
    if pid() != p or zone() != z or not os.path.exists(f): continue          # closed or zoned meanwhile: again
    log = [l for l in open(os.path.expanduser('~/Library/Logs/DAISY/eqgame.log'), errors='replace') if 'with a z-buffer' in l]
    v = sorted(float(c[1]) for c in cpu); print(fps); print(f'zone {z[0]}; {log[-1].split("target ")[-1].strip() if log else ""}\nprocessor: {v[len(v) // 2]:.0f}% of a core (from {v[0]:.0f} to {v[-1]:.0f}), memory {cpu[-1][2]}')
    sys.stdout.flush(); subprocess.run([sys.executable, os.path.join(D, 'scripts/threads.py'), f]); break
else: print('no zone entered in that time')
