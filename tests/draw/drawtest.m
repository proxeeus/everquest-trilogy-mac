/* Draws the same made-up crowd with one version of runtime/d3d7.m (VERSION, included whole) and prints a sum of the pixels and
   the time taken. Offscreen: no window, no game. run.sh compares two versions.

   As the client's engine does (100477b9, 100460cb): triangles of every texture share one array of vertices, and at 10000
   triangles or 40000 vertices each texture's are drawn. Then a few lists that are not packed the same way: fans, strips,
   lists without indices, another vertex layout and an index past the vertices. */
#include VERSION
#include <mach/mach_time.h>
uint8_t *pe2_mem; uint64_t pe2_img_lo, pe2_img_hi; __thread uint8_t *pe2_teb;
uint32_t pe2_a32_bad(const void *p) { (void)p; return 0; } void *lo_alloc(uint32_t n, int z) { (void)z; return calloc(1, n); } void lo_free(void *p) { (void)p; } char *lo_strdup(const char *s) { return strdup(s); }
uint32_t com_vtable(const char *a, const char *const *m, uint32_t n) { (void)a; (void)m; (void)n; return 1; } void *com_new(uint32_t v, uint32_t n) { (void)v; return calloc(1, n); } uint64_t pe2_callback(uint32_t o, const uint32_t *a, uint32_t n) { (void)o; (void)a; (void)n; return 0; }
uint32_t pe2_module_by_name(const char *n) { (void)n; return 0; }
#ifndef NO_PAGE
int pe2_eq_page(int w, int h, double *k, double *x, double *y) { (void)w; (void)h; (void)k; (void)x; (void)y; return 0; }
#endif
uint32_t dd_surface7(ddsurf *s) { (void)s; return 0; } uint32_t dd_device7(dddev *d) { (void)d; return 0; } uint32_t dd_px_to_bgra(const ddsurf *s, uint32_t v) { (void)s; return v; }
static double ms(void) { static mach_timebase_info_data_t t; if (!t.denom) mach_timebase_info(&t); return (double)mach_absolute_time() * 1e-6 * t.numer / t.denom; }
static uint32_t rs = 1; static uint32_t rnd(uint32_t n) { rs = rs * 1664525u + 1013904223u; return (rs >> 8) % n; }
#define MAXT 2000
static vtx V[60000]; static uint16_t *I[MAXT]; static uint32_t NI[MAXT], nv, nt; static ddsurf *T[MAXT]; static d3dev D; static double tdraw;
static void flush(int n) { double a = ms(); for (int t = 0; t < n; t++) if (NI[t]) { D.tex[0] = T[t]; draw(&D, 4, 0x1c4, (uint8_t *)V, nv, I[t], NI[t]); NI[t] = 0; } tdraw += ms() - a; nv = nt = 0; }
static void mesh(uint32_t tris, uint32_t x, uint32_t y, uint32_t w, uint32_t h, float z, const int *tx, uint32_t ntx, int all) {
    if (nt + tris > 10000 || nv + tris * 9 > 40000) flush(all);
    uint32_t b = nv, n = tris * 2 / 3 + 3;
    for (uint32_t i = 0; i < n; i++) V[nv++] = (vtx){(float)(x + rnd(w)), (float)(y + rnd(h)), z, 1 - z, (uint32_t)(D.s.rs[27] ? 0x60000000 : 0xFF000000) | rnd(0xFFFFFF), 0xFF000000, (float)rnd(100) / 50.f, (float)rnd(100) / 50.f};
    for (uint32_t i = 0; i < tris; i++) { int t = tx[i * ntx / tris]; uint32_t k = i * (n - 3) / tris; for (uint32_t j = 0; j < 3; j++) I[t][NI[t]++] = (uint16_t)(b + k + j); nt++; }
}
static void others(uint32_t W, uint32_t H) {
    static struct { float p[4]; uint32_t c; } q[64]; uint16_t ix[96]; D.tex[0] = T[0];
    for (int k = 0; k < 64; k++) { q[k].p[0] = V[k].x = (float)rnd(W); q[k].p[1] = V[k].y = (float)rnd(H); q[k].p[2] = V[k].z = .1f; q[k].p[3] = V[k].rhw = .9f; q[k].c = V[k].diffuse = 0xFF000000 | rnd(0xFFFFFF); V[k].specular = 0xFF000000; }
    for (int k = 0; k < 96; k++) ix[k] = (uint16_t)rnd(64);
    draw(&D, 6, 0x1c4, (uint8_t *)V, 8, 0, 0); draw(&D, 6, 0x1c4, (uint8_t *)V, 64, ix, 7); draw(&D, 5, 0x1c4, (uint8_t *)V, 64, ix, 12); draw(&D, 4, 0x1c4, (uint8_t *)V, 12, 0, 0);
    draw(&D, 4, 0x44, (uint8_t *)q, 64, ix, 30); draw(&D, 2, 0x44, (uint8_t *)q, 64, ix, 20); ix[4] = 900; draw(&D, 4, 0x1c4, (uint8_t *)V, 64, ix, 12);
}
int main(int c, char **v) { @autoreleasepool {
    if (c < 5) return 2; int bots = atoi(v[1]); uint32_t W = (uint32_t)atoi(v[2]), H = (uint32_t)atoi(v[3]); int sets = (int)(bots * atof(v[4])), frames = 30, warm = 3; if (sets < 1) sets = 1;
    if (!gpu()) return 1; ddsurf *rt = calloc(1, sizeof *rt), *z = calloc(1, sizeof *z); rt->w = (int)W; rt->h = (int)H; rt->bpp = 32; rt->pitch = (int)((W * 4 + 255) & ~255u); rt->gpu_mem = 1; rt->zbuf = z;
    size_t len = ((size_t)rt->pitch * H + 0x3fff) & ~(size_t)0x3fff; posix_memalign((void **)&rt->px, 16384, len); memset(rt->px, 0, len);
    D.rt = rt; defaults(&D.s); D.vp[2] = W; D.vp[3] = H; D.s.rs[22] = 1; D.s.rs[28] = 1; for (int k = 0; k < 2; k++) D.s.ts[k][16] = D.s.ts[k][17] = D.s.ts[k][18] = 2;
    int zone = 80, all = zone + sets * 12;
    for (int t = 0; t < all; t++) { I[t] = malloc(60000 * 2); ddsurf *p = 0; for (int s = 128; s >= 8; s /= 2) { ddsurf *m = calloc(1, sizeof *m); m->w = m->h = s; m->bpp = 32; m->pitch = s * 4; m->rmask = 0xFF0000; m->amask = 0xFF000000; m->px = malloc((size_t)(s * s) * 4); for (int i = 0; i < s * s; i++) ((uint32_t *)m->px)[i] = 0xFF000000 | (uint32_t)(t * 7919 + i * 13); if (p) p->mip = m; else T[t] = m; p = m; } }
    double wait = 0; uint64_t sum = 0;
    for (int f = 0; f < frames + warm; f++) {
        if (f == warm) tdraw = wait = 0; rs = (uint32_t)(42 + f);
        for (int blended = 0; blended < 2; blended++) {      /* the solid world, then a see-through one that writes no depth */
            D.s.rs[27] = (uint32_t)blended; D.s.rs[19] = 5; D.s.rs[20] = 6; D.s.rs[14] = !blended;
            if (!blended) { begin(&D); float zz = 1, col[4] = {0, 0, 0, 1}; [g_enc setRenderPipelineState:pipeline(1, MTLPixelFormatBGRA8Unorm, 1, 0, 0, 0, 1)]; [g_enc setDepthStencilState:depth_state(8, 1)]; [g_enc setVertexBytes:&zz length:4 atIndex:0]; [g_enc setFragmentBytes:col length:16 atIndex:1]; [g_enc setCullMode:MTLCullModeNone]; scissor(&D, 0, 0, (int)W, (int)H); [g_enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3]; }
            for (int r = 0; r < 80; r++) { int tx[5]; for (int i = 0; i < 5; i++) tx[i] = (int)rnd((uint32_t)zone); mesh(100, rnd(W - 200), rnd(H - 200), 200, 200, .9f, tx, 5, all); }
            for (int b = 0; b < bots; b++) { int tx[12], s = b < sets ? b : (int)rnd((uint32_t)sets); for (int i = 0; i < 12; i++) tx[i] = zone + s * 12 + i; mesh(350, rnd(W - 60), rnd(H - 120), 60, 120, .3f + (float)b * .004f, tx, 12, all); }
            flush(all); others(W, H);
        }
        double w = ms(); d3d7_finish(); wait += ms() - w; for (size_t i = 0; i < len / 8; i++) sum = sum * 1099511628211ull ^ ((uint64_t *)rt->px)[i];
    }
    printf("%016llx  %3d characters, %3d sets of textures, %ux%u: drawing %.2f ms a frame, then waiting %.2f ms\n", sum, bots, sets, W, H, tdraw / frames, wait / frames);
} return 0; }
