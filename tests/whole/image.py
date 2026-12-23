"""image.py <pe> <base> <out>: the module as it lies in memory at that base, relocated, one flat file"""
import struct, sys
b = open(sys.argv[1], 'rb').read(); base = int(sys.argv[2], 0); u = lambda f, o: struct.unpack_from('<' + f, b, o)[0]
h = u('I', 0x3c); n = u('H', h + 6); opt = h + 24; size = u('I', opt + 56); hs = u('I', opt + 60); im = bytearray(size); im[:hs] = b[:hs]; raw = []
for k in range(n):
    s = opt + u('H', h + 20) + 40 * k; vs, va, rs, ro = struct.unpack_from('<4I', b, s + 8); m = min(rs, vs or rs); im[va:va + m] = b[ro:ro + m]; raw.append((va, va + m, va + max(vs, rs), u('I', s + 36)))
r, rn = struct.unpack_from('<2I', b, opt + 96 + 40); d = base - u('I', opt + 28); at = r
while d and at < r + rn:
    page, ln = struct.unpack_from('<2I', im, at)
    for o in range(at + 8, at + ln, 2):
        e = struct.unpack_from('<H', im, o)[0]
        if e >> 12 == 3: a = page + (e & 4095); struct.pack_into('<I', im, a, (struct.unpack_from('<I', im, a)[0] + d) & 0xffffffff)
    at += ln
open(sys.argv[3], 'wb').write(im)
# what the file does not fill (variables that start as zero): made-up contents in the test
print(' '.join(f'{x + base:#x} {z + base:#x}' for w, x, z, f in raw if f & 0x80000000 and z > x))
