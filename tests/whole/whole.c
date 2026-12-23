/* Functions lifted whole (lift_a64.py, class Whole) against the same functions lifted a block at a time: both run on the same
   made-up memory and have to leave the same behind: every page either of them touched, the registers, the flags and the x87.

   All 4 GB of the program's memory can be used: a page gets its contents when it is first touched, made from the case's number and
   the page's address, so whatever a function takes for a pointer leads somewhere, and both versions find the same there. The
   module's own code and constants are the real ones. A call to something that is not code returns a made-up eax. A case that runs
   too long (a made-up count in the millions) is left out, and counted.

   whole <image> <base> <cases> <function> [zero start, end]... */
#include "x86cpu.h"
#include "pe2.h"
#include <mach/mach_time.h>
#include <unistd.h>
#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <sys/time.h>
#undef M
uint8_t *pe2_mem; uint32_t pe2_imm[64];
extern const pe2_moddesc old_mod, new_mod; static const pe2_moddesc *mod;
#define PG 16384u
#define END 0xfeed0000u
#define MAXP 1500
static uint8_t *image; static uint32_t base, isize, zero[16][2]; static int nz;
static uint64_t seed; static uint32_t weight[8], calls; static volatile uint32_t stop, ask;   /* ask: every loop is asked to stop for a collector, each time round */
static volatile uint32_t *poll_(void) { return ask ? &ask : &stop; }
static static int capped;
static uint32_t page[MAXP]; static int np; static uint8_t have[(1u << 18) / 8]; static sigjmp_buf out; static int running;
static uint64_t mix(uint64_t x) { x ^= x >> 30; x *= 0xbf58476d1ce4e5b9ull; x ^= x >> 27; x *= 0x94d049bb133111ebull; return x ^ x >> 31; }
/* a word as such programs have them: a pointer, a float, a small count, two shorts, bytes, 0 or 1, anything */
static uint32_t word(uint64_t r) {
    uint32_t k = (uint32_t)(r % weight[7]), v = (uint32_t)(r >> 32); int i = 0; while (k >= weight[i]) i++; float f;
    switch (i) {
    case 0: return 0x20000000u + (v & 0x3fffcu);
    case 1: f = (float)((int32_t)v % 20000) / (float)(1 << (r >> 20 & 15)); memcpy(&v, &f, 4); return v;
    case 2: return v % 12;
    case 3: return (v & 0xf) | (v >> 8 & 0xf) << 16;
    case 4: return v & 0x03010301u;
    case 5: return v & 1;
    default: return v; }
}
static int zeroed(uint32_t a) { for (int i = 0; i < nz; i++) if (a >= zero[i][0] && a < zero[i][1]) return 1; return 0; }
/* words a case sets on purpose, where made-up ones would never do: a particle cloud with its lists */
#define MAXW 4096
static struct { uint32_t a, v; } set[MAXW]; static int nset;
static void put(uint32_t a, uint32_t v) { if (nset < MAXW) { set[nset].a = a; set[nset++].v = v; } }
static void putf(uint32_t a, float f) { uint32_t v; memcpy(&v, &f, 4); put(a, v); }
static uint32_t rk; static uint32_t rnd(uint32_t n) { return (uint32_t)(mix(seed + 0x5eed + ++rk) >> 20) % n; }
static float rf(float lo, float hi) { return lo + (hi - lo) * (float)rnd(10001) / 10000.f; }
/* O: the cloud, as t3dPaintParticleCloud 10040693 gets it; its particles' part starts at O + 0x14 */
static void cloud(uint32_t O, uint32_t arr, uint32_t def, uint32_t ink, uint32_t child, uint32_t t, uint32_t kind, uint32_t shape) {
    uint32_t P = O + 0x14, max = 1 + rnd(24), used = rnd(max + 1), dt = rnd(4) ? rnd(300) : 0, flags = 0; for (int i = 0; i < 18; i++) if (rnd(2)) flags |= 1u << i;
    put(O + 0x50, 0); put(P, flags); put(P + 4, max); put(P + 8, used); put(P + 0xc, arr); put(P + 0x14, 0); put(P + 0x80, rnd(6) ? 1 + rnd(60) : 0); put(P + 0x78, rnd(2000)); put(P + 0xb0, rnd(3) ? 0 : t + rnd(100) - 50); put(P + 0xb8, t); put(P + 0xbc, rnd(8) ? t - dt : 0);
    put(P + 0xc0, rnd(50)); put(P + 0xd0, rnd(5)); put(P + 0xd4, rnd(200)); put(P + 0xd8, rnd(4)); put(P + 0xe0, used < max ? used : ~0u); put(P + 0xe4, used ? 0 : ~0u); put(P + 0xe8, rnd(2)); put(P + 0xec, child ? child + 0x14 : 0); put(P + 0xf0, def); put(P + 0xfc, ink); put(P + 0x100, 0); put(P + 0x104, 0);
    for (uint32_t k = 0x40; k <= 0x7c; k += 4) if (k != 0x78) putf(P + k, rf(-20, 20)); for (uint32_t k = 0xc4; k <= 0xcc; k += 4) putf(P + k, rf(-5, 5)); putf(P + 0xa8, rf(0, 2)); put(def, kind); put(def + 0x34, shape);
    for (uint32_t i = 0; i < max; i++) { uint32_t e = arr + 0x44 * i; for (uint32_t k = 0; k < 0x18; k += 4) putf(e + k, rf(-60, 60)); for (uint32_t k = 0x34; k < 0x40; k += 4) putf(e + k, rf(-60, 60)); put(e + 0x18, t + rnd(1500) - (rnd(3) ? 0 : 600)); put(e + 0x1c, i < used ? (i + 1 < used ? i + 1 : ~0u) : i + 1 < max ? i + 1 : ~0u); put(e + 0x20, t - rnd(900)); put(e + 0x24, rnd(4)); put(e + 0x28, t + rnd(400) - 200); put(e + 0x2c, rnd(32)); put(e + 0x30, i && i < used ? i - 1 : ~0u); put(e + 0x40, rnd(3) ? 0 : rnd(2) ? 0x80000000u : 1); }
}
/* a polygon for the queue 100477b9, and for its clipper 100309c6: the engine's view, a material, lights, the queues' counters */
static void polygon(uint32_t f, uint32_t sp) {
    enum { C = 0x21000000, VTX = 0x21004000, VTX2 = 0x21006000, DIST = 0x21008000, MAT = 0x21009000, TEX = 0x21009100, TEX2 = 0x21009200, LL = 0x2100a000, LT = 0x2100a100, LD = 0x2100b000, COL = 0x2100c000, IN = 0x2100d000 };
    uint32_t n = 3 + rnd(4), D = base - 0x10000000, fl = rnd(1u << 26); if (rnd(2)) fl |= 0x40000000; if (rnd(4) == 0) fl &= ~0xff00u;
    for (uint32_t k = 0; k < 0x600; k += 4) putf(C + k, rf(-1, 1)); for (uint32_t k = 0x198; k <= 0x1a4; k += 4) putf(C + k, rf(1, 300)); putf(C + 0x1a8, rf(300, 2000)); putf(C + 0x520, rf(0, 300)); putf(C + 0x524, rf(0, 300)); for (uint32_t k = 0x1b8; k <= 0x1c0; k += 4) putf(C + k, rnd(3) ? 0 : rf(0, 90));
    put(C + 0x184, 1000 + rnd(1000)); put(C + 0x2bc, rnd(20) ? 60 : 8); put(C + 0x2c0, DIST); put(C + 0x2c4, VTX); put(C + 0x2c8, VTX2); put(C + 0x27c, IN); put(C + 0x400, rnd(2) ? rnd(64) : 0);
    for (uint32_t i = 0; i < 8; i++) { for (uint32_t k = 0; k < 36; k += 4) putf(VTX + 48 * i + k, rf(k == 8 ? 2 : -40, 40)); for (uint32_t k = 36; k < 48; k += 4) put(VTX + 48 * i + k, rnd(256)); for (uint32_t k = 0; k < 32; k += 4) { putf(IN + 32 * i + k, rf(-40, 40)); } }
    put(MAT + 0x10, rnd(4)); put(MAT + 0x14, rnd(1u << 24) | 0x01000000u); put(MAT + 0x18, rnd(4) | rnd(256) << 8); put(MAT + 0x1c, TEX); put(MAT + 0x44, IN); put(TEX, rnd(20) ? rnd(2) ? 6 : 0x1b : 9); put(TEX + 0x14, TEX + 0x40); put(TEX + 0x40, TEX2); put(TEX + 0x64, 0); put(TEX2 + 0x64, 0); put(TEX2 + 0x68, 0); put(TEX2 + 0x6c, 0);
    uint32_t nl = rnd(4); put(C + 0x2a8, nl); put(C + 0x2ac, LL); for (uint32_t i = 0; i < 4; i++) { uint32_t l = LT + 0x100 * i, d = LD + 0x100 * i, e = d + 0x40; put(LL + 4 * i, l); put(l, rnd(8) ? 0x1f : 0x20); put(l + 0x14, d); for (uint32_t k = 0x18; k <= 0x20; k += 4) putf(l + k, rf(-1, 1)); put(d + 0xc, rnd(4) ? 0 : 8); put(d + 0x14, rnd(4)); put(d + 0x18, 1 + rnd(60)); put(d + 0x1c, 900 + rnd(1000)); put(d + 0x20, rnd(2)); put(d + 0x24, e); put(e + 0x14, rnd(4) ? 5 : 1); putf(e + 0x18, rf(0, 1)); uint32_t how = rnd(3); put(e + 0x1c, how ? COL : 0); if (!how && rnd(1) == 0) put(e + 0x18, COL); }
    for (uint32_t k = 0; k < 0x80; k += 4) putf(COL + k, rf(0, 1));
    int full = rnd(10) == 0; put(D + 0x100fb8a8, rnd(20) ? 1 : 0); put(D + 0x100fc788, full ? 9998 : rnd(3000)); put(D + 0x1025c0a0, rnd(9000)); put(D + 0x1079fc00, rnd(9000)); put(D + 0x100fc790, full ? 9998 : rnd(3000)); put(D + 0x104afc20, rnd(9000)); put(D + 0x100fbba4, rnd(5)); put(D + 0x100fba64, 0); put(D + 0x100fbbbc, 0); put(D + 0x100fbbc0, 0);
    if (f == 0x100309c6) { put(sp + 4, C); put(sp + 8, rnd(20) ? n : 2); put(sp + 12, IN + 0x800); return; }
    put(sp + 4, C); put(sp + 8, 0); put(sp + 12, n); put(sp + 16, MAT); put(sp + 20, fl);
}
/* an object that lies in some regions of the world, each with its list of objects: taken out of them 1000121b, put in 100012cd */
static void regions(uint32_t f, uint32_t sp) {
    enum { W = 0x21000000, TAB = 0x21001000, REG = 0x21002000, INF = 0x21004000, LST = 0x21008000, OBJ = 0x21010000, IN = 0x21011000 }; uint32_t n = rnd(8), kind = rnd(4) ? 0x1e + rnd(2) : 0x20;
    put(W + 0x24, TAB); put(OBJ, kind); put(OBJ + 0x24, n); put(OBJ + 0x28, 8); put(OBJ + 0x2c, IN);
    for (uint32_t i = 0; i < 16; i++) { uint32_t r = REG + 0x80 * i, d = INF + 0x40 * i, l = LST + 0x100 * i, m = rnd(24), at = rnd(4) ? rnd(m + 1) : 99; put(TAB + 4 * i, r); put(r + 0x2c, d); put(d, rnd(6) ? rnd(2) ? 0x27 : 0x29 : 0x28); put(d + 0x10, m); put(d + 0x14, rnd(8) ? 32 : m); put(d + 0x18, l); for (uint32_t k = 0; k < 32; k++) put(l + 4 * k, k == at ? OBJ : OBJ + 0x1000 + 16 * rnd(64)); }
    for (uint32_t i = 0; i < 8; i++) put(IN + 4 * i, rnd(16)); put(sp + 4, W); put(sp + 8, OBJ); if (f == 0x100012cd) { put(sp + 8, REG + 0x80 * rnd(16)); put(sp + 12, OBJ); }
}
static void shape(uint32_t f, uint32_t sp) {
    enum { O = 0x21000100, O2 = 0x21001100, ARR = 0x21002000, ARR2 = 0x21005000, DEF = 0x21007000, DEF2 = 0x21007100, INK = 0x21008000, SPR = 0x21009000, TEX = 0x2100a000, LIST = 0x2100b000, W = 0x21010000, V = 0x21018000, H = 0x21014000, BONE = 0x21015000, MODEL = 0x21016000 };
    nset = 0; rk = 0; f = f - base + 0x10000000; if (f == 0x1000121b || f == 0x100012cd) { if (seed >> 51 & 3) regions(f, sp); return; } if (f == 0x100477b9 || (f == 0x100309c6 && seed >> 50 & 1)) { polygon(f, sp); return; } if (f != 0x10040693 && f != 0x10041ee1 && f != 0x100427bb) return; uint32_t t = 5000 + rnd(5000);
    cloud(O2, ARR2, DEF2, INK, 0, t, 1 + rnd(4), rnd(6)); cloud(O, ARR, DEF, INK, rnd(2) ? O2 : 0, t, 1 + rnd(4), rnd(6));
    if (f == 0x10041ee1) { put(sp + 4, O + 0x14); return; }
    if (f == 0x100427bb) { put(sp + 4, O + 0x14); put(sp + 8, V + 0x4000); put(sp + 12, V + 0x4010); putf(sp + 16, rf(0, 1)); return; }
    put(sp + 4, W); put(sp + 8, V); put(sp + 12, H); put(H, O); put(W + 8, t); if (rnd(4) == 0) put(O + 0x114, O2);
    uint32_t m = rnd(3); put(O + 0x50, m == 0 ? 0 : m == 1 ? MODEL : BONE); put(MODEL, 0x18); put(MODEL + 0xc, rnd(2) << 30); for (uint32_t k = 0x10; k < 0x40; k += 4) putf(MODEL + k, rf(-4, 4)); put(BONE, 0x3b); put(BONE + 0xc, 0); put(BONE + 0x10, BONE + 0x100); put(BONE + 0x118, 0); put(BONE + 0x11c, rnd(2) ? MODEL : 0); for (uint32_t k = 0x5c; k < 0x8c; k += 4) putf(BONE + k, rf(-2, 2)); putf(BONE + 0x38, 1);
    put(INK + 0x14, rnd(1u << 30)); put(INK + 0x68, SPR); put(SPR + 0x28, TEX); put(TEX + 0x18, LIST); for (uint32_t k = 0; k < 8; k++) put(LIST + 4 * k, INK + 0x200 + 0x80 * k);
    for (uint32_t k = 0x1ac; k <= 0x1b4; k += 4) putf(V + k, rf(-30, 30)); for (uint32_t k = 0x22c; k <= 0x25c; k += 4) putf(V + k, rf(-1, 1)); for (uint32_t k = 0x29c; k <= 0x2a4; k += 4) putf(V + k, rf(0, 1.2f)); for (uint32_t k = 0x530; k < 0x5d0; k += 4) putf(V + k, rnd(3) ? rf(0, 1) : rf(-100, 100));
}
static void fill(uint32_t p) {
    uint32_t a = p * PG; uint32_t *w = (uint32_t *)(pe2_mem + a); uint64_t s = seed ^ mix(p + 1);
    for (uint32_t i = 0; i < PG / 4; i++) { uint32_t g = a + 4 * i; w[i] = g - base < isize && !zeroed(g) ? *(uint32_t *)(image + (g - base)) : word(mix(s + i)); }
    /* the engine's pointer to its inverse square root (the C one, 1004efda) */
    if (base == 0x10a0000 && 0x119c77cu / PG == p) *(uint32_t *)(pe2_mem + 0x119c77c) = 0x10eefda;
    for (int i = 0; i < nset; i++) if (set[i].a / PG == p) *(uint32_t *)(pe2_mem + set[i].a) = set[i].v;
}
static void on_fault(int sig, siginfo_t *si, void *u) {
    (void)u; uint64_t o = (uint64_t)((uint8_t *)si->si_addr - pe2_mem);
    if (!running) { signal(sig, SIG_DFL); return; }
    if (o >> 32) siglongjmp(out, 2);          /* past the end of the 4 GB */
    uint32_t p = (uint32_t)(o / PG); if (np == MAXP || have[p / 8] >> (p % 8) & 1) { capped = 1; siglongjmp(out, 2); }
    mprotect(pe2_mem + (uint64_t)p * PG, PG, PROT_READ | PROT_WRITE); fill(p); have[p / 8] |= (uint8_t)(1u << (p % 8)); page[np++] = p;
}
static void on_time(int sig) { (void)sig; stop = 1; }
void a64_safepoint(cpu_t *c) { (void)c; if (stop) siglongjmp(out, 1); }
void a64_unimpl(cpu_t *c, greg_t a, const char *w) { (void)c; (void)a; (void)w; siglongjmp(out, 3); }
void a64_trap(cpu_t *c, greg_t a, int k) { (void)c; (void)a; (void)k; siglongjmp(out, 3); }
void a64_cpuid(cpu_t *c) { (void)c; } uint64_t a64_rdtsc(void) { return 0; } void a64_fx(cpu_t *c, int op) { (void)c; (void)op; }
static uint8_t seen[1 << 20]; static uint32_t nseen; void whole_at(uint32_t a) { if (a < sizeof seen && !seen[a]) { seen[a] = 1; nseen++; } }   /* a: which A64_AT of the file, counted from its start */
/* a Windows function takes its arguments off the stack: how many bytes, for those the listed functions reach (an import's cell
   in the file holds the place of its name) */
static uint32_t pops(const char *name) {
    static const struct { const char *n; uint32_t b; } t[] = {{"TlsGetValue", 4}, {"TlsSetValue", 8}, {"SetLastError", 4}, {"EnterCriticalSection", 4}, {"LeaveCriticalSection", 4}, {"InitializeCriticalSection", 4}, {"ExitProcess", 4}, {"HeapAlloc", 12}, {"HeapFree", 12}, {"HeapReAlloc", 16}, {"OutputDebugStringA", 4}, {"InterlockedIncrement", 4}, {"InterlockedDecrement", 4}, {"ExitThread", 4}, {"GetStdHandle", 4}, {"WriteFile", 20}, {"GetModuleFileNameA", 12}, {"GetModuleHandleA", 4}, {"GetProcAddress", 8}, {"LoadLibraryA", 4}, {"MessageBoxA", 16}};
    for (size_t i = 0; i < sizeof t / sizeof *t; i++) if (!strcmp(name, t[i].n)) return t[i].b; return 0;
}
typedef void (*fn)(cpu_t *);
static fn find(uint32_t t) { uint32_t lo = 0, hi = mod->count; while (lo < hi) { uint32_t m = (lo + hi) / 2; if (mod->map[m].orig < t) lo = m + 1; else hi = m; } return lo < mod->count && mod->map[lo].orig == t ? (fn)(uintptr_t)mod->map[lo].neu : 0; }
void a64_go(cpu_t *c) {
    for (;;) {
        if (stop) siglongjmp(out, 1);
        uint32_t t = c->eip; if (t == END) return; fn f = find(t); if (f) MUSTTAIL return f(c);
        uint32_t sp = c->r[ESP], r; memcpy(&r, pe2_mem + sp, 4); c->r[ESP] = sp + 4 + (t < isize ? pops((const char *)image + t + 2) : 0); c->r[EAX] = word(mix(seed + ++calls)); c->eip = r;
        if (calls > 200000) siglongjmp(out, 1);
    }
}
static double now(void) { static mach_timebase_info_data_t t; if (!t.denom) mach_timebase_info(&t); return (double)mach_absolute_time() * 1e-3 * t.numer / t.denom; }
static void timer(int us) { struct itimerval v = {{0, 0}, {us / 1000000, us % 1000000}}; setitimer(ITIMER_REAL, &v, 0); }
/* 0 done, 1 too long, 2 too many pages, 3 an instruction that stops */
static int run(const pe2_moddesc *m, uint32_t f, cpu_t *c, int us, double *took) {
    mod = m; memset(c, 0, sizeof *c); c->poll = poll_(); stop = 0; calls = 0; capped = 0; c->fcw = seed & 1 ? 0x27f : 0x37f; memset(c->ftag, 1, 8); c->top = seed >> 1 & 7;
    for (int i = 0; i < 8; i++) c->r[i] = word(mix(seed ^ (uint64_t)(i + 77) << 40));
    c->r[ESP] = 0x30008000u + (uint32_t)(seed >> 8 & 0xfc); c->fsbase = 0x31000000; c->fop = FOP(F_RAW, 2);
    int r = sigsetjmp(out, 1); if (r) { running = 0; timer(0); return r; }
    shape(f, c->r[ESP]);
    running = 1; uint32_t e = END; memcpy(pe2_mem + c->r[ESP], &e, 4); c->eip = f; timer(us); double a = now(); a64_go(c); if (took) *took = now() - a; timer(0); running = 0; return 0;
}
static void again(void) { for (int i = 0; i < np; i++) fill(page[i]); }
static void clear(void) { for (int i = 0; i < np; i++) { mmap(pe2_mem + (uint64_t)page[i] * PG, PG, PROT_NONE, MAP_PRIVATE | MAP_ANON | MAP_FIXED, -1, 0); have[page[i] / 8] = 0; } np = 0; }
static int differ(const cpu_t *a, const cpu_t *b, char *w) {
    for (int i = 0; i < 8; i++) if (a->r[i] != b->r[i]) return sprintf(w, "register %d: %#x, whole %#x", i, a->r[i], b->r[i]);
    if (f_all(a->fop, a->fres, a->fa, a->fb, a->fcf) != f_all(b->fop, b->fres, b->fa, b->fb, b->fcf)) return sprintf(w, "flags");
    if (a->top != b->top || a->fsw != b->fsw || a->fcw != b->fcw) return sprintf(w, "x87 top %u %u, status %#x %#x", a->top, b->top, a->fsw, b->fsw);
    for (int i = 0; i < 8; i++) if (a->ftag[i] != b->ftag[i] || (!a->ftag[i] && memcmp(a->st + i, b->st + i, 8))) return sprintf(w, "x87 register %d: %g, whole %g (tags %d %d)", i, a->st[i], b->st[i], a->ftag[i], b->ftag[i]);
    if (memcmp(a->x, b->x, sizeof a->x) || memcmp(a->mm, b->mm, sizeof a->mm) || a->df != b->df) return sprintf(w, "vector registers"); return 0;
}
int main(int n, char **v) {
    if (n < 5) return 2; struct stat st; int fd = open(v[1], O_RDONLY); fstat(fd, &st); isize = (uint32_t)st.st_size; image = mmap(0, isize, PROT_READ, MAP_PRIVATE, fd, 0); base = (uint32_t)strtoul(v[2], 0, 0);
    int cases = atoi(v[3]); uint32_t f = (uint32_t)strtoul(v[4], 0, 16); if (f >= 0x10000000 && base != 0x10000000) f = f - 0x10000000 + base;
    for (int i = 5; i + 1 < n; i += 2) { zero[nz][0] = (uint32_t)strtoul(v[i], 0, 0); zero[nz++][1] = (uint32_t)strtoul(v[i + 1], 0, 0); }
    uint8_t *w = mmap(0, 2ull << 32, PROT_NONE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0); pe2_mem = (uint8_t *)(((uintptr_t)w + 0xffffffffull) & ~0xffffffffull);
    stack_t ss = {malloc(1 << 17), 1 << 17, 0}; sigaltstack(&ss, 0); struct sigaction sa = {0}; sa.sa_sigaction = on_fault; sa.sa_flags = SA_SIGINFO | SA_ONSTACK; sigaction(SIGSEGV, &sa, 0); sigaction(SIGBUS, &sa, 0);
    struct sigaction tm = {0}; tm.sa_handler = on_time; tm.sa_flags = SA_RESTART | SA_ONSTACK; sigaction(SIGALRM, &tm, 0);
    static uint8_t keep[MAXP][PG]; static uint32_t kp[MAXP]; int done = 0, skip = 0, bad = 0; double to = 0, tn = 0, t0 = now();
    for (int i = 0; i < cases && now() - t0 < 12e6; i++) {
        seed = mix((uint64_t)i * 0x9e3779b97f4a7c15ull + f); uint32_t sum = 0; static const uint8_t usual[7] = {40, 40, 30, 20, 15, 10, 1};
        int few = seed >> 60 & 1;      /* half the cases: mostly small numbers, so that a made-up count ends soon */
        for (int k = 0; k < 7; k++) { sum += (few && k == 1 ? 3 : few && k == 6 ? 0 : usual[k]) * (1 + (uint32_t)(mix(seed + 1000 + (uint64_t)k) % 4)); weight[k] = sum; } weight[7] = sum;
        cpu_t a, b; char why[200] = ""; double x, y; int r = run(&old_mod, f, &a, 4000, 0); if (r) { skip++; clear(); continue; }
        int nk = np; memcpy(kp, page, sizeof kp); for (int k = 0; k < nk; k++) memcpy(keep[k], pe2_mem + (uint64_t)page[k] * PG, PG);
        again(); r = run(&new_mod, f, &b, 400000, 0);
        if (r) sprintf(why, "whole did not end (%d)", r); else if (np != nk) sprintf(why, "pages touched: %d, whole %d", nk, np); else differ(&a, &b, why);
        for (int k = 0; k < nk && !*why; k++) if (memcmp(keep[k], pe2_mem + (uint64_t)kp[k] * PG, PG)) { uint32_t o = 0; while (keep[k][o] == pe2_mem[(uint64_t)kp[k] * PG + o]) o++; o &= ~3u; sprintf(why, "memory at %#x: %08x, whole %08x", kp[k] * PG + o, *(uint32_t *)(keep[k] + o), *(uint32_t *)(pe2_mem + (uint64_t)kp[k] * PG + o)); }
        if (!*why) {      /* the same again, leaving at every turn of a loop and going on in the blocks */
            again(); ask = 1; r = run(&new_mod, f, &b, 400000, 0); ask = 0; if (r) sprintf(why, "asked to stop, whole did not end (%d)", r); else differ(&a, &b, why);
            for (int k = 0; k < nk && !*why; k++) if (memcmp(keep[k], pe2_mem + (uint64_t)kp[k] * PG, PG)) sprintf(why, "asked to stop: memory in the page at %#x", kp[k] * PG);
        }
        if (*why) { if (bad++ < 3) printf("%08x case %d DIFFERENT: %s\n", f - base + 0x10000000, i, why); }
        else { done++; again(); if (!run(&old_mod, f, &a, 400000, &x)) { again(); if (!run(&new_mod, f, &b, 400000, &y)) { to += x; tn += y; } } }
        clear();
    }
    printf("%08x  %5d the same, %d different, %d left out; blocks reached %u; %.1f times as fast (%.1f -> %.1f us a call)\n", f - base + 0x10000000, done, bad, skip, nseen, to / (tn > 0 ? tn : 1), to / (done ? done : 1), tn / (done ? done : 1));
    if (getenv("WHOLE_SEEN")) { FILE *o = fopen(getenv("WHOLE_SEEN"), "w"); for (uint32_t i = 0; i < sizeof seen; i++) if (seen[i]) fprintf(o, "%u\n", i); fclose(o); }
    return bad || !done;
}
