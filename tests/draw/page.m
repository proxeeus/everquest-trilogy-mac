/* EverQuest's stone page shown larger (runtime/eqclient.c pe2_eq_page, d3d7.m): a made-up page of random pieces with a 3D view in
   it, at the four sizes of a 14-inch MacBook Pro. PAGE is pe2_eq_page itself, cut out of eqclient.c by run.sh. Offscreen. */
#define NO_PAGE
#define main drawtest_main
#include "drawtest.m"
#undef main
static uint32_t rd(uint32_t a) { (void)a; extern uint32_t g_mode; return g_mode; }
uint32_t g_mode; int pe2_eq_on = 1; uint32_t pe2_imm[33];
#include PAGE
#define PW 640
#define PH 480
static ddsurf *surf(int w, int h, int bpp, int target) {
    ddsurf *s = calloc(1, sizeof *s); s->w = w; s->h = h; s->bpp = bpp; s->gpu_mem = target; s->caps = target ? 4 : 0; s->pitch = target ? (w * bpp / 8 + 255) & ~255 : (w * bpp / 8 + 3) & ~3; size_t len = ((size_t)(s->pitch * h) + 0x3fff) & ~(size_t)0x3fff;
    s->rmask = bpp == 16 ? 0xF800 : 0xFF0000; s->gmask = bpp == 16 ? 0x7E0 : 0xFF00; s->bmask = bpp == 16 ? 0x1F : 0xFF; posix_memalign((void **)&s->px, 16384, len); memset(s->px, 0, len); if (target) s->zbuf = calloc(1, sizeof *s); return s;
}
static uint32_t gpx(ddsurf *s, int x, int y) { return s->bpp == 16 ? ((uint16_t *)(s->px + y * s->pitch))[x] : ((uint32_t *)(s->px + y * s->pitch))[x] & 0xFFFFFF; }
static void pp(ddsurf *s, int x, int y, uint32_t v) { if (s->bpp == 16) ((uint16_t *)(s->px + y * s->pitch))[x] = (uint16_t)v; else ((uint32_t *)(s->px + y * s->pitch))[x] = v; }
static int ch(uint32_t v, int bpp, int c) { return bpp == 16 ? (int)(c == 0 ? v >> 11 & 31 : c == 1 ? v >> 5 & 63 : v & 31) : (int)(v >> (16 - 8 * c) & 255); }
static int bad; static void check(int ok, const char *what, int W, int bpp) { if (!ok) { bad = 1; printf("page %d wide, %d bit: %s\n", W, bpp, what); } }
/* random colours that are never the sentinel (0) or the key */
static uint32_t col(int bpp) { return bpp == 16 ? (rnd(20) + 6) << 11 | (rnd(40) + 10) << 5 | (rnd(20) + 6) : (rnd(180) + 40) << 16 | (rnd(180) + 40) << 8 | (rnd(180) + 40); }
static ddpage G; static int cx, cy;
static int X(int x) { return page_edge(G.k, G.x, cx + x); } static int Y(int y) { return page_edge(G.k, G.y, cy + y); }
/* the picture `s` cut into random pieces, each copied by itself, in a random size of cell */
static void pieces(ddsurf *d, ddsurf *s, int l, int t, int r, int b) {
    if (r - l > 90 || (r - l > 20 && rnd(3))) { int m = l + 1 + (int)rnd((uint32_t)(r - l - 1)); pieces(d, s, l, t, m, b); pieces(d, s, m, t, r, b); return; }
    if (b - t > 90 || (b - t > 20 && rnd(3))) { int m = t + 1 + (int)rnd((uint32_t)(b - t - 1)); pieces(d, s, l, t, r, m); pieces(d, s, l, m, r, b); return; }
    if (!d3d7_blt(d, cx + l, cy + t, r - l, b - t, s, l, t, 0, 0, 0, 0)) check(0, "a piece was left to the processor", d->w, d->bpp);
}
/* is the screen pixel x, y made of the page's pixels around it, and exactly one of them where it lies over one only? */
static int made_of(ddsurf *d, ddsurf *s, int x, int y) {
    double u0 = (x - G.x) / G.k - cx, u1 = (x + 1 - G.x) / G.k - cx, v0 = (y - G.y) / G.k - cy, v1 = (y + 1 - G.y) / G.k - cy; uint32_t v = gpx(d, x, y);
    int a = (int)floor(u0 + 1e-6), b = (int)floor(u1 - 1e-6), c = (int)floor(v0 + 1e-6), e = (int)floor(v1 - 1e-6);
    #define IN(q, n) ((q) < 0 ? 0 : (q) >= (n) ? (n) - 1 : (q))
    a = IN(a, PW); b = IN(b, PW); c = IN(c, PH); e = IN(e, PH); if (a == b && c == e) return v == (gpx(s, a, c) & (d->bpp == 16 ? 0xFFFF : 0xFFFFFF));
    for (int k = 0; k < 3; k++) { int lo = 999, hi = -1; for (int j = 0; j < 4; j++) { int q = ch(gpx(s, j & 1 ? b : a, j & 2 ? e : c), d->bpp, k); if (q < lo) lo = q; if (q > hi) hi = q; } int q = ch(v, d->bpp, k); if (q < lo - 1 || q > hi + 1) return 0; }
    return 1;
}
static void quad(float l, float t, float r, float b, uint32_t c) { vtx q[4] = {{l, t, .5f, 1, c, 0xFF000000}, {r, t, .5f, 1, c, 0xFF000000}, {r, b, .5f, 1, c, 0xFF000000}, {l, b, .5f, 1, c, 0xFF000000}}; draw(&D, 6, 0x1c4, (uint8_t *)q, 4, 0, 0); }
static void one(int W, int H, int bpp) {
    ddsurf *d = surf(W, H, bpp, 1), *pg = surf(PW, PH, bpp, 0), *spr = surf(40, 40, bpp, 0); uint32_t key = bpp == 16 ? 0xF81F : 0xFF00FF; rs = 5; d->uniq = 1; D.rt = d; D.s.rs[27] = 0;
    if (!page_of(d, &G)) { check(0, "no page", W, bpp); return; }
    check(Y(0) >= 0 && Y(PH) <= H && (X(0) == 0 || Y(0) == 0) && abs(X(0) - (W - X(PW))) <= 1 && abs(Y(0) - (H - Y(PH))) <= 1, "not as large as fits, or not in the middle", W, bpp);
    /* black everywhere: what t3dClearRenderToBlack does on the whole screen */
    for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) pp(d, x, y, 0x123456); D.vp[0] = D.vp[1] = 0; D.vp[2] = (uint32_t)W; D.vp[3] = (uint32_t)H;
    d3d7_blt(d, 0, 0, W, H, 0, 0, 0, 0, 0, 0, 0); d3d7_finish(); int left = 0; for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) left += gpx(d, x, y) != 0; check(!left, "a clear of the whole screen left something", W, bpp);
    /* the page's pieces, everywhere */
    for (int y = 0; y < PH; y++) for (int x = 0; x < PW; x++) pp(pg, x, y, col(bpp)); pieces(d, pg, 0, 0, PW, PH); d3d7_finish(); int out = 0, wrong = 0;
    for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) if (x < X(0) || x >= X(PW) || y < Y(0) || y >= Y(PH)) out += gpx(d, x, y) != 0; else wrong += !made_of(d, pg, x, y);
    check(!out, "something beside the page", W, bpp); check(!wrong, "gaps or wrong pixels between the pieces", W, bpp);
    /* the 3D view: the engine's edges are the window's (0x77 0 0x207 0x140); a white picture fills it and nothing else */
    int l = 0x77, t = 0, r = 0x207, b = 0x140; uint32_t *vp = D.vp; vp[0] = (uint32_t)(cx + l); vp[1] = (uint32_t)(cy + t); vp[2] = (uint32_t)(r - l); vp[3] = (uint32_t)(b - t);
    quad((float)(cx + l), (float)(cy + t), (float)(cx + r), (float)(cy + b), 0xFFFFFFFF); d3d7_finish(); int in = 0; out = 0; uint32_t white = bpp == 16 ? 0xFFFF : 0xFFFFFF;
    for (int y = Y(0); y < Y(PH); y++) for (int x = X(0); x < X(PW); x++) if (x >= X(l) && x < X(r) && y >= Y(t) && y < Y(b)) in += gpx(d, x, y) != white; else out += !made_of(d, pg, x, y);
    check(!in, "the 3D view does not reach its edges", W, bpp); check(!out, "the 3D view paints over the page", W, bpp);
    /* a picture with see-through pixels over it, twice, as the client redraws: never the key colour, and what is under it otherwise */
    uint32_t red = bpp == 16 ? 0x8000 : 0x800000; for (int y = 0; y < 40; y++) for (int x = 0; x < 40; x++) pp(spr, x, y, rnd(2) ? key : red);
    for (int k = 0; k < 2; k++) d3d7_blt(d, cx + 200, cy + 100, 40, 40, spr, 0, 0, 1, key, key, 0); d3d7_finish(); int pink = 0, hole = 0;
    for (int y = Y(100); y < Y(140); y++) for (int x = X(200); x < X(240); x++) { uint32_t v = gpx(d, x, y); int R = ch(v, bpp, 0), Gr = ch(v, bpp, 1) >> (bpp == 16), B = ch(v, bpp, 2); pink += B > Gr + 2; (void)R;
        int i = (int)floor((x + .5 - G.x) / G.k - cx) - 200, j = (int)floor((y + .5 - G.y) / G.k - cy) - 100; if (i > 0 && j > 0 && i < 39 && j < 39) { int same = 1; for (int q = -1; q < 2; q++) for (int p = -1; p < 2; p++) same &= gpx(spr, i + p, j + q) == gpx(spr, i, j); if (same) hole += v != (gpx(spr, i, j) == key ? white : red); } }
    check(!pink, "the see-through colour shows", W, bpp); check(!hole, "a see-through picture is wrong inside", W, bpp);
    /* wherever the pointer is, the page's pixel found for it (pe2_eq_mouse) is the one shown there */
    int off = 0; for (int x = X(0); x < X(PW); x++) { int q = (int)floor((x + .5 - G.x) / G.k) - cx; off += q < 0 || q >= PW || x < X(q) || x >= X(q + 1); } for (int y = Y(0); y < Y(PH); y++) { int q = (int)floor((y + .5 - G.y) / G.k) - cy; off += q < 0 || q >= PH || y < Y(q) || y >= Y(q + 1); }
    check(!off, "the pointer is beside what is under it", W, bpp);
    /* 3D is drawn at the screen's pixels, not enlarged: the same as triangles made that much larger */
    static vtx q[2][900]; for (int k = 0; k < 900; k++) { q[0][k] = (vtx){(float)(cx + l) + (float)rnd(4000) / 10.f, (float)(cy + t) + (float)rnd(3200) / 10.f, .5f, 1, 0xFF000000 | rnd(0xFFFFFF), 0xFF000000}; q[1][k] = q[0][k]; q[1][k].x = q[0][k].x * (float)G.k + (float)G.x - .5f; q[1][k].y = q[0][k].y * (float)G.k + (float)G.y - .5f; }
    quad((float)(cx + l), (float)(cy + t), (float)(cx + r), (float)(cy + b), 0xFF000000); draw(&D, 4, 0x1c4, (uint8_t *)q[0], 900, 0, 0); d3d7_finish(); uint8_t *was = malloc((size_t)(d->pitch * H)); memcpy(was, d->px, (size_t)(d->pitch * H));
    ddpage keep = G; uint32_t m = g_mode; g_mode = 0; vp[0] = (uint32_t)X(l); vp[1] = (uint32_t)Y(t); vp[2] = (uint32_t)(X(r) - X(l)); vp[3] = (uint32_t)(Y(b) - Y(t)); quad(0, 0, (float)W, (float)H, 0xFF000000); draw(&D, 4, 0x1c4, (uint8_t *)q[1], 900, 0, 0); d3d7_finish(); g_mode = m; G = keep;
    int n = 0; for (int y = 0; y < H; y++) for (int x = 0; x < W * bpp / 8; x++) n += abs((int)was[y * d->pitch + x] - (int)d->px[y * d->pitch + x]) > (bpp == 16 ? 0 : 1); free(was); if (n > W * H / 2000) { printf("%d of %d differ\n", n, W * H); check(0, "3D is not drawn at the screen's pixels", W, bpp); }
}
int main(void) { @autoreleasepool {
    static const int size[4][2] = {{1280, 800}, {1512, 945}, {2048, 1280}, {3024, 1890}}; if (!gpu()) return 1; defaults(&D.s); D.s.rs[22] = 1; D.s.rs[7] = 0; D.s.rs[29] = 0; D.s.ts[0][1] = 3; D.s.ts[0][3] = 0; D.s.ts[0][4] = 3; D.s.ts[0][6] = 0;
    for (int i = 0; i < 4; i++) { uint32_t *e = pe2_imm + 8 * i; e[0] = (uint32_t)size[i][0]; e[1] = (uint32_t)size[i][1]; e[2] = (e[0] - 640) / 2; e[3] = (e[1] - 480) / 2; }
    for (int i = 0; i < 4; i++) for (int bpp = 16; bpp <= 32; bpp += 16) { g_mode = (uint32_t)i + 1; cx = (int)pe2_imm[8 * i + 2]; cy = (int)pe2_imm[8 * i + 3]; one(size[i][0], size[i][1], bpp); }
    ddsurf s = {.w = 3024, .h = 1890, .caps = 4}; g_mode = 0; check(!page_of(&s, &G), "a page where there is none", 3024, 32); g_mode = 2; check(!page_of(&s, &G), "a page of another size", 3024, 32);
    printf("the stone page at four sizes: %s\n", bad ? "WRONG" : "whole, no gaps, 3D at the screen's pixels"); return bad;
} }
