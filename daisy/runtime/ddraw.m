/* DirectDraw 1, 2, 4 and 7 for 32-bit programs, in software.

   Every surface's pixels live in low memory, so a game can Lock one and write it directly; Blt and BltFast copy,
   stretch, fill and colour-key between them here. The primary surface is shown on the game's window the way the
   Direct3D and OpenGL layers show frames: converted to BGRA in an IOSurface set as a layer's contents (w64/d9glue.m
   explains why a layer's own drawables are not used). A fullscreen game's primary is the display mode it set; a
   windowed game's primary is the desktop, and the part under its window's client area is what is shown.

   One implementation object stands behind each version of an interface (IDirectDraw, 2, 4, 7; IDirectDrawSurface,
   2, 3, 4, 7): QueryInterface hands back the same object through that version's method table. Direct3D 7 is in
   runtime/d3d7.m and draws into these surfaces; its older interfaces (IDirect3D, 2 and 3) are not here, so
   QueryInterface for them fails and a game that can draw without them does. */
#include "ddraw_priv.h"
#include "w32heap.h"
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <mach/mach_time.h>

pe2_fn pe2_native_fn(const char *dll, const char *name);
uint32_t com_vtable(const char *iface, const char *const *methods, uint32_t n);
void *com_new(uint32_t vtbl, uint32_t size);
#ifdef PE2_GUI32
NSView *w64_view(void *h);
static NSView *hwnd_view(uint32_t h) { return w64_view(P(h)); }
#else
NSView *pe2_hwnd_view(uint32_t h);
static NSView *hwnd_view(uint32_t h) { return pe2_hwnd_view(h); }
#endif

#define DD_OK 0
#define DDERR_GENERIC 0x80004005u
#define DDERR_UNSUPPORTED 0x80004001u
#define DDERR_NOINTERFACE 0x80004002u
#define DDERR_INVALIDPARAMS 0x80070057u
#define DDERR_OUTOFMEMORY 0x8007000Eu
#define DDERR_INVALIDMODE 0x88760078u
#define DDERR_NOTFOUND 0x887600FFu
#define DDERR_NOPALETTEATTACHED 0x88760083u
#define DDERR_NOCLIPPERATTACHED 0x88760082u
#define DDERR_NOCLIPLIST 0x887600CDu
#define DDERR_NOTLOCKED 0x887601A4u   /* (unused: an Unlock of an unlocked surface succeeds) */
#define DDERR_CANTCREATEDC 0x887601CAu

static int dd_trace(void) { static int t = -1; if (t < 0) t = getenv("DAISY_DD_TRACE") != 0; return t; }
#define TR(...) do { if (dd_trace()) fprintf(stderr, "ddraw: " __VA_ARGS__); } while (0)

/* ---------------- method tables ---------------- */
static const char *DD_M[] = {"QueryInterface", "AddRef", "Release", "Compact", "CreateClipper", "CreatePalette", "CreateSurface",
    "DuplicateSurface", "EnumDisplayModes", "EnumSurfaces", "FlipToGDISurface", "GetCaps", "GetDisplayMode", "GetFourCCCodes",
    "GetGDISurface", "GetMonitorFrequency", "GetScanLine", "GetVerticalBlankStatus", "Initialize", "RestoreDisplayMode",
    "SetCooperativeLevel", "SetDisplayMode", "WaitForVerticalBlank", "GetAvailableVidMem", "GetSurfaceFromDC",
    "RestoreAllSurfaces", "TestCooperativeLevel", "GetDeviceIdentifier", "StartModeTest", "EvaluateMode"};
static const char *DD1_M[] = {"QueryInterface", "AddRef", "Release", "Compact", "CreateClipper", "CreatePalette", "CreateSurface",
    "DuplicateSurface", "EnumDisplayModes", "EnumSurfaces", "FlipToGDISurface", "GetCaps", "GetDisplayMode", "GetFourCCCodes",
    "GetGDISurface", "GetMonitorFrequency", "GetScanLine", "GetVerticalBlankStatus", "Initialize", "RestoreDisplayMode",
    "SetCooperativeLevel", "SetDisplayMode1", "WaitForVerticalBlank"};
static const char *S_M[] = {"QueryInterface", "AddRef", "Release", "AddAttachedSurface", "AddOverlayDirtyRect", "Blt", "BltBatch",
    "BltFast", "DeleteAttachedSurface", "EnumAttachedSurfaces", "EnumOverlayZOrders", "Flip", "GetAttachedSurface", "GetBltStatus",
    "GetCaps", "GetClipper", "GetColorKey", "GetDC", "GetFlipStatus", "GetOverlayPosition", "GetPalette", "GetPixelFormat",
    "GetSurfaceDesc", "Initialize", "IsLost", "Lock", "ReleaseDC", "Restore", "SetClipper", "SetColorKey", "SetOverlayPosition",
    "SetPalette", "Unlock", "UpdateOverlay", "UpdateOverlayDisplay", "UpdateOverlayZOrder", "GetDDInterface", "PageLock",
    "PageUnlock", "SetSurfaceDesc", "SetPrivateData", "GetPrivateData", "FreePrivateData", "GetUniquenessValue",
    "ChangeUniquenessValue", "SetPriority", "GetPriority", "SetLOD", "GetLOD"};
static const char *P_M[] = {"QueryInterface", "AddRef", "Release", "GetCaps", "GetEntries", "Initialize", "SetEntries"};
static const char *C_M[] = {"QueryInterface", "AddRef", "Release", "GetClipList", "GetHWnd", "Initialize", "IsClipListChanged",
    "SetClipList", "SetHWnd"};
static const int DD_N[4] = {23, 24, 28, 30};          /* IDirectDraw, 2, 4, 7 */
static const int S_N[5] = {36, 39, 40, 45, 49};       /* IDirectDrawSurface, 2, 3, 4, 7 */
static uint32_t vt_dd[4], vt_s[5], vt_p, vt_c;
static void tables(void) {
    if (vt_p) return;
    vt_dd[0] = com_vtable("ddimpl", DD1_M, DD_N[0]);
    for (int i = 1; i < 4; i++) vt_dd[i] = com_vtable("ddimpl", DD_M, DD_N[i]);
    for (int i = 0; i < 5; i++) vt_s[i] = com_vtable("ddsimpl", S_M, S_N[i]);
    vt_p = com_vtable("ddpimpl", P_M, 7); vt_c = com_vtable("ddcimpl", C_M, 9);
}

/* ---------------- objects ---------------- */
static uint32_t dd_ifc(dddev *d, int slot) { return ifc(&d->o, vt_dd[slot], slot); }
static uint32_t s_ifc(ddsurf *s, int slot) { return ifc(&s->o, vt_s[slot], slot); }

/* interface versions by the first 32 bits of their IIDs */
static int dd_slot_of(uint32_t d1) { switch (d1) { case 0x6C14DB80: return 0; case 0xB3A6F3E0: return 1; case 0x9C59509A: return 2; case 0x15E65EC0: return 3; } return -1; }
static int s_slot_of(uint32_t d1) { switch (d1) { case 0x6C14DB81: return 0; case 0x57805885: return 1; case 0xDA044E00: return 2; case 0x0B2B8630: return 3; case 0x06675A80: return 4; } return -1; }

/* ---------------- pixels ---------------- */
static void set_format(ddsurf *s, int bpp, uint32_t r, uint32_t g, uint32_t b, uint32_t a) {
    s->bpp = bpp; s->rmask = r; s->gmask = g; s->bmask = b; s->amask = a;
    if (!r && bpp == 16) { s->rmask = 0xF800; s->gmask = 0x07E0; s->bmask = 0x001F; }
    if (!r && bpp == 32) { s->rmask = 0xFF0000; s->gmask = 0xFF00; s->bmask = 0xFF; }
}
static int alloc_px(ddsurf *s) {
    if (s->gpu_mem) {   /* whole 16 KB pages, and rows as Metal wants them for a texture over plain memory */
        s->pitch = ((s->w * (s->bpp / 8)) + 255) & ~255;
        uint32_t n = ((uint32_t)(s->pitch * s->h) + 0x3fff) & ~0x3fffu;
        s->px_base = lo_alloc(n + 0x4000, 1); if (!s->px_base) return 0;
        s->px = (uint8_t *)(((uintptr_t)s->px_base + 0x3fff) & ~(uintptr_t)0x3fff); return 1;
    }
    s->pitch = ((s->w * (s->bpp / 8)) + 3) & ~3;
    s->px = lo_alloc((uint32_t)(s->pitch * s->h ? s->pitch * s->h : 4), 1);
    return s->px != 0;
}
static uint32_t get_px(const ddsurf *s, int x, int y) {
    const uint8_t *r = s->px + y * s->pitch;
    switch (s->bpp) { case 8: return r[x]; case 16: return ((const uint16_t *)r)[x]; case 24: return r[3 * x] | r[3 * x + 1] << 8 | r[3 * x + 2] << 16; default: return ((const uint32_t *)r)[x]; }
}
static void put_px(ddsurf *s, int x, int y, uint32_t v) {
    uint8_t *r = s->px + y * s->pitch;
    switch (s->bpp) { case 8: r[x] = (uint8_t)v; break; case 16: ((uint16_t *)r)[x] = (uint16_t)v; break;
                      case 24: r[3 * x] = (uint8_t)v; r[3 * x + 1] = (uint8_t)(v >> 8); r[3 * x + 2] = (uint8_t)(v >> 16); break;
                      default: ((uint32_t *)r)[x] = v; }
}
static uint32_t chan(uint32_t v, uint32_t m) {    /* the channel under mask m, widened to 8 bits */
    if (!m) return 0; int sh = __builtin_ctz(m); uint32_t bits = 32 - __builtin_clz(m >> sh), c = (v & m) >> sh;
    return bits >= 8 ? c >> (bits - 8) : (c << (8 - bits)) | (bits ? c >> (2 * bits - 8 > 0 ? 2 * bits - 8 : 0) : 0);
}
static ddpal *pal_of(const ddsurf *s) { return s->pal ? s->pal : s->dd && s->dd->primary && s->dd->primary->pal ? s->dd->primary->pal : 0; }
static uint32_t to_bgra(const ddsurf *s, uint32_t v) {
    if (s->bpp == 8) { ddpal *p = pal_of(s); return p ? p->bgra[v & 255] : 0xFF000000u | v * 0x010101u; }
    return 0xFF000000u | chan(v, s->rmask) << 16 | chan(v, s->gmask) << 8 | chan(v, s->bmask);
}
static uint32_t from_bgra(const ddsurf *s, uint32_t c) {
    if (s->bpp == 8) {   /* the nearest palette entry */
        ddpal *p = pal_of(s); if (!p) return (c & 0xFF);
        int best = 0, bd = 1 << 30;
        for (int i = 0; i < 256; i++) { int dr = (int)((p->bgra[i] >> 16) & 255) - (int)((c >> 16) & 255), dg = (int)((p->bgra[i] >> 8) & 255) - (int)((c >> 8) & 255), db = (int)(p->bgra[i] & 255) - (int)(c & 255);
            int dd = dr * dr + dg * dg + db * db; if (dd < bd) { bd = dd; best = i; if (!dd) break; } }
        return (uint32_t)best;
    }
    uint32_t r = (c >> 16) & 255, g = (c >> 8) & 255, b = c & 255, v = 0;
    #define PUT(x, m) if (m) { int sh = __builtin_ctz(m); uint32_t bits = 32 - __builtin_clz((m) >> sh); v |= ((bits >= 8 ? (x) << (bits - 8) : (x) >> (8 - bits)) << sh) & (m); }
    PUT(r, s->rmask) PUT(g, s->gmask) PUT(b, s->bmask)
    #undef PUT
    return v | s->amask;
}

/* ---------------- showing the primary ---------------- */
static void client_origin(uint32_t hwnd, int *x, int *y) {
    *x = *y = 0; static pe2_fn c2s; if (!c2s) c2s = pe2_native_fn("user32.dll", "ClientToScreen");
    if (!c2s || !hwnd) return;
    int32_t *pt = lo_alloc(8, 1); uint32_t a[2] = {hwnd, A32(pt)}; c2s(a); *x = pt[0]; *y = pt[1]; lo_free(pt);
}
static void attach_layer(dddev *d) {
    NSView *v = hwnd_view(d->hwnd);
    if (!v || v == d->view) return;
    d->view = v; CALayer *ly = [CALayer layer]; [ly retain];
    CALayer *old = d->ly; d->ly = ly;
    void (^at)(void) = ^{
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (old) { [old removeFromSuperlayer]; [old release]; }
        v.wantsLayer = YES; ly.frame = v.layer.bounds; ly.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
        ly.contentsGravity = kCAGravityResizeAspect; ly.opaque = YES; ly.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
        ly.magnificationFilter = kCAFilterNearest;   /* old games' pixels stay sharp when scaled up */
        [v.layer addSublayer:ly]; [CATransaction commit];
    };
    if (pthread_main_np()) at(); else dispatch_sync(dispatch_get_main_queue(), at);
#ifdef PE2_GUI32
    void w64_mode_placed(void); if (d->mode_set) w64_mode_placed();
#endif
}
uint32_t dd_px_to_bgra(const ddsurf *s, uint32_t v) {
    uint32_t c = to_bgra(s, v); if (!s->amask) return c;
    uint32_t m = s->amask, sh = (uint32_t)__builtin_ctz(m), top = m >> sh, a = (v & m) >> sh;
    return (c & 0xFFFFFF) | ((a * 255 + top / 2) / top) << 24;
}
uint32_t dd_surface7(ddsurf *s) { return s_ifc(s, 4); }
uint32_t dd_device7(dddev *d) { return dd_ifc(d, 3); }
/* the next of three pictures the screen shows in turn, w x h */
static IOSurfaceRef ring_next(dddev *d, int w, int h) {
    if (w != d->rw || h != d->rh) {
        for (int i = 0; i < 3; i++) { if (d->ring[i]) CFRelease(d->ring[i]); [(id)d->ringtex[i] release]; d->ringtex[i] = 0;
            NSDictionary *p = @{ (id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h), (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfacePixelFormat: @((uint32_t)'BGRA') };
            d->ring[i] = IOSurfaceCreate((CFDictionaryRef)p); }
        d->rw = w; d->rh = h;
    }
    return d->ring[d->rcur = (d->rcur + 1) % 3];
}
static void on_layer(CALayer *ly, IOSurfaceRef o) {
    CFRetain(o); dispatch_async(dispatch_get_main_queue(), ^{ [CATransaction begin]; [CATransaction setDisableActions:YES]; ly.contents = (id)o; [CATransaction commit]; CFRelease(o); });
}
static void put_up(dddev *d, IOSurfaceRef o) { on_layer(d->ly, o); d->last_show = mach_absolute_time(); d->dirty = 0; }
/* a full-screen program's flip: the GPU itself draws the finished back buffer into the picture, with the frame's own
   work (at 3024x1890 the processor's copy is 23 million bytes a frame). Ends the frame: the picture goes up when the GPU has
   drawn it, and the program does not wait for that. 0: show() has to do it */
static int show_gpu(dddev *d, ddsurf *s) {
    if (!d || !(d->coop & 0x11)) return 0;
    pthread_mutex_lock(&d->mu); attach_layer(d); int ok = 0;
    int w = s->w, h = s->h;
#ifdef PE2_GUI32
    /* the stone page goes straight to the pixels of the window, whatever the resolution: enlarged twice it would be soft */
    ddpage g; int pw, ph; void w64_mode_pixels(int *w, int *h); if (page_of(s, &g)) { w64_mode_pixels(&pw, &ph); if (pw > w && ph > h) { w = pw; h = ph; } }
#endif
    if (d->ly) { IOSurfaceRef o = ring_next(d, w, h); ok = o && d3d7_copy(s, o, &d->ringtex[d->rcur]);
        if (ok) { CALayer *ly = d->ly; CFRetain(o); d->last_show = mach_absolute_time(); d->dirty = 0; d3d7_submit(^{ on_layer(ly, o); CFRelease(o); }); } else d3d7_finish(); }
    pthread_mutex_unlock(&d->mu); return ok;
}
static void show(dddev *d) {
    ddsurf *s = d->primary; if (!s || !s->px) return;
    pthread_mutex_lock(&d->mu);
    attach_layer(d);
    int x0 = 0, y0 = 0, w = s->w, h = s->h;
    uint32_t hw = s->clip && s->clip->hwnd ? s->clip->hwnd : d->hwnd;
    if (!(d->coop & 0x11) && hw) {          /* windowed: the client area's part of the desktop-sized primary */
        NSView *v = hwnd_view(hw); __block NSSize sz = NSMakeSize(640, 480);
        if (v) { if (pthread_main_np()) sz = v.bounds.size; else dispatch_sync(dispatch_get_main_queue(), ^{ sz = v.bounds.size; }); }
        client_origin(hw, &x0, &y0); w = (int)sz.width; h = (int)sz.height;
        if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0; if (x0 + w > s->w) w = s->w - x0; if (y0 + h > s->h) h = s->h - y0;
    }
    if (w <= 0 || h <= 0 || !d->ly) { pthread_mutex_unlock(&d->mu); return; }
    static uint32_t *t16, t16_g;   /* every 16-bit colour as shown, for the channel masks it was made with */
    if (s->bpp == 16 && (!t16 || t16_g != s->gmask)) { if (!t16) t16 = malloc(65536 * 4); for (uint32_t v = 0; v < 65536; v++) t16[v] = to_bgra(s, v); t16_g = s->gmask; }
    IOSurfaceRef o = ring_next(d, w, h); if (!o) { pthread_mutex_unlock(&d->mu); return; }
    IOSurfaceLock(o, 0, 0); uint8_t *dst = IOSurfaceGetBaseAddress(o); size_t dp = IOSurfaceGetBytesPerRow(o);
    for (int y = 0; y < h; y++) {
        uint32_t *row = (uint32_t *)(dst + y * dp);
        if (s->bpp == 32 && s->rmask == 0xFF0000) { const uint32_t *sr = (const uint32_t *)(s->px + (y0 + y) * s->pitch) + x0; for (int x = 0; x < w; x++) row[x] = sr[x] | 0xFF000000u; }
        else if (s->bpp == 16) { const uint16_t *sr = (const uint16_t *)(s->px + (y0 + y) * s->pitch) + x0; for (int x = 0; x < w; x++) row[x] = t16[sr[x]]; }
        else for (int x = 0; x < w; x++) row[x] = to_bgra(s, get_px(s, x0 + x, y0 + y));
    }
    IOSurfaceUnlock(o, 0, 0); put_up(d, o);
    pthread_mutex_unlock(&d->mu);
}
/* a game that draws straight onto the primary (no flip) is shown at most 60 times a second, by a timer */
static void touched(ddsurf *s) {
    s->uniq++;
    if (!s->dd || !s->primary) return;
    dddev *d = s->dd; d->dirty = 1;
    if (!d->timer) {
        d->timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0));
        dispatch_source_set_timer(d->timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 60, NSEC_PER_MSEC);
        dispatch_source_set_event_handler(d->timer, ^{ if (d->dirty) show(d); });
        dispatch_resume(d->timer);
    }
}

/* ---------------- DirectDraw ---------------- */
static uint32_t dd_new(int slot) {
    tables();
    dddev *d = calloc(1, sizeof *d); d->o.ref = 1; pthread_mutex_init(&d->mu, 0);
    NSRect f = NSScreen.mainScreen.frame; d->mw = (int)f.size.width; d->mh = (int)f.size.height; d->mbpp = 32;
    TR("DirectDraw created (interface %d)\n", slot);
    return dd_ifc(d, slot);
}
NATIVE(ddraw, DirectDrawCreate, 3) { if (!a[1]) return DDERR_INVALIDPARAMS; PUTOBJ(a[1], dd_new(0)); return DD_OK; }
NATIVE(ddraw, DirectDrawCreateEx, 4) {
    if (!a[1]) return DDERR_INVALIDPARAMS;
    int sl = a[2] ? dd_slot_of(*(uint32_t *)P(a[2])) : 3; if (sl < 0) sl = 3;
    PUTOBJ(a[1], dd_new(sl)); return DD_OK;
}
NATIVE(ddraw, DirectDrawCreateClipper, 3) {
    tables(); ddclip *c = calloc(1, sizeof *c); c->o.ref = 1; PUTOBJ(a[1], ifc(&c->o, vt_c, 0)); return DD_OK;
}
static uint32_t enum_one(uint32_t cb, uint32_t ctx, int ex) {
    char *desc = lo_alloc(32, 1), *name = lo_alloc(16, 1); strcpy(desc, "Primary Display Driver"); strcpy(name, "display");
    uint32_t args[5] = {0, A32(desc), A32(name), ctx, 0}; pe2_callback(cb, args, ex ? 5 : 4); return DD_OK;
}
NATIVE(ddraw, DirectDrawEnumerateA, 2) { return enum_one(a[0], a[1], 0); }
NATIVE(ddraw, DirectDrawEnumerateExA, 3) { return enum_one(a[0], a[1], 1); }
NATIVE(ddraw, DirectDrawEnumerateW, 2) { return DD_OK; }
NATIVE(ddraw, DirectDrawEnumerateExW, 3) { return DD_OK; }

static uint32_t dd_release(ddobj *o) { return (uint32_t)--o->ref; }
NATIVE(ddimpl, QueryInterface, 3) {
    dddev *d = IMPL(a[0]); uint32_t d1 = a[1] ? *(uint32_t *)P(a[1]) : 0; int sl = dd_slot_of(d1);
    if (d1 == 0) sl = VER(a[0]);                       /* IUnknown */
    if (d1 == 0xF5049E77) { PUTOBJ(a[2], d3d7_interface(d)); return DD_OK; }   /* IDirect3D7 */
    if (sl < 0) { TR("QueryInterface %08x: no\n", d1); if (a[2]) PUTOBJ(a[2], 0); return DDERR_NOINTERFACE; }
    d->o.ref++; PUTOBJ(a[2], dd_ifc(d, sl)); return DD_OK;
}
NATIVE(ddimpl, AddRef, 1) { return (uint32_t)++((dddev *)IMPL(a[0]))->o.ref; }
NATIVE(ddimpl, Release, 1) { return dd_release(&((dddev *)IMPL(a[0]))->o); }
NATIVE(ddimpl, Compact, 1) { return DD_OK; }
NATIVE(ddimpl, CreateClipper, 4) { tables(); ddclip *c = calloc(1, sizeof *c); c->o.ref = 1; PUTOBJ(a[2], ifc(&c->o, vt_c, 0)); return DD_OK; }
NATIVE(ddimpl, CreatePalette, 5) {
    tables(); ddpal *p = calloc(1, sizeof *p); p->o.ref = 1; p->caps = a[1];
    const uint8_t *e = P(a[2]); int n = (a[1] & 4) ? 256 : (a[1] & 2) ? 16 : (a[1] & 1) ? 4 : 256;
    for (int i = 0; e && i < n; i++) { memcpy(p->raw + 4 * i, e + 4 * i, 4); p->bgra[i] = 0xFF000000u | e[4 * i] << 16 | e[4 * i + 1] << 8 | e[4 * i + 2]; }
    PUTOBJ(a[3], ifc(&p->o, vt_p, 0)); return DD_OK;
}
static void fill_pf(const ddsurf *s, uint8_t *pf) {
    memset(pf, 0, 32); uint32_t *u = (uint32_t *)pf; u[0] = 32;
    if (s->zbits) { u[1] = 0x400; u[3] = (uint32_t)s->zbits; u[5] = s->zbits == 16 ? 0xFFFF : s->zbits == 24 ? 0xFFFFFF : 0xFFFFFFFF; return; }   /* DDPF_ZBUFFER */
    if (s->bpp == 8) { u[1] = 0x60; u[3] = 8; }       /* DDPF_RGB | DDPF_PALETTEINDEXED8 */
    else { u[1] = 0x40 | (s->amask ? 1 : 0); u[3] = (uint32_t)s->bpp; u[4] = s->rmask; u[5] = s->gmask; u[6] = s->bmask; u[7] = s->amask; }
}
static void fill_desc(const ddsurf *s, uint8_t *d, int v47) {
    uint32_t size = *(uint32_t *)d; if (size != 108 && size != 124) size = v47 ? 124 : 108;
    memset(d, 0, size); uint32_t *u = (uint32_t *)d; u[0] = size;
    u[1] = 0x1 | 0x2 | 0x4 | 0x8 | 0x1000;            /* CAPS HEIGHT WIDTH PITCH PIXELFORMAT */
    u[2] = (uint32_t)s->h; u[3] = (uint32_t)s->w; u[4] = (uint32_t)s->pitch;
    if (s->chain_n > 1) { u[1] |= 0x20; u[5] = (uint32_t)s->chain_n - 1; }
    if (s->has_srckey) { u[1] |= 0x10000; u[16] = s->srckey_lo; u[17] = s->srckey_hi; }
    if (s->mips > 1) { u[1] |= 0x20000; u[6] = (uint32_t)s->mips; }
    fill_pf(s, d + 72); u[26] = s->caps; if (size == 124) u[27] = s->caps2;
}
static int mode_ok(int w, int h, int bpp) { return w > 0 && h > 0 && (bpp == 8 || bpp == 16 || bpp == 32); }
static ddsurf *surf_new(dddev *d, int w, int h, int bpp, uint32_t caps) {
    ddsurf *s = calloc(1, sizeof *s); s->o.ref = 1; s->dd = d; s->w = w; s->h = h; s->caps = caps;
    s->gpu_mem = (caps & (0x200 | 0x2000)) != 0 || (caps & 0x4);   /* primary, 3D target, back buffer */
    set_format(s, bpp, 0, 0, 0, 0);
    if (!alloc_px(s)) { free(s); return 0; }
    return s;
}
NATIVE(ddimpl, CreateSurface, 4) {
    dddev *d = IMPL(a[0]); uint8_t *ds = P(a[1]); if (!ds || !a[2]) return DDERR_INVALIDPARAMS;
    uint32_t *u = (uint32_t *)ds, fl = u[1], caps = (fl & 1) ? u[26] : 0;
    int slot = VER(a[0]) == 3 ? 4 : VER(a[0]) == 2 ? 3 : 0;   /* IDirectDraw7 makes IDirectDrawSurface7, 4 makes 4 */
    int bpp = d->mbpp;
    int zbits = 0;
    if (fl & 0x1000) { uint32_t *pf = (uint32_t *)(ds + 72); if (pf[1] & 0x20) bpp = 8; else if (pf[1] & 0x40) bpp = (int)pf[3]; else if (pf[1] & 0x400) { zbits = (int)pf[3]; bpp = zbits == 16 ? 16 : 32; } }
    uint32_t caps2 = (fl & 1) && u[0] == 124 ? u[27] : 0;
    ddsurf *s;
    if (caps & 0x200) {                                /* the primary (and its back buffers) */
        s = surf_new(d, d->mw, d->mh, d->mbpp, caps | 0x8000 | 0x20); if (!s) return DDERR_OUTOFMEMORY;
        s->primary = 1; d->primary = s;
        int nb = (fl & 0x20) ? (int)u[5] : 0; if (nb < 0 || nb > 3) nb = 1;
        s->chain_n = nb + 1; s->chain = calloc((size_t)s->chain_n, sizeof *s->chain); s->chain[0] = s;
        for (int i = 1; i <= nb; i++) { ddsurf *b = surf_new(d, d->mw, d->mh, d->mbpp, (caps & ~(0x200u | 0x20u)) | 0x4); if (!b) return DDERR_OUTOFMEMORY; s->chain[i] = b; }
        if (nb) s->back = s->chain[1];
        for (int i = 1; i < nb; i++) s->chain[i]->back = s->chain[i + 1];
        TR("primary %dx%d %d bpp, %d back buffer(s), %s\n", s->w, s->h, s->bpp, nb, d->coop & 0x11 ? "fullscreen" : "windowed");
    } else {
        int w = (fl & 4) ? (int)u[3] : d->mw, h = (fl & 2) ? (int)u[2] : d->mh;
        if (w <= 0 || h <= 0 || w > 16384 || h > 16384) return DDERR_INVALIDPARAMS;
        s = surf_new(d, w, h, bpp, caps ? caps : 0x40); if (!s) return DDERR_OUTOFMEMORY;
        if (fl & 0x1000) { uint32_t *pf = (uint32_t *)(ds + 72); if ((pf[1] & 0x40) && !(pf[1] & 0x20)) set_format(s, bpp, pf[4], pf[5], pf[6], (pf[1] & 1) ? pf[7] : 0); }
        if (fl & 0x10000) { s->has_srckey = 1; s->srckey_lo = u[16]; s->srckey_hi = u[17]; }
        s->zbits = zbits; s->caps2 = caps2;
        if ((caps & 0x401000) == 0x401000 && (caps & 0x8)) {   /* a texture with its smaller levels: each is attached to the one above */
            int n = 1; for (int x = w > h ? w : h; x > 1; x >>= 1) n++;
            if ((fl & 0x20000) && u[6] && (int)u[6] < n) n = (int)u[6];
            s->mips = n; ddsurf *top = s;
            for (int i = 1; i < n; i++) {
                int mw = w >> i, mh = h >> i; ddsurf *m = surf_new(d, mw ? mw : 1, mh ? mh : 1, bpp, caps); if (!m) return DDERR_OUTOFMEMORY;
                m->bpp = s->bpp; m->rmask = s->rmask; m->gmask = s->gmask; m->bmask = s->bmask; m->amask = s->amask;
                m->caps2 = caps2 | 0x10000; m->mips = n - i; top->mip = m; top = m;   /* DDSCAPS2_MIPMAPSUBLEVEL */
            }
        }
        TR("surface %dx%d %d bpp caps %#x/%#x masks %x %x %x %x levels %d z %d\n", w, h, s->bpp, s->caps, s->caps2, s->rmask, s->gmask, s->bmask, s->amask, s->mips, zbits);
    }
    PUTOBJ(a[2], s_ifc(s, slot)); return DD_OK;
}
NATIVE(ddimpl, DuplicateSurface, 3) { return DDERR_UNSUPPORTED; }
NATIVE(ddimpl, EnumDisplayModes, 5) {
    static const int m[][2] = {{320, 200}, {320, 240}, {640, 400}, {640, 480}, {800, 600}, {1024, 768}, {1152, 864}, {1280, 720}, {1280, 800}, {1280, 960}, {1280, 1024}, {1366, 768}, {1600, 900}, {1600, 1200}, {1680, 1050}, {1920, 1080}};
    static const int b[] = {8, 16, 32};
    int n = (int)(sizeof m / sizeof *m), x[2]; int pe2_eq_mode(int i, int *w, int *h);   /* runtime/eqclient.c: the Mac's own sizes */
    int v47 = VER(a[0]) >= 2; uint32_t sz = v47 ? 124 : 108; uint8_t *ds = lo_alloc(sz, 1);
    const uint32_t *flt = P(a[2]);
    for (int i = 0; i < n || pe2_eq_mode(i - n, x, x + 1); i++) for (int j = 0; j < 3; j++) {
        const int *q = i < n ? m[i] : x;
        if (flt && (flt[1] & 4) && flt[3] != (uint32_t)q[0]) continue;
        if (flt && (flt[1] & 2) && flt[2] != (uint32_t)q[1]) continue;
        if (flt && (flt[1] & 0x1000) && ((uint32_t *)(flt + 18))[3] != (uint32_t)b[j]) continue;
        ddsurf t = {0}; t.w = q[0]; t.h = q[1]; set_format(&t, b[j], 0, 0, 0, 0); t.pitch = t.w * b[j] / 8;
        *(uint32_t *)ds = sz; fill_desc(&t, ds, v47); ((uint32_t *)ds)[1] |= 0x40000; ((uint32_t *)ds)[6] = 60;   /* REFRESHRATE */
        uint32_t args[2] = {A32(ds), a[3]};
        if (!(uint32_t)pe2_callback(a[4], args, 2)) { lo_free(ds); return DD_OK; }
    }
    lo_free(ds); return DD_OK;
}
NATIVE(ddimpl, EnumSurfaces, 5) { return DD_OK; }
NATIVE(ddimpl, FlipToGDISurface, 1) { return DD_OK; }
NATIVE(ddimpl, GetCaps, 3) {
    for (int k = 1; k <= 2; k++) { uint32_t *c = P(a[k]); if (!c) continue; uint32_t sz = c[0] ? c[0] : 380; if (sz > 400) sz = 400;
        memset(c, 0, sz); c[0] = sz; c[1] = 0x40 | 0x200 | 0x400000 | 0x04000000 | 0x8000;   /* BLT BLTSTRETCH COLORKEY BLTCOLORFILL PALETTE */
        c[1] |= 0x1; c[2] = 0x80000 | 0x20000000;                                            /* 3D; CANRENDERWINDOWED FLIPNOVSYNC */
        c[3] = 0x200; c[6] = 0x4 | 0x40; c[15] = 256u << 20; c[16] = 256u << 20;
        if (sz >= 380) c[91] = 0x10000000 | 0x400000 | 0x20000 | 0x4000 | 0x2000 | 0x1000 | 0x200 | 0x40 | 0x20 | 0x10 | 0x8 | 0x4; }   /* the surfaces there can be */
    return DD_OK;
}
NATIVE(ddimpl, GetDisplayMode, 2) {
    dddev *d = IMPL(a[0]); ddsurf t = {0}; t.w = d->mw; t.h = d->mh; set_format(&t, d->mbpp, 0, 0, 0, 0); t.pitch = t.w * d->mbpp / 8;
    fill_desc(&t, P(a[1]), VER(a[0]) >= 2); ((uint32_t *)P(a[1]))[1] |= 0x40000; ((uint32_t *)P(a[1]))[6] = 60; return DD_OK;
}
NATIVE(ddimpl, GetFourCCCodes, 3) { if (a[1]) *(uint32_t *)P(a[1]) = 0; return DD_OK; }
NATIVE(ddimpl, GetGDISurface, 2) { dddev *d = IMPL(a[0]); if (!d->primary) return DDERR_NOTFOUND; d->primary->o.ref++; PUTOBJ(a[1], s_ifc(d->primary, VER(a[0]) == 3 ? 4 : VER(a[0]) == 2 ? 3 : 0)); return DD_OK; }
NATIVE(ddimpl, GetMonitorFrequency, 2) { if (a[1]) *(uint32_t *)P(a[1]) = 60; return DD_OK; }
NATIVE(ddimpl, GetScanLine, 2) { if (a[1]) *(uint32_t *)P(a[1]) = 0; return DD_OK; }
NATIVE(ddimpl, GetVerticalBlankStatus, 2) { static int t; if (a[1]) *(uint32_t *)P(a[1]) = (uint32_t)(t ^= 1); return DD_OK; }
NATIVE(ddimpl, Initialize, 2) { return DD_OK; }
NATIVE(ddimpl, RestoreDisplayMode, 1) {
#ifdef PE2_GUI32
    void w64_display_mode(void *h, int mw, int mh); dddev *d = IMPL(a[0]); if (d->mode_set) { d->mode_set = 0; w64_display_mode(0, 0, 0); }
#endif
    return DD_OK; }
NATIVE(ddimpl, SetCooperativeLevel, 3) {
    dddev *d = IMPL(a[0]); d->hwnd = a[1]; d->coop = a[2];
    TR("cooperative level %#x on window %#x\n", a[2], a[1]); return DD_OK;
}
/* an exclusive program's window covers the screen of the mode it set, as Windows sees to */
static void cover(dddev *d) {
#ifdef PE2_GUI32
    void w64_display_mode(void *h, int mw, int mh);
    if (d->mode_set && (d->coop & 0x10) && d->hwnd) w64_display_mode(P(d->hwnd), d->mw, d->mh);
#endif
}
static uint32_t set_mode(dddev *d, int w, int h, int bpp) {
    if (!mode_ok(w, h, bpp)) { TR("display mode %dx%dx%d refused\n", w, h, bpp); return DDERR_INVALIDMODE; }
    d->mw = w; d->mh = h; d->mbpp = bpp; d->mode_set = 1; TR("display mode %dx%d %d bpp\n", w, h, bpp); cover(d); return DD_OK;
}
NATIVE(ddimpl, SetDisplayMode1, 4) { return set_mode(IMPL(a[0]), (int)a[1], (int)a[2], (int)a[3]); }
NATIVE(ddimpl, SetDisplayMode, 6) { return set_mode(IMPL(a[0]), (int)a[1], (int)a[2], (int)a[3]); }
NATIVE(ddimpl, WaitForVerticalBlank, 3) {
    /* the next 60 Hz tick: games pace themselves with this */
    static mach_timebase_info_data_t tb; if (!tb.denom) mach_timebase_info(&tb);
    uint64_t ns = mach_absolute_time() * tb.numer / tb.denom, per = 1000000000ull / 60;
    usleep((useconds_t)((per - ns % per) / 1000)); return DD_OK;
}
NATIVE(ddimpl, GetAvailableVidMem, 4) { if (a[2]) *(uint32_t *)P(a[2]) = 256u << 20; if (a[3]) *(uint32_t *)P(a[3]) = 256u << 20; return DD_OK; }
NATIVE(ddimpl, GetSurfaceFromDC, 3) { return DDERR_NOTFOUND; }
NATIVE(ddimpl, RestoreAllSurfaces, 1) { return DD_OK; }
NATIVE(ddimpl, TestCooperativeLevel, 1) { return DD_OK; }
NATIVE(ddimpl, GetDeviceIdentifier, 3) { uint8_t *p = P(a[1]); if (!p) return DDERR_INVALIDPARAMS; memset(p, 0, 1064); strcpy((char *)p, "daisy"); strcpy((char *)p + 512, "DAISY DirectDraw"); return DD_OK; }
NATIVE(ddimpl, StartModeTest, 4) { return DDERR_UNSUPPORTED; }
NATIVE(ddimpl, EvaluateMode, 3) { return DDERR_UNSUPPORTED; }

/* ---------------- palettes and clippers ---------------- */
NATIVE(ddpimpl, QueryInterface, 3) { if (a[2]) PUTOBJ(a[2], 0); return DDERR_NOINTERFACE; }
NATIVE(ddpimpl, AddRef, 1) { return (uint32_t)++((ddpal *)IMPL(a[0]))->o.ref; }
NATIVE(ddpimpl, Release, 1) { return dd_release(&((ddpal *)IMPL(a[0]))->o); }
NATIVE(ddpimpl, GetCaps, 2) { if (a[1]) *(uint32_t *)P(a[1]) = ((ddpal *)IMPL(a[0]))->caps | 4; return DD_OK; }
NATIVE(ddpimpl, GetEntries, 5) { ddpal *p = IMPL(a[0]); uint32_t st = a[2], n = a[3]; if (st > 256) return DDERR_INVALIDPARAMS; if (st + n > 256) n = 256 - st; memcpy(P(a[4]), p->raw + 4 * st, 4 * n); return DD_OK; }
NATIVE(ddpimpl, Initialize, 4) { return DD_OK; }
static ddsurf *g_last_primary;
NATIVE(ddpimpl, SetEntries, 5) {
    ddpal *p = IMPL(a[0]); uint32_t st = a[2], n = a[3]; const uint8_t *e = P(a[4]);
    if (st > 256) return DDERR_INVALIDPARAMS; if (st + n > 256) n = 256 - st;
    for (uint32_t i = 0; e && i < n; i++) { memcpy(p->raw + 4 * (st + i), e + 4 * i, 4); p->bgra[st + i] = 0xFF000000u | e[4 * i] << 16 | e[4 * i + 1] << 8 | e[4 * i + 2]; }
    if (g_last_primary && g_last_primary->pal == p) touched(g_last_primary);   /* a palette change is a new picture */
    return DD_OK;
}
NATIVE(ddcimpl, QueryInterface, 3) { if (a[2]) PUTOBJ(a[2], 0); return DDERR_NOINTERFACE; }
NATIVE(ddcimpl, AddRef, 1) { return (uint32_t)++((ddclip *)IMPL(a[0]))->o.ref; }
NATIVE(ddcimpl, Release, 1) { return dd_release(&((ddclip *)IMPL(a[0]))->o); }
NATIVE(ddcimpl, GetClipList, 4) { return DDERR_NOCLIPLIST; }
NATIVE(ddcimpl, GetHWnd, 2) { if (a[1]) *(uint32_t *)P(a[1]) = ((ddclip *)IMPL(a[0]))->hwnd; return DD_OK; }
NATIVE(ddcimpl, Initialize, 3) { return DD_OK; }
NATIVE(ddcimpl, IsClipListChanged, 2) { if (a[1]) *(uint32_t *)P(a[1]) = 0; return DD_OK; }
NATIVE(ddcimpl, SetClipList, 3) { return DD_OK; }
NATIVE(ddcimpl, SetHWnd, 3) { ((ddclip *)IMPL(a[0]))->hwnd = a[2]; return DD_OK; }

/* ---------------- surfaces ---------------- */
#define S(x) ((ddsurf *)IMPL(x))
NATIVE(ddsimpl, QueryInterface, 3) {
    ddsurf *s = S(a[0]); uint32_t d1 = a[1] ? *(uint32_t *)P(a[1]) : 0; int sl = d1 ? s_slot_of(d1) : VER(a[0]);
    if (sl < 0) { TR("surface QueryInterface %08x: no\n", d1); if (a[2]) PUTOBJ(a[2], 0); return DDERR_NOINTERFACE; }
    s->o.ref++; PUTOBJ(a[2], s_ifc(s, sl)); return DD_OK;
}
NATIVE(ddsimpl, AddRef, 1) { return (uint32_t)++S(a[0])->o.ref; }
NATIVE(ddsimpl, Release, 1) {
    ddsurf *s = S(a[0]); uint32_t r = (uint32_t)--s->o.ref;
    if (!r && !s->primary && !(s->caps & 0x4)) {        /* the object stays: wrappers may still point at it */
        for (ddsurf *m = s; m; m = m == s || m->o.ref <= 1 ? m->mip : 0) { if (!m->px) break; d3d7_forget(m); lo_free(m->px_base ? m->px_base : m->px); m->px = m->px_base = 0; }
    }
    return r;
}
NATIVE(ddsimpl, AddAttachedSurface, 2) { ddsurf *s = S(a[0]), *t = S(a[1]); if (t->caps & 0x20000) s->zbuf = t; else if (!s->back) s->back = t; t->o.ref++; return DD_OK; }
NATIVE(ddsimpl, AddOverlayDirtyRect, 2) { return DDERR_UNSUPPORTED; }

typedef struct { int l, t, r, b; } rc;
static int rect_of(const ddsurf *s, uint32_t prc, rc *o) {
    if (prc) { const int32_t *r = P(prc); o->l = r[0]; o->t = r[1]; o->r = r[2]; o->b = r[3]; }
    else { o->l = 0; o->t = 0; o->r = s->w; o->b = s->h; }
    return o->r > o->l && o->b > o->t;
}
/* copy src rectangle sr onto dst rectangle dr (stretched if their sizes differ), skipping colour-keyed pixels */
static void blit(ddsurf *d, rc dr, ddsurf *s, rc sr, int key, uint32_t klo, uint32_t khi, int mx, int my) {
    int dw = dr.r - dr.l, dh = dr.b - dr.t, sw = sr.r - sr.l, sh = sr.b - sr.t;
    if (dw <= 0 || dh <= 0 || sw <= 0 || sh <= 0) return;
    int same = d->bpp == s->bpp && (d->bpp == 8 || (d->rmask == s->rmask && d->gmask == s->gmask && d->bmask == s->bmask));
    uint32_t kb = s->bpp == 32 ? (s->rmask | s->gmask | s->bmask | s->amask) : ~0u; klo &= kb; khi &= kb;   /* the bits that are colour */
    for (int y = 0; y < dh; y++) {
        int ty = dr.t + y; if (ty < 0 || ty >= d->h) continue;
        int sy = sr.t + (my ? (dh - 1 - y) : y) * sh / dh; if (sy < 0 || sy >= s->h) continue;
        if (same && !key && !mx && dw == sw && dr.l >= 0 && dr.r <= d->w && sr.l >= 0 && sr.r <= s->w) {
            int bp = d->bpp / 8; memmove(d->px + ty * d->pitch + dr.l * bp, s->px + sy * s->pitch + sr.l * bp, (size_t)(dw * bp)); continue;
        }
        if (same && key && !mx && dw == sw && d->bpp >= 16 && d->bpp != 24 && dr.l >= 0 && dr.r <= d->w && sr.l >= 0 && sr.r <= s->w) {
            void *to = d->px + ty * d->pitch + dr.l * (d->bpp / 8); const void *from = s->px + sy * s->pitch + sr.l * (s->bpp / 8);
            if (d->bpp == 16) { uint16_t *q = to; const uint16_t *v = from; for (int x = 0; x < dw; x++) if (v[x] < klo || v[x] > khi) q[x] = v[x]; }
            else { uint32_t *q = to; const uint32_t *v = from; for (int x = 0; x < dw; x++) if ((v[x] & kb) < klo || (v[x] & kb) > khi) q[x] = v[x]; }
            continue;
        }
        for (int x = 0; x < dw; x++) {
            int tx = dr.l + x; if (tx < 0 || tx >= d->w) continue;
            int sx = sr.l + (mx ? (dw - 1 - x) : x) * sw / dw; if (sx < 0 || sx >= s->w) continue;
            uint32_t v = get_px(s, sx, sy);
            if (key && (v & kb) >= klo && (v & kb) <= khi) continue;
            put_px(d, tx, ty, same ? v : from_bgra(d, to_bgra(s, v)));
        }
    }
}
static int ops(void) { static int l = -1, n; if (l < 0) l = getenv("DAISY_DD_TRACE") && atoi(getenv("DAISY_DD_TRACE")) > 1; return l && n++ < 4000; }
/* where a blit onto a windowed game's primary lands: the program gives desktop coordinates already */
/* the same Blt by the GPU, when it is only a fill or a copy of the same size */
static int blt_gpu(ddsurf *d, rc dr, ddsurf *s, uint32_t from, uint32_t fl, const uint32_t *fx) {
    if (d->primary) return 0; int w = dr.r - dr.l, h = dr.b - dr.t;
    if (fl & 0x400) return d3d7_blt(d, dr.l, dr.t, w, h, 0, 0, 0, 0, 0, 0, fx ? fx[20] : 0);
    rc sr; if (!s || !s->px || !rect_of(s, from, &sr) || sr.r - sr.l != w || sr.b - sr.t != h || ((fl & 0x800) && fx && (fx[1] & 6))) return 0;
    int key = 0; uint32_t klo = 0, khi = 0;
    if ((fl & 0x10000) && fx) { key = 1; klo = fx[23]; khi = fx[24]; } else if ((fl & 0x8000) && s->has_srckey) { key = 1; klo = s->srckey_lo; khi = s->srckey_hi; }
    return d3d7_blt(d, dr.l, dr.t, w, h, s, sr.l, sr.t, key, klo, khi < klo ? klo : khi, 0);
}
NATIVE(ddsimpl, Blt, 6) {
    ddsurf *d = S(a[0]); if (!d->px) return DDERR_GENERIC;
    if (ops()) { const int32_t *q = P(a[1]), *z = P(a[3]); fprintf(stderr, "ddraw: Blt to %p%s px %p [%d %d %d %d] from %p [%d %d %d %d] flags %#x\n", d, d->primary ? " (primary)" : "", d->px, q ? q[0] : -1, q ? q[1] : -1, q ? q[2] : -1, q ? q[3] : -1, a[2] ? (void *)S(a[2]) : 0, z ? z[0] : -1, z ? z[1] : -1, z ? z[2] : -1, z ? z[3] : -1, a[4]); }
    uint32_t fl = a[4]; const uint32_t *fx = P(a[5]); rc dr;
    d->uniq++;
    if (!rect_of(d, a[1], &dr)) return DD_OK;
    if (d->gpu_mem && blt_gpu(d, dr, a[2] ? S(a[2]) : 0, a[3], fl, fx)) return DD_OK;
    d3d7_page_down(d, 1); if (a[2]) d3d7_page_down(S(a[2]), 0);
    if (d->gpu_mem || (a[2] && S(a[2])->gpu_mem)) d3d7_finish();   /* a texture is copied when drawn with: nothing to wait for */
    ddpage g; if (page_of(d, &g)) dr = (rc){page_edge(g.k, g.x, dr.l), page_edge(g.k, g.y, dr.t), page_edge(g.k, g.x, dr.r), page_edge(g.k, g.y, dr.b)};
    if (fl & 0x400) {                                   /* DDBLT_COLORFILL */
        uint32_t c = fx ? fx[20] : 0;
        int x0 = dr.l < 0 ? 0 : dr.l, y0 = dr.t < 0 ? 0 : dr.t, x1 = dr.r < d->w ? dr.r : d->w, bp = d->bpp / 8; if (x1 <= x0) return DD_OK;
        for (int y = y0; y < dr.b && y < d->h; y++) if (y == y0) for (int x = x0; x < x1; x++) put_px(d, x, y, c); else memcpy(d->px + y * d->pitch + x0 * bp, d->px + y0 * d->pitch + x0 * bp, (size_t)((x1 - x0) * bp));
    } else if (a[2]) {
        ddsurf *s = S(a[2]); rc sr; if (!s->px || !rect_of(s, a[3], &sr)) return DD_OK;
        int key = 0; uint32_t klo = 0, khi = 0;
        if ((fl & 0x10000) && fx) { key = 1; klo = fx[23]; khi = fx[24]; }                 /* KEYSRCOVERRIDE */
        else if ((fl & 0x8000) && s->has_srckey) { key = 1; klo = s->srckey_lo; khi = s->srckey_hi; }   /* KEYSRC */
        if (khi < klo) khi = klo;
        int mx = 0, my = 0; if ((fl & 0x800) && fx) { mx = (fx[1] & 2) != 0; my = (fx[1] & 4) != 0; }   /* DDBLT_DDFX mirror */
        blit(d, dr, s, sr, key, klo, khi, mx, my);
    }
    if (d->primary) touched(d);
    return DD_OK;
}
NATIVE(ddsimpl, BltBatch, 4) { return DDERR_UNSUPPORTED; }
NATIVE(ddsimpl, BltFast, 6) {
    ddsurf *d = S(a[0]), *s = S(a[3]); if (!d->px || !s->px) return DDERR_GENERIC;
    if (d->gpu_mem || s->gpu_mem) d3d7_finish(); d->uniq++;
    if (ops()) fprintf(stderr, "ddraw: BltFast to %p%s at %d,%d from %p flags %#x\n", d, d->primary ? " (primary)" : "", a[1], a[2], s, a[5]);
    rc sr; if (!rect_of(s, a[4], &sr)) return DD_OK;
    rc dr = {(int)a[1], (int)a[2], (int)a[1] + sr.r - sr.l, (int)a[2] + sr.b - sr.t};
    int key = (a[5] & 1) && s->has_srckey;
    blit(d, dr, s, sr, key, s->srckey_lo, s->srckey_hi < s->srckey_lo ? s->srckey_lo : s->srckey_hi, 0, 0);
    if (d->primary) touched(d);
    return DD_OK;
}
NATIVE(ddsimpl, DeleteAttachedSurface, 3) { ddsurf *s = S(a[0]); if (a[2] && s->zbuf == S(a[2])) s->zbuf = 0; return DD_OK; }
NATIVE(ddsimpl, EnumAttachedSurfaces, 3) {
    ddsurf *s = S(a[0]); int sl = VER(a[0]);
    ddsurf *list[3] = {s->back, s->zbuf, s->mip};
    for (int i = 0; i < 3; i++) if (list[i]) {
        uint32_t sz = sl >= 3 ? 124 : 108; uint8_t *ds = lo_alloc(sz, 1); *(uint32_t *)ds = sz; fill_desc(list[i], ds, sl >= 3);
        list[i]->o.ref++; uint32_t args[3] = {s_ifc(list[i], sl), A32(ds), a[1]};
        uint32_t r = (uint32_t)pe2_callback(a[2], args, 3); lo_free(ds); if (!r) break;
    }
    return DD_OK;
}
NATIVE(ddsimpl, EnumOverlayZOrders, 4) { return DD_OK; }
/* the next 60 Hz tick after the last one a program waited for */
static void tick60(void) {
    static uint64_t last; static mach_timebase_info_data_t tb; if (!tb.denom) mach_timebase_info(&tb);
    uint64_t ns = mach_absolute_time() * tb.numer / tb.denom, per = 1000000000ull / 60;
    if (ns < last + per) usleep((useconds_t)((last + per - ns) / 1000)); last = ns < last + per ? last + per : ns;
}
/* frames a second, for scripts/measure.py: every 5 seconds the last 5 go to ~/Library/Logs/DAISY/fps */
static void count_frame(void) {
    static uint64_t from, last, worst; static int n; uint64_t t = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); if (!from) { from = last = t; return; }
    n++; if (t - last > worst) worst = t - last; last = t; if (t - from < 5000000000ull) return;
    char p[1024]; snprintf(p, sizeof p, "%s/Library/Logs/DAISY/fps", getenv("HOME") ?: ""); FILE *f = fopen(p, "w");
    if (f) { fprintf(f, "%.1f frames a second, the longest frame %.0f ms\n", n * 1e9 / (double)(t - from), (double)worst / 1e6); fclose(f); }
    from = t; n = 0; worst = 0;
}
NATIVE(ddsimpl, Flip, 3) {
    count_frame();
    if (ops()) fprintf(stderr, "ddraw: Flip %p override %#x flags %#x\n", S(a[0]), a[1], a[2]);
    ddsurf *f = S(a[0]); if (!f->primary || f->chain_n < 2) { if (f->dd) show(f->dd); return DD_OK; }
    /* the pictures move one step along the chain; the objects stay where the program holds them */
    /* a primary asked for in system memory has no hardware to swap buffers: DirectDraw emulates the flip by copying the
       back buffer to the screen, and the back buffer keeps its picture. EverQuest's login (caps 0xA18) draws each
       screen once and flips on; with swapped buffers it flickered between that screen and an empty one */
    if (f->caps & 0x800) { d3d7_finish(); memcpy(f->chain[0]->px, f->chain[1]->px, (size_t)(f->pitch * f->h)); show(f->dd); if (!(a[2] & 8)) tick60(); return DD_OK; }
    int shown = show_gpu(f->dd, f->chain[1]); if (!shown) { d3d7_page_down(f->chain[1], 0); d3d7_finish(); }
    ddsurf *c0 = f->chain[0]; uint8_t *front = c0->px, *fbase = c0->px_base; void *frt = c0->rt;
    for (int i = 0; i < f->chain_n - 1; i++) { ddsurf *x = f->chain[i], *y = f->chain[i + 1]; x->px = y->px; x->px_base = y->px_base; x->rt = y->rt; }
    ddsurf *cn = f->chain[f->chain_n - 1]; cn->px = front; cn->px_base = fbase; cn->rt = frt;
    if (!shown) show(f->dd); if (!(a[2] & 8)) tick60();   /* unless DDFLIP_NOVSYNC */
    return DD_OK;
}
NATIVE(ddsimpl, GetAttachedSurface, 3) {
    ddsurf *s = S(a[0]); uint32_t want = a[1] ? *(uint32_t *)P(a[1]) : 0;
    ddsurf *t = (want & 0x400000) ? s->mip : (want & 0x20000) ? s->zbuf : (want & (0x4 | 0x10 | 0x8)) ? s->back : s->back ? s->back : s->zbuf;
    if (!t) { if (a[2]) PUTOBJ(a[2], 0); return DDERR_NOTFOUND; }
    t->o.ref++; PUTOBJ(a[2], s_ifc(t, VER(a[0]))); return DD_OK;
}
NATIVE(ddsimpl, GetBltStatus, 2) { return DD_OK; }
NATIVE(ddsimpl, GetCaps, 2) { uint32_t *c = P(a[1]); if (!c) return DDERR_INVALIDPARAMS; c[0] = S(a[0])->caps; if (VER(a[0]) >= 3) c[1] = c[2] = c[3] = 0; return DD_OK; }
NATIVE(ddsimpl, GetClipper, 2) { ddsurf *s = S(a[0]); if (!s->clip) return DDERR_NOCLIPPERATTACHED; s->clip->o.ref++; PUTOBJ(a[1], ifc(&s->clip->o, vt_c, 0)); return DD_OK; }
NATIVE(ddsimpl, GetColorKey, 3) {
    ddsurf *s = S(a[0]); uint32_t *k = P(a[2]); if (!k) return DDERR_INVALIDPARAMS;
    if ((a[1] & 8) && s->has_srckey) { k[0] = s->srckey_lo; k[1] = s->srckey_hi; return DD_OK; }
    if ((a[1] & 2) && s->has_dstkey) { k[0] = s->dstkey_lo; k[1] = s->dstkey_hi; return DD_OK; }
    return 0x88760215u;   /* DDERR_NOCOLORKEY */
}
/* GDI on a surface (text, mostly): a 32-bit memory device context over a copy of the pixels, copied back at
   ReleaseDC. Where the window layer has no real drawing (the classic game runtime) the text is simply not drawn. */
NATIVE(ddsimpl, GetDC, 2) {
    ddsurf *s = S(a[0]); if (!s->px || !a[1]) return DDERR_INVALIDPARAMS;
    d3d7_page_down(s, 0); if (s->gpu_mem) d3d7_finish(); if (s->dc) { PUTOBJ(a[1], s->dc); return DD_OK; }
    static pe2_fn cdc, dib, sel; if (!cdc) { cdc = pe2_native_fn("gdi32.dll", "CreateCompatibleDC"); dib = pe2_native_fn("gdi32.dll", "CreateDIBSection"); sel = pe2_native_fn("gdi32.dll", "SelectObject"); }
    if (!cdc || !dib || !sel) return DDERR_CANTCREATEDC;
    uint32_t z = 0; uint32_t dc = (uint32_t)cdc(&z); if (!dc) return DDERR_CANTCREATEDC;
#ifdef PE2_GUI32
    int over = s->bpp == 32 && s->rmask == 0xFF0000 && s->gmask == 0xFF00 && s->bmask == 0xFF && !s->amask;   /* GDI's own format: it draws on the surface itself */
#else
    int over = 0;
#endif
    uint32_t *bi = lo_alloc(40 + 16, 1); bi[0] = 40; bi[1] = over ? 1 : (uint32_t)s->w; bi[2] = over ? -1u : (uint32_t)-s->h; ((uint16_t *)bi)[6] = 1; ((uint16_t *)bi)[7] = 32;
    uint32_t *pbits = lo_alloc(4, 1); uint32_t da[6] = {dc, A32(bi), 0, A32(pbits), 0, 0};
    uint32_t bmp = (uint32_t)dib(da); uint8_t *bits = P(*pbits); lo_free(pbits); lo_free(bi);
    if (!bmp || !bits) return DDERR_CANTCREATEDC;
#ifdef PE2_GUI32
    void w64_bitmap_over(void *h, uint8_t *px, int w, int hh, int stride); if (over) w64_bitmap_over(P(bmp), s->px, s->w, s->h, s->pitch);
#endif
    uint32_t sa[2] = {dc, bmp}; sel(sa); s->dc = dc; s->dcbmp = bmp; s->dcbits = over ? 0 : bits;
    if (!over) for (int y = 0; y < s->h; y++) for (int x = 0; x < s->w; x++) ((uint32_t *)bits)[y * s->w + x] = to_bgra(s, get_px(s, x, y)) & 0xFFFFFF;
    PUTOBJ(a[1], dc); return DD_OK;
}
NATIVE(ddsimpl, ReleaseDC, 2) {
    ddsurf *s = S(a[0]); if (!s->dc) return DD_OK;
    if (s->dcbits) for (int y = 0; y < s->h; y++) for (int x = 0; x < s->w; x++) {
        uint32_t c = ((uint32_t *)s->dcbits)[y * s->w + x] | 0xFF000000u;
        if (c != (to_bgra(s, get_px(s, x, y)) | 0xFF000000u)) put_px(s, x, y, from_bgra(s, c));   /* only what GDI changed */
    }
    static pe2_fn ddc, dob; if (!ddc) { ddc = pe2_native_fn("gdi32.dll", "DeleteDC"); dob = pe2_native_fn("gdi32.dll", "DeleteObject"); }
    if (ddc) { uint32_t x = s->dc; ddc(&x); } if (dob) { uint32_t x = s->dcbmp; dob(&x); }
    s->dc = 0; s->dcbmp = 0; s->dcbits = 0; s->uniq++;
    if (s->primary) touched(s);
    return DD_OK;
}
NATIVE(ddsimpl, GetFlipStatus, 2) { return DD_OK; }
NATIVE(ddsimpl, GetOverlayPosition, 3) { return DDERR_UNSUPPORTED; }
NATIVE(ddsimpl, GetPalette, 2) { ddsurf *s = S(a[0]); if (!s->pal) return DDERR_NOPALETTEATTACHED; s->pal->o.ref++; PUTOBJ(a[1], ifc(&s->pal->o, vt_p, 0)); return DD_OK; }
NATIVE(ddsimpl, GetPixelFormat, 2) { if (!a[1]) return DDERR_INVALIDPARAMS; fill_pf(S(a[0]), P(a[1])); return DD_OK; }
NATIVE(ddsimpl, GetSurfaceDesc, 2) { if (!a[1]) return DDERR_INVALIDPARAMS; fill_desc(S(a[0]), P(a[1]), VER(a[0]) >= 3); return DD_OK; }
NATIVE(ddsimpl, Initialize, 3) { return DD_OK; }
NATIVE(ddsimpl, IsLost, 1) { return DD_OK; }
NATIVE(ddsimpl, Lock, 5) {
    ddsurf *s = S(a[0]); uint8_t *ds = P(a[2]); if (!ds || !s->px) return DDERR_INVALIDPARAMS;
    d3d7_page_down(s, 0); if (s->gpu_mem) d3d7_finish();
    if (ops()) fprintf(stderr, "ddraw: Lock %p%s flags %#x\n", s, s->primary ? " (primary)" : "", a[3]);
    fill_desc(s, ds, VER(a[0]) >= 3); ((uint32_t *)ds)[1] |= 0x800;   /* LPSURFACE */
    rc r; uint8_t *p = s->px;
    if (a[1] && rect_of(s, a[1], &r)) p += r.t * s->pitch + r.l * (s->bpp / 8);
    ((uint32_t *)ds)[9] = A32(p);
    return DD_OK;
}
NATIVE(ddsimpl, Restore, 1) { return DD_OK; }
NATIVE(ddsimpl, SetClipper, 2) { ddsurf *s = S(a[0]); s->clip = a[1] ? IMPL(a[1]) : 0; return DD_OK; }
NATIVE(ddsimpl, SetColorKey, 3) {
    ddsurf *s = S(a[0]); const uint32_t *k = P(a[2]);
    if (a[1] & 8) { s->has_srckey = k != 0; if (k) { s->srckey_lo = k[0]; s->srckey_hi = k[1] < k[0] ? k[0] : k[1]; } }
    if (a[1] & 2) { s->has_dstkey = k != 0; if (k) { s->dstkey_lo = k[0]; s->dstkey_hi = k[1]; } }
    return DD_OK;
}
NATIVE(ddsimpl, SetOverlayPosition, 3) { return DDERR_UNSUPPORTED; }
NATIVE(ddsimpl, SetPalette, 2) {
    ddsurf *s = S(a[0]); s->pal = a[1] ? IMPL(a[1]) : 0;
    if (s->primary) { g_last_primary = s; for (int i = 1; i < s->chain_n; i++) s->chain[i]->pal = s->pal; touched(s); }
    return DD_OK;
}
NATIVE(ddsimpl, Unlock, 2) { ddsurf *s = S(a[0]); s->uniq++; if (s->primary) touched(s); return DD_OK; }
NATIVE(ddsimpl, UpdateOverlay, 6) { return DDERR_UNSUPPORTED; }
NATIVE(ddsimpl, UpdateOverlayDisplay, 2) { return DDERR_UNSUPPORTED; }
NATIVE(ddsimpl, UpdateOverlayZOrder, 3) { return DDERR_UNSUPPORTED; }
NATIVE(ddsimpl, GetDDInterface, 2) { ddsurf *s = S(a[0]); if (!s->dd) return DDERR_GENERIC; s->dd->o.ref++; PUTOBJ(a[1], dd_ifc(s->dd, VER(a[0]) == 4 ? 3 : VER(a[0]) == 3 ? 2 : 0)); return DD_OK; }
NATIVE(ddsimpl, PageLock, 2) { return DD_OK; }
NATIVE(ddsimpl, PageUnlock, 2) { return DD_OK; }
NATIVE(ddsimpl, SetSurfaceDesc, 3) { return DDERR_UNSUPPORTED; }
NATIVE(ddsimpl, SetPrivateData, 5) { return DD_OK; }
NATIVE(ddsimpl, GetPrivateData, 4) { return DDERR_NOTFOUND; }
NATIVE(ddsimpl, FreePrivateData, 2) { return DD_OK; }
NATIVE(ddsimpl, GetUniquenessValue, 2) { if (a[1]) *(uint32_t *)P(a[1]) = S(a[0])->uniq; return DD_OK; }
NATIVE(ddsimpl, ChangeUniquenessValue, 1) { S(a[0])->uniq++; return DD_OK; }
NATIVE(ddsimpl, SetPriority, 2) { return DD_OK; }
NATIVE(ddsimpl, GetPriority, 2) { if (a[1]) *(uint32_t *)P(a[1]) = 0; return DD_OK; }
NATIVE(ddsimpl, SetLOD, 2) { return DD_OK; }
NATIVE(ddsimpl, GetLOD, 2) { if (a[1]) *(uint32_t *)P(a[1]) = 0; return DD_OK; }
