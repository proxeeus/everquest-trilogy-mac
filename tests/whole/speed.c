/* The time some whole functions and their block versions take on a character's mesh laid out as the engine has it
   (500 vertices, 700 triangles in 12 textures). speed <image> <base> */
#define main whole_main
#include "whole.c"
#undef main
static void w32(uint32_t a, uint32_t v) { memcpy(pe2_mem + a, &v, 4); } static void w16(uint32_t a, uint32_t v) { memcpy(pe2_mem + a, &v, 2); } static void wf(uint32_t a, float v) { memcpy(pe2_mem + a, &v, 4); }
static uint32_t rn = 7; static uint32_t rn_(uint32_t n) { rn = rn * 1664525u + 1013904223u; return (rn >> 8) % n; }
enum { NV = 500, NP = 700, NG = 12, A = 0x20000000, MESH = A + 0x1000, INST = A + 0x2000, CTX = A + 0x3000, VI = A + 0x10000, VF = A + 0x20000, POLY = A + 0x30000, GRP = A + 0x40000, ON = A + 0x41000, PV = A + 0x42000, VV = A + 0x43000, MATS = A + 0x44000, LIST = A + 0x45000, MAT = A + 0x46000, MTX = A + 0x47000, STACK = 0x30000000 };
static double one(const pe2_moddesc *m, uint32_t f, const uint32_t *arg, int n, int times) {
    static uint32_t none; double best = 1e9;
    for (int r = 0; r < 25; r++) { double a = now(); for (int i = 0; i < times; i++) { cpu_t c; memset(&c, 0, sizeof c); memset(c.ftag, 1, 8); c.poll = &none; c.fcw = 0x27f; c.fop = FOP(F_RAW, 2); uint32_t sp = STACK + 0x8000; for (int k = n; k--;) w32(sp += -4, arg[k]); w32(sp -= 4, END); c.r[ESP] = sp; c.eip = f; mod = m; a64_go(&c); } double t = (now() - a) / times; if (t < best) best = t; }
    return best;
}
static void both(const char *what, uint32_t f, const uint32_t *arg, int n) { f = f - 0x10000000 + base; double o = one(&old_mod, f, arg, n, 20), w = one(&new_mod, f, arg, n, 20); printf("%-28s %7.2f -> %6.2f us, %4.1f times as fast\n", what, o, w, o / w); }
int main(int n, char **v) {
    if (n < 3) return 2; struct stat st; int fd = open(v[1], O_RDONLY); fstat(fd, &st); isize = (uint32_t)st.st_size; base = (uint32_t)strtoul(v[2], 0, 0);
    uint8_t *w = mmap(0, 2ull << 32, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0); pe2_mem = (uint8_t *)(((uintptr_t)w + 0xffffffffull) & ~0xffffffffull); if (read(fd, pe2_mem + base, isize) != (ssize_t)isize) return 1;
    w32(0x119c77c, 0x10eefda); w32(0x1192d98, 4);                                   /* the inverse square root; four lights at once */
    for (int i = 0; i < 32; i++) wf(0x119b468 + 4 * (uint32_t)i, (float)(i - 16) / 16.f); for (int i = 0; i < 256; i++) wf(0x119a068 + 4 * (uint32_t)i, (float)i); wf(0x119b868 + 4 * 6, 1.f / 64);
    w32(INST + 0x34, A + 0x100); w32(A + 0x118, MESH); w32(INST + 0x20, A + 0x200); w32(A + 0x218, MATS); w16(MESH, NV); w16(MESH + 8, NP); w16(MESH + 12, NG); w16(MESH + 18, 6); w32(MESH + 0x14, VI); w32(MESH + 0x18, POLY); w32(MESH + 0x1c, LIST); w32(MESH + 0x20, GRP); w32(MESH + 0x7c, ON);
    w32(CTX + 0x610, VF); w32(CTX + 0x614, A + 0x50000); w32(CTX + 0x618, PV); w32(CTX + 0x61c, VV); wf(CTX + 0x29c, 60); wf(CTX + 0x2a0, 60); wf(CTX + 0x2a4, 60);
    for (uint32_t i = 0; i < NV; i++) { for (uint32_t k = 0; k < 3; k++) { w16(VI + 20 * i + 2 * k, rn_(400) - 200); wf(VF + 12 * i + 4 * k, (float)rn_(1000) / 100 + (k == 2 ? 20 : -5)); } w16(VI + 20 * i + 14, rn_(32768)); pe2_mem[VV + i] = 1; }
    for (uint32_t i = 0; i < NP; i++) { uint32_t a = i * (NV - 3) / NP; w16(POLY + 8 * i + 2, a); w16(POLY + 8 * i + 4, a + 1 + rn_(2)); w16(POLY + 8 * i + 6, a + 3); pe2_mem[ON + i] = 1; }
    for (uint32_t i = 0; i < NG; i++) { w16(GRP + 4 * i, i < NG - 1 ? NP / NG : NP - (NG - 1) * (NP / NG)); w16(GRP + 4 * i + 2, i); w32(MATS + 4 * i, MAT); w16(LIST + 4 * i, i < NG - 1 ? NV / NG : NV - (NG - 1) * (NV / NG)); w16(LIST + 4 * i + 2, i); }
    for (int i = 0; i < 12; i++) wf(MTX + 4 * (uint32_t)i, (float)(i * 7 % 5) / 5 + .1f); uint32_t bones = A + 0x60000; w32(A + 0x324, bones);
    for (uint32_t i = 0; i < NG * 0x148 / 4; i++) wf(bones + 4 * i, (float)(i % 9) / 9 + .1f);
    for (uint32_t i = 0; i < 4; i++) { uint32_t l = A + 0x70000 + 0x100 * i; for (uint32_t k = 0; k < 64; k++) wf(l + 4 * k, (float)(k % 7) + 1); (void)l; }
    both("vertex transform 100383ec", 0x100383ec, (uint32_t[]){VI, A + 0x80000, MTX, NV, VV}, 5);
    both("hidden faces 1003c99d", 0x1003c99d, (uint32_t[]){INST, CTX}, 2);
    float inv; memcpy(&inv, &(uint32_t){0}, 4); wf(A + 0x434, 1); uint32_t one_; float f1 = 1; memcpy(&one_, &f1, 4);
    both("character light 10039401", 0x10039401, (uint32_t[]){INST, A + 0x300, A + 0x400, CTX, A + 0x500, one_}, 6);
    return 0;
}
