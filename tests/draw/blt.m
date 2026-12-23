/* 2D copies and fills done by the GPU (d3d7_blt in runtime/d3d7.m) against the same done by the processor after the GPU is
   finished, on the same 3D picture; and frames handed over without waiting (d3d7_submit) against frames waited for. Offscreen. */
#define main drawtest_main
#include "drawtest.m"
#undef main
#define SW 640
#define SH 480
static ddsurf *surf(int w, int h, int bpp, int target) {
    ddsurf *s = calloc(1, sizeof *s); s->w = w; s->h = h; s->bpp = bpp; s->gpu_mem = target; s->pitch = target ? (w * bpp / 8 + 255) & ~255 : (w * bpp / 8 + 3) & ~3; size_t len = ((size_t)(s->pitch * h) + 0x3fff) & ~(size_t)0x3fff;
    s->rmask = bpp == 16 ? 0xF800 : 0xFF0000; s->gmask = bpp == 16 ? 0x7E0 : 0xFF00; s->bmask = bpp == 16 ? 0x1F : 0xFF; posix_memalign((void **)&s->px, 16384, len); memset(s->px, 0, len); if (target) s->zbuf = calloc(1, sizeof *s); return s;
}
static uint32_t gpx(ddsurf *s, int x, int y) { return s->bpp == 16 ? ((uint16_t *)(s->px + y * s->pitch))[x] : ((uint32_t *)(s->px + y * s->pitch))[x]; }
static void pp(ddsurf *s, int x, int y, uint32_t v) { if (s->bpp == 16) ((uint16_t *)(s->px + y * s->pitch))[x] = (uint16_t)v; else ((uint32_t *)(s->px + y * s->pitch))[x] = v; }
static int byhand, left; /* as ddraw.m's blit() */
static void copy(ddsurf *d, int x, int y, int w, int h, ddsurf *s, int sx, int sy, int key, uint32_t lo, uint32_t hi, uint32_t c) {
    if (!byhand) { if (d3d7_blt(d, x, y, w, h, s, sx, sy, key, lo, hi, c)) return; left++; }
    d3d7_finish(); uint32_t kb = d->bpp == 32 ? 0xFFFFFF : ~0u;
    for (int j = 0; j < h; j++) for (int i = 0; i < w; i++) { int X = x + i, Y = y + j, U = sx + i, W = sy + j; if (X < 0 || Y < 0 || X >= d->w || Y >= d->h || (s && (U < 0 || W < 0 || U >= s->w || W >= s->h))) continue; uint32_t v = s ? gpx(s, U, W) : c; if (key && (v & kb) >= (lo & kb) && (v & kb) <= (hi & kb)) continue; pp(d, X, Y, v); }
}
static void tri(int glass) { vtx q[3]; D.s.rs[27] = (uint32_t)glass; D.s.rs[19] = 5; D.s.rs[20] = 6; for (int k = 0; k < 3; k++) q[k] = (vtx){(float)rnd(SW), (float)rnd(SH), .5f, 1, (glass ? 0x70000000u : 0xFF000000u) | rnd(0xFFFFFF), 0xFF000000, 0, 0}; draw(&D, 4, 0x1c4, (uint8_t *)q, 3, 0, 0); }
static uint64_t frames(int bpp, int hand, int async, int *late) {
    byhand = hand; rs = 7; uint64_t sum = 0; ddsurf *t[2] = {surf(SW, SH, bpp, 1), surf(SW, SH, bpp, 1)}, *hud = surf(200, 150, bpp, 0); static int shown; shown = 0;
    for (int f = 0; f < 12; f++) {
        D.rt = t[f & 1]; D.vp[2] = SW; D.vp[3] = SH; for (int k = 0; k < 30; k++) tri(k & 1);
        for (int k = 0; k < 40; k++) { for (int i = 0; i < 300; i++) pp(hud, (int)rnd(200), (int)rnd(150), rnd(3) ? rnd(1u << 24) << 8 | rnd(256) : bpp == 16 ? 0xF81F : 0xFF00FF); int w = 1 + (int)rnd(160), h = 1 + (int)rnd(120);
            int what = (int)rnd(4); if (what == 0) copy(D.rt, (int)rnd(SW + 80) - 60, (int)rnd(SH + 80) - 60, w, h, 0, 0, 0, 0, 0, 0, bpp == 16 ? rnd(65536) : rnd(1u << 24) << 8 | rnd(256)); else copy(D.rt, (int)rnd(SW + 80) - 60, (int)rnd(SH + 80) - 60, w, h, hud, (int)rnd(60) - 10, (int)rnd(50) - 10, what > 1, bpp == 16 ? 0xF81F : 0xFF00FF, bpp == 16 ? 0xF81F : 0xFF00FF, 0); if (k % 9 == 0) tri(1); }
        if (async) { int me = f; d3d7_submit(^{ if (shown != me) printf("a frame came out of turn\n"), exit(1); shown++; }); } else d3d7_finish();
        if (!async || f >= 10) { d3d7_finish(); ddsurf *s = D.rt; for (int y = 0; y < SH; y++) for (int x = 0; x < SW; x++) if (f >= 10) sum = sum * 1099511628211ull ^ gpx(s, x, y); }
    }
    for (int i = 0; async && i < 1000 && shown < 12; i++) usleep(1000); *late = async && shown != 12; return sum;
}
int main(void) { @autoreleasepool {
    if (!gpu()) return 1; defaults(&D.s); D.s.rs[22] = 1; D.s.rs[7] = 0; int bad = 0, late;
    for (int bpp = 16; bpp <= 32; bpp += 16) { uint64_t want = frames(bpp, 1, 0, &late), blt = frames(bpp, 0, 0, &late); left = 0; uint64_t sub = frames(bpp, 0, 1, &late); int ok = blt == want && sub == want && !late && !left;
        printf("%d-bit copies and fills by the GPU: %s; without waiting for each frame: %s%s\n", bpp, blt == want ? "same pixels" : "DIFFERENT", sub == want ? "same pixels" : "DIFFERENT", late ? ", a frame was never shown" : left ? ", some left to the processor" : ""); bad |= !ok; }
    return bad;
} }
