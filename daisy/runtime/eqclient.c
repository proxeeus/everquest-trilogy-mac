/* What only EverQuest's 2001 client (eqgame.exe, 21 August 2001) needs: its own pointer kept under the Mac's.

   The game keeps its pointer's position and adds DirectInput's motion to it. Shown in a window on the Mac, that pointer
   and the real one start apart and drift. So the motion reported is the way from where the game's pointer is to where
   the Mac's is, and the two are always in one place. With the right button held (looking around) the motion is the
   mouse's own. Addresses are from the decompiled client: 004eb36e reads the mouse. */
#include "pe2.h"

static uint32_t rd(uint32_t a) { uint32_t v; memcpy(&v, P(a), 4); return v; }
static int client(void) {
    static int ok = -1; if (ok >= 0) return ok; ok = 0; if (strcasecmp(pe2_program_exe, "eqgame.exe")) return 0;
    uint32_t pe = rd(0x400000 + 0x3c); ok = pe < 0x1000 && rd(0x400000 + pe + 8) == 0x3b82e996u; return ok;
}
int pe2_eq_mouse(int32_t *dx, int32_t *dy) {
#ifdef PE2_GUI32
    int w64_mode_pointer(int *x, int *y); int x, y; if (!client() || !w64_mode_pointer(&x, &y)) return 0;
    int w = (int)rd(0x6b63fc), h = (int)rd(0x6b6400), cx = (int)rd(0x6efc80), cy = (int)rd(0x6efc84), mul = (int)rd(0x6b6420), mx, my;
    if (w < 640 || h < 480 || w > 8192 || h > 8192) return 0;
    if (rd(0x58fc6c) == 2) { mx = w - 1; my = h - 1; }                                   /* in the world: the whole screen */
    else { x -= (w - 640) / 2; y -= (h - 480) / 2; mx = 0x274; my = 0x1cb; }             /* a 640x480 page in the middle */
    x = x < 0 ? 0 : x > mx ? mx : x; y = y < 0 ? 0 : y > my ? my : y; if (mul < 2) mul = 1;
    *dx = (x - cx) / mul; *dy = (y - cy) / mul; return 1;
#else
    (void)dx; (void)dy; return 0;
#endif
}
