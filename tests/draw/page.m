/* EverQuest's stone page shown larger (runtime/eqclient.c pe2_eq_page, d3d7.m): a made-up page of random pieces with a 3D view in
   it, at the four sizes of a 14-inch MacBook Pro, looked at in the picture for the screen: of the same size, and of the screen's
   own 3024x1890. PAGE is pe2_eq_page itself, cut out of eqclient.c by run.sh. Offscreen. */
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
static uint32_t col(int bpp) { return bpp == 16 ? (rnd(20) + 6) << 11 | (rnd(40) + 10) << 5 | (rnd(20) + 6) : (rnd(180) + 40) << 16 | (rnd(180) + 40) << 8 | (rnd(180) + 40); }
static ddpage G; static int cx, cy, OW, OH; static double K, OX, OY;   /* the picture for the screen and the page in it */
static int X(int x) { return page_edge(K, OX, x); } static int Y(int y) { return page_edge(K, OY, y); }
static uint32_t shows(ddsurf *s, int x, int y) { return opaque(s, gpx(s, x, y)) & 0xFFFFFF; }
/* the picture for the screen, as a flip makes it */
static uint32_t *shown(ddsurf *d) {
    static IOSurfaceRef o; static void *tex; static int w, h; if (w != OW || h != OH) { if (o) CFRelease(o); [(id)tex release]; tex = 0; w = OW; h = OH;
        o = IOSurfaceCreate((CFDictionaryRef)@{(id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h), (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfacePixelFormat: @((uint32_t)'BGRA')}); }
    uint32_t *p = malloc((size_t)(w * h) * 4); check(d3d7_copy(d, o, &tex), "no picture for the screen", d->w, d->bpp); d3d7_finish(); IOSurfaceLock(o, 1, 0);
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) p[y * w + x] = ((uint32_t *)((uint8_t *)IOSurfaceGetBaseAddress(o) + (size_t)y * IOSurfaceGetBytesPerRow(o)))[x] & 0xFFFFFF; IOSurfaceUnlock(o, 1, 0); return p;
}
#define AT(p, x, y) (p)[(y) * OW + (x)]
static void pieces(ddsurf *d, ddsurf *s, int l, int t, int r, int b) {   /* cut at random, each copied by itself */
    if (r - l > 90 || (r - l > 20 && rnd(3))) { int m = l + 1 + (int)rnd((uint32_t)(r - l - 1)); pieces(d, s, l, t, m, b); pieces(d, s, m, t, r, b); return; }
    if (b - t > 90 || (b - t > 20 && rnd(3))) { int m = t + 1 + (int)rnd((uint32_t)(b - t - 1)); pieces(d, s, l, t, r, m); pieces(d, s, l, m, r, b); return; }
    if (!d3d7_blt(d, cx + l, cy + t, r - l, b - t, s, l, t, 0, 0, 0, 0)) check(0, "a piece was left to the processor", d->w, d->bpp);
}
/* is the screen's pixel made of the page's pixels under it, and exactly one of them where it lies over one only? */
static int made_of(uint32_t v, ddsurf *s, int x, int y) {
    double u0 = (x - OX) / K, u1 = (x + 1 - OX) / K, v0 = (y - OY) / K, v1 = (y + 1 - OY) / K; int a = (int)floor(u0 + 1e-3), b = (int)floor(u1 - 1e-3), c = (int)floor(v0 + 1e-3), e = (int)floor(v1 - 1e-3);
    #define IN(q, n) ((q) < 0 ? 0 : (q) >= (n) ? (n) - 1 : (q))
    a = IN(a, PW); b = IN(b, PW); c = IN(c, PH); e = IN(e, PH); int lone = a == b && c == e;
    for (int k = 0; k < 24; k += 8) { int lo = 999, hi = -1; for (int j = 0; j < 4; j++) { int q = shows(s, j & 1 ? b : a, j & 2 ? e : c) >> k & 255; if (q < lo) lo = q; if (q > hi) hi = q; } int q = v >> k & 255, near = lone ? 1 : 2; if (q < lo - near || q > hi + near) return 0; }
    return 1;
}
static void quad(float l, float t, float r, float b, uint32_t c) { vtx q[4] = {{l, t, .5f, 1, c, 0xFF000000}, {r, t, .5f, 1, c, 0xFF000000}, {r, b, .5f, 1, c, 0xFF000000}, {l, b, .5f, 1, c, 0xFF000000}}; draw(&D, 6, 0x1c4, (uint8_t *)q, 4, 0, 0); }
static void view(int l, int t, int w, int h) { D.vp[0] = (uint32_t)l; D.vp[1] = (uint32_t)t; D.vp[2] = (uint32_t)w; D.vp[3] = (uint32_t)h; }
static void swap(ddsurf *a, ddsurf *b) { uint8_t *p = a->px; void *rt = a->rt; a->px = b->px; a->rt = b->rt; b->px = p; b->rt = rt; }
static void one(int W, int H, int bpp, int ow, int oh) {
    ddsurf *d = surf(W, H, bpp, 1), *d2 = surf(W, H, bpp, 1), *pg = surf(PW, PH, bpp, 0), *spr = surf(40, 40, bpp, 0), *hand = surf(12, 21, bpp, 0); uint32_t key = bpp == 16 ? 0xF81F : 0xFF00FF; rs = 5; d->uniq = 1; D.rt = d; D.s.rs[27] = 0; OW = ow; OH = oh;
    if (!page_of(d, &G)) { check(0, "no page", W, bpp); return; } K = G.k * ow / W; OX = (ow - PW * K) / 2; OY = (oh - PH * K) / 2; check(G.px == cx && G.py == cy, "the page's corner", W, bpp);
    check(X(0) >= 0 && Y(0) >= 0 && X(PW) <= ow && Y(PH) <= oh && (X(0) == 0 || Y(0) == 0), "not as large as fits", W, bpp);
    int l = 0x77, t = 0, r = 0x207, b = 0x140, out = 0, wrong = 0, in = 0; uint32_t *p, *q;
    /* black everywhere, as t3dClearRenderToBlack does on the whole screen */
    for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) pp(d, x, y, 0x123456); view(0, 0, W, H); d3d7_blt(d, 0, 0, W, H, 0, 0, 0, 0, 0, 0, 0); p = shown(d); for (int i = 0; i < OW * OH; i++) out += p[i] != 0; free(p); check(!out, "a clear of the whole screen left something", W, bpp);
    /* the page's pieces, everywhere */
    for (int y = 0; y < PH; y++) for (int x = 0; x < PW; x++) pp(pg, x, y, col(bpp)); pieces(d, pg, 0, 0, PW, PH); p = shown(d); out = 0;
    for (int y = 0; y < OH; y++) for (int x = 0; x < OW; x++) if (x < X(0) || x >= X(PW) || y < Y(0) || y >= Y(PH)) out += AT(p, x, y) != 0; else wrong += !made_of(AT(p, x, y), pg, x, y);
    free(p); check(!out, "something beside the page", W, bpp); check(!wrong, "gaps or wrong pixels between the pieces", W, bpp);
    /* whoever reads the back buffer finds the page there too */
    d3d7_page_down(d, 0); d3d7_finish(); int none = 0; for (int y = 0; y < PH; y++) for (int x = 0; x < PW; x++) none += gpx(d, (int)((cx + x + .5) * G.k + G.x), (int)((cy + y + .5) * G.k + G.y)) == 0; check(!none, "the page is missing for who reads the back buffer", W, bpp);
    /* the 3D view: the engine's edges are the window's; a white picture fills it, but for the pixels its enlarging mixes, and nothing else */
    view(cx + l, cy + t, r - l, b - t); quad((float)(cx + l), (float)(cy + t), (float)(cx + r), (float)(cy + b), 0xFFFFFFFF); p = shown(d); out = 0; int soft = (int)ceil((double)ow / W) + (ow != W);
    for (int y = Y(0); y < Y(PH); y++) for (int x = X(0); x < X(PW); x++) { if (x >= X(l) + soft && x < X(r) - soft && y >= Y(t) + soft && y < Y(b) - soft) in += AT(p, x, y) != 0xFFFFFF; else if (x < X(l) - 1 || x > X(r) || y > Y(b)) out += !made_of(AT(p, x, y), pg, x, y); }
    free(p); check(!in, "the 3D view does not reach its edges", W, bpp); check(!out, "the 3D view paints over the page", W, bpp);
    /* text over the view and over the page, again and again as the client does: the same as once, and never the see-through colour */
    uint32_t ink = bpp == 16 ? 0x07E0 : 0x00FF00; for (int y = 0; y < 40; y++) for (int x = 0; x < 40; x++) pp(spr, x, y, rnd(3) ? key : ink);
    for (int k = 0; k < 2; k++) d3d7_blt(d, cx + (k ? 200 : 20), cy + 100, 40, 40, spr, 0, 0, 1, key, key, 0); p = shown(d);
    for (int n = 0; n < 60; n++) for (int k = 0; k < 2; k++) d3d7_blt(d, cx + (k ? 200 : 20), cy + 100, 40, 40, spr, 0, 0, 1, key, key, 0); q = shown(d); check(!memcmp(p, q, (size_t)(OW * OH) * 4), "text drawn again gets heavier", W, bpp);
    double sum = 0; int want = 0, pink = 0; for (int y = Y(100) - 2; y < Y(140) + 2; y++) for (int x = X(200) - 2; x < X(240) + 2; x++) { uint32_t v = AT(q, x, y); pink += (int)(v & 255) > (int)(v >> 8 & 255) + 2; sum += (255 - (v & 255)) / 255.; } for (int y = 0; y < 40; y++) for (int x = 0; x < 40; x++) want += gpx(spr, x, y) == ink;
    sum /= K * K; check(!pink, "the see-through colour shows", W, bpp); if (fabs(sum / want - 1) > .02) { printf("letters %.3f of their weight\n", sum / want); check(0, "letters too heavy or too light", W, bpp); } free(p); free(q);
    /* 3D drawn after a 2D piece is over it; where it does not draw, the piece stays */
    d3d7_blt(d, cx + l, cy + t, r - l, b - t, 0, 0, 0, 0, 0, 0, ink); quad((float)(cx + l), (float)(cy + t), (float)(cx + 300), (float)(cy + b), 0xFFFF0000); p = shown(d); check(AT(p, X(250), Y(50)) == 0xFF0000 && AT(p, X(400), Y(50)) == 0x00FF00, "3D and 2D in the wrong order", W, bpp); free(p);
    /* a pointer taken away where it was two pictures ago, on two buffers in turn: one pointer, never a second */
    for (int y = 0; y < 21; y++) for (int x = 0; x < 12; x++) pp(hand, x, y, bpp == 16 ? 0xFFFF : 0xFFFFFF); for (int y = 0; y < PH; y++) for (int x = 0; x < PW; x++) pp(pg, x, y, bpp == 16 ? 0x8000 : 0x840000);
    d3d7_blt(d, 0, 0, W, H, 0, 0, 0, 0, 0, 0, 0); d3d7_blt(d, cx, cy, PW, PH, pg, 0, 0, 0, 0, 0, 0); swap(d, d2); d->uniq++; d3d7_blt(d, 0, 0, W, H, 0, 0, 0, 0, 0, 0, 0); d3d7_blt(d, cx, cy, PW, PH, pg, 0, 0, 0, 0, 0, 0); int ghosts = 0;
    for (int n = 0; n < 6; n++) { if (n > 1) d3d7_blt(d, cx + 10 + (n - 2) * 40, cy + 400, 12, 21, pg, 10, 10, 0, 0, 0, 0); d3d7_blt(d, cx + 10 + n * 40, cy + 400, 12, 21, hand, 0, 0, 0, 0, 0, 0); p = shown(d); for (int m = 0; m < 7; m++) ghosts += (AT(p, X(16 + m * 40), Y(410)) == 0xFFFFFF) != (m == n); free(p); swap(d, d2); }
    check(!ghosts, "the pointer is left behind", W, bpp);
    /* wherever the pointer is, the page's pixel found for it (pe2_eq_mouse) is the one shown there */
    int off = 0; for (int x = page_edge(G.k, G.x, cx); x < page_edge(G.k, G.x, cx + PW); x++) { int u = (int)floor((x + .5 - G.x) / G.k); off += x < page_edge(G.k, G.x, u) || x >= page_edge(G.k, G.x, u + 1); } check(!off, "the pointer is beside what is under it", W, bpp);
    /* 3D is drawn at the pixels of the size chosen, not enlarged from the page: the same as triangles made that much larger */
    static vtx z[2][900]; for (int k = 0; k < 900; k++) { z[0][k] = (vtx){(float)(cx + l) + (float)rnd(4000) / 10.f, (float)(cy + t) + (float)rnd(3200) / 10.f, .5f, 1, 0xFF000000 | rnd(0xFFFFFF), 0xFF000000}; z[1][k] = z[0][k]; z[1][k].x = z[0][k].x * (float)G.k + (float)G.x - .5f; z[1][k].y = z[0][k].y * (float)G.k + (float)G.y - .5f; }
    int e[4] = {page_edge(G.k, G.x, cx + l), page_edge(G.k, G.y, cy + t), page_edge(G.k, G.x, cx + r), page_edge(G.k, G.y, cy + b)}, n = 0; quad((float)(cx + l), (float)(cy + t), (float)(cx + r), (float)(cy + b), 0xFF000000); draw(&D, 4, 0x1c4, (uint8_t *)z[0], 900, 0, 0); d3d7_finish(); uint8_t *was = malloc((size_t)(d->pitch * H)); memcpy(was, d->px, (size_t)(d->pitch * H));
    uint32_t m = g_mode; g_mode = 0; view(e[0], e[1], e[2] - e[0], e[3] - e[1]); quad(0, 0, (float)W, (float)H, 0xFF000000); draw(&D, 4, 0x1c4, (uint8_t *)z[1], 900, 0, 0); d3d7_finish(); g_mode = m;
    for (int y = e[1]; y < e[3]; y++) for (int x = e[0] * bpp / 8; x < e[2] * bpp / 8; x++) n += abs((int)was[y * d->pitch + x] - (int)d->px[y * d->pitch + x]) > (bpp == 16 ? 0 : 1); free(was); if (n > W * H / 2000) { printf("%d of %d differ\n", n, W * H); check(0, "3D is not drawn at the size's pixels", W, bpp); }
    /* back to full screen: nothing of the page stays */
    g_mode = 0; view(0, 0, W, H); quad(-1, -1, (float)W, (float)H, 0xFFFFFFFF); p = shown(d); out = 0; for (int i = 0; i < OW * OH; i++) out += p[i] != 0xFFFFFF; free(p); g_mode = m; check(!out, "the page stays in full screen", W, bpp);
    d3d7_forget(d); d3d7_forget(d2);
}
int main(void) { @autoreleasepool {
    static const int size[4][2] = {{1280, 800}, {1512, 945}, {2048, 1280}, {3024, 1890}}; if (!gpu()) return 1; defaults(&D.s); D.s.rs[22] = 1; D.s.rs[7] = 0; D.s.rs[29] = 0; D.s.ts[0][1] = 3; D.s.ts[0][3] = 0; D.s.ts[0][4] = 3; D.s.ts[0][6] = 0;
    for (int i = 0; i < 4; i++) { uint32_t *e = pe2_imm + 8 * i; e[0] = (uint32_t)size[i][0]; e[1] = (uint32_t)size[i][1]; e[2] = (e[0] - 640) / 2; e[3] = (e[1] - 480) / 2; }
    for (int i = 0; i < 4; i++) for (int bpp = 16; bpp <= 32; bpp += 16) { g_mode = (uint32_t)i + 1; cx = (int)pe2_imm[8 * i + 2]; cy = (int)pe2_imm[8 * i + 3]; one(size[i][0], size[i][1], bpp, size[i][0], size[i][1]); if (i < 3) one(size[i][0], size[i][1], bpp, 3024, 1890); }
    ddsurf s = {.w = 3024, .h = 1890, .caps = 4}; g_mode = 0; check(!page_of(&s, &G), "a page where there is none", 3024, 32); g_mode = 2; check(!page_of(&s, &G), "a page of another size", 3024, 32);
    printf("the stone page at four sizes: %s\n", bad ? "WRONG" : "whole, letters keep their weight, 3D at the size's pixels"); return bad;
} }
