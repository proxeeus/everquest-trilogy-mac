#!/usr/bin/env python3
"""icon.py <program.exe> [<out.icns>]: the icons a Windows program carries; with a second argument, its first one as a
Mac icon. The picture is read from your own copy of the game and is never part of this repository."""
import os, struct, subprocess, sys, tempfile, zlib

def resources(b):
    """{type: {id: bytes}} of a 32-bit program"""
    pe = struct.unpack_from('<I', b, 0x3c)[0]; n, opt = struct.unpack_from('<H', b, pe + 6)[0], struct.unpack_from('<H', b, pe + 20)[0]
    secs = [struct.unpack_from('<IIII', b, pe + 24 + opt + 40 * i + 8) for i in range(n)]           # size, address, file size, file offset
    at = lambda rva: next(rva - va + raw for sz, va, rs, raw in secs if va <= rva < va + max(sz, rs))
    root = at(struct.unpack_from('<I', b, pe + 24 + 96 + 16)[0]); out = {}
    def walk(d, path):
        named, ids = struct.unpack_from('<HH', b, root + d + 12)
        for i in range(named + ids):
            k, o = struct.unpack_from('<II', b, root + d + 16 + 8 * i)
            if o & 0x80000000: walk(o & 0x7fffffff, path + [k])
            else: rva, size = struct.unpack_from('<II', b, root + o); p = at(rva); out.setdefault(path[0], {}).setdefault(path[1], b[p:p + size])
    walk(0, []); return out

def picture(d):
    """an icon's image as (width, height, RGBA bytes)"""
    size, w, h, _, bpp = struct.unpack_from('<IiiHH', d); h //= 2; used = struct.unpack_from('<I', d, 32)[0]
    pal = size; ncol = (used or 1 << bpp) if bpp <= 8 else 0; px = pal + 4 * ncol; st = (w * bpp + 31) // 32 * 4; mask = px + st * h; mst = (w + 31) // 32 * 4; o = bytearray(w * h * 4)
    for y in range(h):
        for x in range(w):
            r = px + (h - 1 - y) * st
            if bpp <= 8: v = d[r + x * bpp // 8] >> (8 - bpp - x * bpp % 8) & (1 << bpp) - 1; c = d[pal + 4 * v:pal + 4 * v + 3]; a = 255
            else: q = r + x * bpp // 8; c = d[q:q + 3]; a = d[q + 3] if bpp == 32 else 255
            if bpp != 32 and d[mask + (h - 1 - y) * mst + x // 8] >> (7 - x % 8) & 1: a = 0
            o[4 * (y * w + x):4 * (y * w + x) + 4] = bytes((c[2], c[1], c[0], a))
    return w, h, bytes(o)

def png(w, h, px):
    ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    return b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)) + ch(b'IDAT', zlib.compress(b''.join(b'\0' + px[4 * w * y:4 * w * (y + 1)] for y in range(h)))) + ch(b'IEND', b'')

def main():
    r = resources(open(sys.argv[1], 'rb').read()); groups = r.get(14, {}); best = None
    for g, d in groups.items():
        for i in range(struct.unpack_from('<H', d, 4)[0]):
            w, h, col, _, _, bpp, size, rid = struct.unpack_from('<BBBBHHIH', d, 6 + 14 * i); e = (w or 256, bpp or {2: 1, 16: 4}.get(col, 8), rid)
            if len(sys.argv) < 3: print(f'icon {g}: {w or 256}x{h or 256}, {e[1]} bits a pixel')
            if g == min(groups) and (best is None or e > best): best = e
    if len(sys.argv) < 3: return
    if best is None: sys.exit('no icon in ' + sys.argv[1])
    w, h, px = picture(r[3][best[2]])
    with tempfile.TemporaryDirectory() as t:
        s = os.path.join(t, 'i.iconset'); os.mkdir(s)
        for n in (16, 32, 128, 256, 512):
            for k in (1, 2):
                m = n * k; q = bytearray(m * m * 4); f = max(1, w // m)
                for y in range(m):      # larger: whole pixels, as sharp as it was drawn; smaller: the average of those that fall together
                    for x in range(m):
                        c = [px[4 * ((y * h // m + v) * w + x * w // m + u):][:4] for v in range(f) for u in range(f)]; a = sum(p[3] for p in c)
                        q[4 * (y * m + x):4 * (y * m + x) + 4] = bytes([sum(p[j] * p[3] for p in c) // a if a else 0 for j in range(3)] + [a // len(c)])
                open(os.path.join(s, f'icon_{n}x{n}{"@2x" if k == 2 else ""}.png'), 'wb').write(png(m, m, bytes(q)))
        subprocess.run(['iconutil', '-c', 'icns', '-o', sys.argv[2], s], check=True)

if __name__ == '__main__': main()
