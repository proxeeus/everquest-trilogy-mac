/* What only EverQuest's 2001 client (eqgame.exe, 21 August 2001) needs. Addresses are from the decompiled client.

   1. Its own pointer kept under the Mac's. The game keeps its pointer's position and adds DirectInput's motion to it.
      Shown in a window on the Mac, that pointer and the real one start apart and drift. So the motion reported is the
      way from where the game's pointer is to where the Mac's is, and the two are always in one place. With the right
      button held (looking around) the motion is the mouse's own. 004eb36e reads the mouse.

   2. The Mac's resolutions. The client knows five sizes by number: 640x480 (0, also every page outside the world), then
      800x600, 1024x768, 1280x1024 and 1600x1200, as constants in its code. Those constants are read from pe2_imm[]
      instead (runtime/imm, pe2mac/lift_a64.py), and modes 1-4 become sizes macOS has for this screen. Everything else
      in the client asks for the width and height of the moment.

   3. Music in the world after a long stay at character select (a fault in the client's own code, so on Windows too). 9.5 seconds
      into its tune, character select filters the notes: only channels 0, 9 and 10 play, or those of the class being
      made (0x6ece18 = 3, channels in 0x6ece1c; 004e42d3 drops the rest). Enter World asks the music manager to end that
      (event 15), but the manager runs on every other frame there and the screen closes on the frame of the click: half
      the time the request is never seen, and loading the zone clears it. The music of trainers, merchants and fights
      then lost most of its parts until a zone's own music began, which sets the filter again (004e5649).

   4. Camping with a bag open went to server select, not character select (a fault in the client's own code). When the
      camp ends, the main loop (004d6c11) first looks for an open bag window. If there is one it closes it and returns
      without saying where to go next, so the client asks for a new zone on the connection that has just ended, reports
      itself disconnected and shows server select. The bags are now closed just before that check, the way the check
      itself closes them. The client takes its network queue's lock right before it, on every pass (004c4ee7, 004f1600).

   5. The client hung at 100% of a processor while entering the world, on a second login in one run (a fault in the
      client's own code). The nine sound packs are a list linked both ways. Playing a sound moves its pack to the front
      (004f9b8a) and leaves the links to the previous pack as they were. Leaving for server select takes the packs out
      by those links (004f9320), and once a sound of snd1.pfs has played (a hit, a jump, a door) snd9.pfs can end up
      followed by itself. The packs are mounted again on top of that, and the first sound that is in none of them is
      looked for forever (004f9a4e). The links are now put right before each pack is taken out, under the packs' own
      lock (006f0368), which both mounting and unmounting take first.

   6. The stone interface at every size. It is a page of 640x480 pixels, which the client puts in the middle of a larger
      screen (SCREENS SAME on): a quarter of the height at 3024x1890. 006b6504 is the size's number while such a page is up
      and 0 otherwise (0040e58b). All that is drawn on the screen then is shown as large as fits (d3d7.m, ddraw.m).

   7. The hole in the back of the human woman's plate helm (a fault in the game's own model, HUFHE03 in global_chr.s3d). Down
      the middle of the back the texture's u is a little below 0, so it goes on at the texture's other edge, where the
      eye slot is: see-through. The man's helm has 5/256 there. The engine reads a model file a piece at a time under a
      lock (10022463), so the piece is put right in memory as that lock is let go, before the engine looks at it. */
#include "pe2.h"
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>

static uint32_t rd(uint32_t a) { uint32_t v; memcpy(&v, P(a), 4); return v; }
static int client(void) {
    static int ok = -1; if (ok >= 0) return ok; ok = 0; if (strcasecmp(pe2_program_exe, "eqgame.exe")) return 0;
    uint32_t pe = rd(0x400000 + 0x3c); ok = pe < 0x1000 && rd(0x400000 + pe + 8) == 0x3b82e996u; return ok;
}

/* ---------------- the music filter ---------------- */
/* Each frame. 5 is the world (the game's state, 004d5d0f). Filters 2 and 3 are character select's alone: the zones' files
   only ask for 0 (none) and 1 (by distance). */
void pe2_eq_music(void) {
    uint32_t game = rd(0x6efe2c); uint8_t *filter = P(0x6ece18); if (!game || rd(game + 4) != 5 || *filter < 2) return;
    fprintf(stderr, "eq: character select's music filter was still on (%u, channels %#x): off\n", *filter, rd(0x6ece1c)); *filter = 0;
}

/* ---------------- a camp with a bag open, and the list of sound packs ---------------- */
static void wr(uint32_t a, uint32_t v) { memcpy(P(a), &v, 4); }
static _Thread_local int g_game;   /* this thread runs the game's main loop: it has read the mouse */
/* the two bag windows: +0x10 open, +0x174 the bag, whose byte 0xd6 says it is open; the window's third method closes it.
   Closing a container of the world (a forge) sends a packet; if that fails, 004f21d0 takes the queue's lock with the window
   still open, which leads back here: busy stops that */
static void close_bags(void) {
    static const uint32_t win[2] = {0x6e4e5c, 0x6e4e58};
    static _Thread_local int busy; if (busy) return; busy = 1;
    for (int i = 0; i < 2; i++) {
        uint32_t w = rd(win[i]); if (!w || !rd(w + 0x10)) continue;
        uint32_t bag = rd(w + 0x174); if (bag) *(uint8_t *)P(bag + 0xd6) = 0;
        pe2_callback_this(rd(rd(w) + 8), w, 0, 0); wr(w + 0x174, 0);
        fprintf(stderr, "eq: a bag was open as the world closed: closed first\n");
    }
    busy = 0;
}
/* a pack: +4 how many point to it, +8 its data, where +0xc is the next pack and +0x10 the previous one */
static void link_packs(void) {
    uint32_t before = 0, p = rd(0x6f0394);
    for (int i = 0; p && i < 64; i++) {
        uint32_t d = rd(p + 8), was = rd(d + 0x10);
        if (was != before) {
            if (before) wr(before + 4, rd(before + 4) + 1);
            if (was && rd(was + 4) > 1) wr(was + 4, rd(was + 4) - 1);
            wr(d + 0x10, before);
        }
        before = p; p = rd(d + 0xc);
    }
}
int pe2_eq_on;   /* 1: this is the client, and it runs */
/* each time a lock is taken: once before (held 0) and once after (held 1) */
void pe2_eq_lock(uint32_t cs, int held) {
    if (held) { if (cs == 0x6f0368) link_packs(); return; }
    if (!g_game || !*(uint8_t *)P(0x6b7111)) return;          /* 6b7111: the world is to close */
    uint32_t net = rd(0x6ecca8), game = rd(0x6efe2c); if (net && cs == net + 0xe4 && game && rd(game + 4) == 5) close_bags();
}

/* ---------------- the hole in a helm ---------------- */
/* a mesh as the file has it (fragment 0x36, format 0x15500): the numbers of vertices and of texture places at +0x4c, the
   vertices from +0x60, 6 bytes each, then the texture places, u and v in 256ths. Only this very mesh is touched. */
static int mend_helm(uint8_t *f, uint32_t size) {
    static const struct { int16_t i, u, v; } seam[10] = {{108, -9, 14}, {122, -9, 249}, {123, -9, 165}, {146, -9, 245}, {147, -9, 165}, {168, -14, 7}, {172, -14, 166}, {179, -14, 166}, {184, -14, 255}, {186, -14, 250}};
    uint16_t n[2]; if (size != 0x39d0) return 0; memcpy(n, f + 0x4c, 4); if (n[0] != 268 || n[1] != 268) return 0;
    uint8_t *t = f + 0x60 + 268 * 6; for (int i = 0; i < 10; i++) if (memcmp(t + seam[i].i * 4, &seam[i].u, 4)) return 0;
    for (int i = 0; i < 10; i++) { int16_t u = 5; memcpy(t + seam[i].i * 4, &u, 2); } return 1;
}
/* each time a lock is let go; ret: where that call returns to. 100224fe: a part of a file has been copied to where it was
   asked for. The reader: +0xc the lock, +0x8040 the size of the piece, +0x8044 the piece */
void pe2_eq_unlock(uint32_t cs, uint32_t ret) {
    if ((ret & 0xffff) != 0x24fe) return;                     /* a module starts on a multiple of 0x10000 */
    uint32_t at = pe2_module_by_name("eqgfx_dx7.dll"), pe; if (!at || ret != at + 0x224fe) return;
    pe = rd(at + 0x3c); if (pe >= 0x1000 || rd(at + pe + 8) != 0x3b6211f3u) return; uint32_t r = cs - 0xc, piece = rd(r + 0x8044);
    if (piece && mend_helm(P(piece), rd(r + 0x8040))) fprintf(stderr, "eq: the hole in the back of the human woman's plate helm: closed\n");
}

/* ---------------- the stone page ---------------- */
extern uint32_t pe2_imm[33];
/* 1: a page is up on a screen of w x h, and a place p on it is shown at p * k + x, p * k + y */
int pe2_eq_page(int w, int h, double *k, double *x, double *y) {
    if (!pe2_eq_on) return 0; uint32_t mode = rd(0x6b6504); if (mode < 1 || mode > 4) return 0;
    const uint32_t *e = pe2_imm + (mode - 1) * 8; if ((int)e[0] != w || (int)e[1] != h) return 0;
    double a = w / 640., b = h / 480.; *k = a < b ? a : b; if (*k <= 1) return 0;
    *x = (w - 640 * *k) / 2 - (int)e[2] * *k; *y = (h - 480 * *k) / 2 - (int)e[3] * *k; return 1;
}

/* ---------------- the pointer ---------------- */
int pe2_eq_mouse(int32_t *dx, int32_t *dy) {      /* called each time the client reads the mouse: every frame */
    if (client()) { g_game = 1; pe2_eq_music(); }
#ifdef PE2_GUI32
    int w64_mode_pointer(int *x, int *y); int x, y; if (!client() || !w64_mode_pointer(&x, &y)) return 0;
    int w = (int)rd(0x6b63fc), h = (int)rd(0x6b6400), cx = (int)rd(0x6efc80), cy = (int)rd(0x6efc84), mul = (int)rd(0x6b6420), mx, my;
    if (w < 640 || h < 480 || w > 8192 || h > 8192) return 0;
    if (rd(0x58fc6c) == 2) { mx = w - 1; my = h - 1; }                                   /* in the world: the whole screen */
    else {                                                                               /* a 640x480 page in the middle */
        double k, ox, oy; if (pe2_eq_page(w, h, &k, &ox, &oy)) { x = (int)floor((x + .5 - ox) / k); y = (int)floor((y + .5 - oy) / k); }
        x -= (w - 640) / 2; y -= (h - 480) / 2; mx = 0x274; my = 0x1cb;
    }
    x = x < 0 ? 0 : x > mx ? mx : x; y = y < 0 ? 0 : y > my ? my : y; if (mul < 2) mul = 1;
    *dx = (x - cx) / mul; *dy = (y - cy) / mul; return 1;
#else
    (void)dx; (void)dy; return 0;
#endif
}

/* ---------------- the resolutions ---------------- */
/* for each mode: width, height; where a 640x480 page starts (x, y) and the addresses of the same two as floats; where
   the frame rate is shown. The client's own values until pe2_eq_start */
uint32_t pe2_imm[33] = {
    800, 600, 80, 60, 0x534618, 0x53518c, 0x1d6, 0x167,       1024, 768, 192, 144, 0x535188, 0x535184, 0x246, 0x1bb,
    1280, 1024, 320, 272, 0x535180, 0x53517c, 0x2c6, 0x23b,   1600, 1200, 480, 360, 0x535178, 0x535174, 0x366, 0x293,
    0x6e4da8 /* where the player's character is found: the resolution button stops at 1024x768 for one without staff privileges */ };
static int g_mac;   /* 1: modes 1-4 are the Mac's */
/* the extra sizes DirectDraw's EnumDisplayModes lists */
int pe2_eq_mode(int i, int *w, int *h) { if (!g_mac || i < 0 || i > 3) return 0; *w = (int)pe2_imm[i * 8]; *h = (int)pe2_imm[i * 8 + 1]; return 1; }

typedef struct { int w, h; } size2;
static int ini_get(const char *sec, const char *key, const char *def, char *out, int n) {
    static pe2_fn f; if (!f) f = pe2_native_fn("kernel32.dll", "GetPrivateProfileStringA"); *out = 0; if (!f) return 0;
    char *s = lo_strdup(sec), *k = lo_strdup(key), *d = lo_strdup(def), *p = lo_strdup(".\\eqclient.ini"), *o = lo_alloc((uint32_t)n, 1);
    uint32_t a[6] = {A32(s), A32(k), A32(d), A32(o), (uint32_t)n, A32(p)}; f(a); snprintf(out, (size_t)n, "%s", o);
    lo_free(s); lo_free(k); lo_free(d); lo_free(p); lo_free(o); return *out != 0;
}
static void ini_put(const char *sec, const char *key, int v) {
    static pe2_fn f; if (!f) f = pe2_native_fn("kernel32.dll", "WritePrivateProfileStringA"); if (!f) return; char b[16]; snprintf(b, sizeof b, "%d", v);
    char *s = lo_strdup(sec), *k = lo_strdup(key), *d = lo_strdup(b), *p = lo_strdup(".\\eqclient.ini");
    uint32_t a[4] = {A32(s), A32(k), A32(d), A32(p)}; f(a); lo_free(s); lo_free(k); lo_free(d); lo_free(p);
}
static int usable(size2 s) { return s.w > 700 && s.h >= 480 && s.w <= 8192 && s.h <= 8192; }
/* The screen's own pixels without the strip beside the camera, then three smaller sizes of the same shape, each the one
   macOS has nearest to a share of that width. On a Retina screen mode 2 is the size macOS itself runs at (half). */
static int mac_sizes(size2 *o) {
    CGDirectDisplayID d = CGMainDisplayID(); const void *k[1] = {kCGDisplayShowDuplicateLowResolutionModes}, *v[1] = {kCFBooleanTrue};
    CFDictionaryRef opt = CFDictionaryCreate(0, k, v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFArrayRef ms = CGDisplayCopyAllDisplayModes(d, opt); CFRelease(opt); if (!ms) return 0;
    size2 all[256]; int n = 0; size2 nat = {0, 0}, top = {0, 0};
    for (CFIndex i = 0; i < CFArrayGetCount(ms) && n < 256; i++) {
        CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(ms, i); size2 s = {(int)CGDisplayModeGetWidth(m), (int)CGDisplayModeGetHeight(m)};
        if (!CGDisplayModeIsUsableForDesktopGUI(m) || !usable(s)) continue; all[n++] = s;
        if (CGDisplayModeGetIOFlags(m) & 0x02000000 /* kDisplayModeNativeFlag */ && (int)CGDisplayModeGetPixelWidth(m) >= nat.w) { nat.w = (int)CGDisplayModeGetPixelWidth(m); nat.h = (int)CGDisplayModeGetPixelHeight(m) > nat.h ? (int)CGDisplayModeGetPixelHeight(m) : nat.h; }
    }
    CFRelease(ms); if (!usable(nat)) { for (int i = 0; i < n; i++) if (all[i].w >= nat.w) nat = all[i]; } if (!usable(nat)) return 0;
    double notch = 0; extern double w64_notch(void); notch = w64_notch();   /* the share of the screen's height beside the camera */
    int room = (int)(nat.h * (1 - notch)); top = (size2){nat.w, 0};
    for (int i = 0; i < n; i++) if (all[i].w == nat.w && all[i].h <= room && all[i].h > top.h) top.h = all[i].h;
    if (top.h < room * 9 / 10) top.h = room & ~1;
    static const double hi[3] = {.42, .5, .68}, lo[3] = {.53, .67, .83}; const double *share = nat.w > 2200 ? hi : lo, shape = (double)top.w / top.h;
    for (int t = 0; t < 3; t++) {
        double want = share[t] * top.w, best = .07 * top.w; size2 s = {(int)(want / 8 + .5) * 8, 0}; s.h = (int)(s.w / shape / 2 + .5) * 2;
        for (int i = 0; i < n; i++) { double r = (double)all[i].w / all[i].h / shape, off = all[i].w > want ? all[i].w - want : want - all[i].w; if (r > .985 && r < 1.015 && off < best && all[i].w < top.w && (!t || all[i].w > o[t - 1].w)) { best = off; s = all[i]; } }
        o[t] = s;
    }
    o[3] = top; return 1;
}
/* Where the windows of the main screen start at a size that has no layout saved yet: the client's own layout for 1024x768
   (or the player's, if saved), each window as far from its nearest edge as there. */
static void layout(const char *sec, size2 s) {
    static const struct { const char *n; int x, y, w, h; } win[] = {
        {"PlayerWin", 915, 8, 95, 70}, {"PartyWin", 905, 108, 115, 110}, {"TargetWin", 905, 218, 115, 34}, {"HotButtonWin", 6, 595, 92, 236}, {"SpellsWin", 2, 27, 40, 216},
        {"ChatWin", 190, 586, 636, 149}, {"AffectWin", 892, 547, 128, 218}, {"MainMenuWin", 900, 550, 110, 200}, {"ItemDataWin", 312, 309, 0, 0}, {"InventoryWin", 262, 30, 0, 0}, {"TrackWin", 140, 10, 0, 0} };
    char b[64], k[40]; if (ini_get(sec, "PlayerWinX", "", b, sizeof b)) return;
    for (int i = 0; i < (int)(sizeof win / sizeof *win); i++) {
        int v[4] = {win[i].x, win[i].y, win[i].w, win[i].h}, had[4];
        for (int j = 0; j < 4; j++) { snprintf(k, sizeof k, "%s%c", win[i].n, "XYWH"[j]); had[j] = ini_get("Windows1024", k, "", b, sizeof b); if (had[j]) v[j] = atoi(b); }
        int w = v[2], h = v[3], cx = v[0] + w / 2, cy = v[1] + h / 2;
        int x = cx < 1024 / 3 ? v[0] : cx > 1024 * 2 / 3 ? s.w - (1024 - v[0]) : v[0] + (s.w - 1024) / 2;
        int y = cy < 768 / 3 ? v[1] : cy > 768 * 3 / 5 ? s.h - (768 - v[1]) : v[1] + (s.h - 768) / 2;
        snprintf(k, sizeof k, "%sX", win[i].n); ini_put(sec, k, x < 0 ? 0 : x); snprintf(k, sizeof k, "%sY", win[i].n); ini_put(sec, k, y < 0 ? 0 : y);
        if (had[2]) { snprintf(k, sizeof k, "%sW", win[i].n); ini_put(sec, k, w); } if (had[3]) { snprintf(k, sizeof k, "%sH", win[i].n); ini_put(sec, k, h); }
    }
}
/* before the client's first instruction */
void pe2_eq_start(void) {
    if (!client()) return; pe2_eq_on = 1; char b[200]; size2 s[4];
    /* eqclient.ini, [Defaults]: MacResolutions=FALSE keeps the 2001 sizes; MacResolutions=1280x800,1512x945,... names them */
    if (ini_get("Defaults", "MacResolutions", "", b, sizeof b) && (b[0] == 'F' || b[0] == 'f' || !strcmp(b, "0"))) return;
    if (sscanf(b, "%dx%d,%dx%d,%dx%d,%dx%d", &s[0].w, &s[0].h, &s[1].w, &s[1].h, &s[2].w, &s[2].h, &s[3].w, &s[3].h) != 8 && !mac_sizes(s)) return;
    for (int i = 0; i < 4; i++) { if (!usable(s[i]) || (i && s[i].w <= s[i - 1].w)) { fprintf(stderr, "eq: resolution %dx%d is not usable: the client keeps its own\n", s[i].w, s[i].h); return; } }
    float *f = lo_alloc(32, 1);
    /* text in the client, each with room for 11 characters: what Options shows, and the section a layout is saved in */
    static const uint32_t label[4] = {0x559d7c, 0x559d70, 0x559d64, 0x559d58}, section[4] = {0x55a7d8, 0x55a7cc, 0x55a7c0, 0x55a7b4};
    for (int i = 0; i < 4; i++) {
        uint32_t *e = pe2_imm + i * 8; int x = (s[i].w - 640) / 2, y = (s[i].h - 480) / 2; f[i * 2] = (float)x; f[i * 2 + 1] = (float)y;
        e[0] = (uint32_t)s[i].w; e[1] = (uint32_t)s[i].h; e[2] = (uint32_t)x; e[3] = (uint32_t)y; e[4] = A32(f + i * 2); e[5] = A32(f + i * 2 + 1); e[6] = (uint32_t)x + 390; e[7] = (uint32_t)y + 299;
        char t[12]; snprintf(t, sizeof t, "%d x %d", s[i].w, s[i].h); memcpy(P(label[i]), t, 12); snprintf(t, sizeof t, "UI%dx%d", s[i].w, s[i].h); memcpy(P(section[i]), t, 12); layout(t, s[i]);
    }
    /* every character may have all sizes: that one check is shown a stand-in that has the privilege (004197b2: byte 0xae0, bit 1) */
    uint8_t *who = lo_alloc(0xae4, 1); who[0xae0] = 2; uint32_t *at = lo_alloc(4, 1); *at = A32(who); pe2_imm[32] = A32(at);
    g_mac = 1; fprintf(stderr, "eq: resolutions 640x480 %dx%d %dx%d %dx%d %dx%d\n", s[0].w, s[0].h, s[1].w, s[1].h, s[2].w, s[2].h, s[3].w, s[3].h);
}
