/* See-through polygons that no longer fit the engine's list (see_through in runtime/d3d7.m): a pane of glass, drawn early
   because the list was full, then a wall behind it. The picture has to be the one where the wall came first. Offscreen. */
#define main drawtest_main
#include "drawtest.m"
#undef main
static ddsurf *R; static size_t LEN;
static void quad(float z, uint32_t c, int glass, uint32_t x, uint32_t w) {
    D.s.rs[27] = (uint32_t)glass; D.s.rs[19] = 5; D.s.rs[20] = 6; D.s.rs[14] = !glass; vtx q[4]; uint16_t ix[6] = {0, 1, 2, 2, 1, 3};
    for (int i = 0; i < 4; i++) q[i] = (vtx){(float)(x + (i & 1) * w), (float)(20 + (i >> 1) * 200), z, 1 - z, c, 0xFF000000, 0, 0};
    draw(&D, 4, 0x1c4, (uint8_t *)q, 4, ix, 6);
}
static uint64_t scene(int full, int fix, int extra) {      /* full: the glass comes in two parts, the first before the wall */
    memset(R->px, 0, LEN); begin(&D); D.s.rs[7] = 1; D.s.rs[23] = 4; quad(.99f, 0xFF102030, 0, 0, 640);
    if (full) { if (fix) see_through(0x4640d, 0x48178); quad(.3f, 0x80FF0000, 1, 40, 200); if (fix) see_through(0x466c6, 0); }
    quad(.6f, 0xFF00FF00, 0, 100, 300); if (extra) { d3d7_finish(); }
    if (fix) see_through(0x4640d, 0x44247); if (!full) quad(.3f, 0x80FF0000, 1, 40, 200); quad(.4f, 0x800000FF, 1, 180, 200); if (fix) see_through(0x466c6, 0);
    d3d7_finish(); uint64_t sum = 0; for (size_t i = 0; i < LEN / 8; i++) sum = sum * 1099511628211ull ^ ((uint64_t *)R->px)[i]; if (g_nheld || g_hold) printf("something is still held\n"), exit(1); return sum;
}
int main(void) { @autoreleasepool {
    if (!gpu()) return 1; R = calloc(1, sizeof *R); ddsurf *z = calloc(1, sizeof *z); R->w = 640; R->h = 480; R->bpp = 32; R->pitch = 2560; R->gpu_mem = 1; R->zbuf = z; LEN = (2560 * 480 + 0x3fff) & ~0x3fff; posix_memalign((void **)&R->px, 16384, LEN);
    D.rt = R; defaults(&D.s); D.vp[2] = 640; D.vp[3] = 480; D.s.rs[22] = 1;
    uint64_t want = scene(0, 0, 0), kept = scene(0, 1, 0), was = scene(1, 0, 0), now = scene(1, 1, 0); scene(1, 1, 1);   /* the last: the pass ends with a draw held */
    printf("a list that never fills: %s; one that does: %s (as it was: %s)\n", kept == want ? "same pixels" : "DIFFERENT", now == want ? "as if it had fitted" : "DIFFERENT", was == want ? "no fault, so this test shows nothing" : "the glass is painted over");
    return !(kept == want && now == want && was != want);
} }
