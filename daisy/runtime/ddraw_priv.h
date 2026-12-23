/* DirectDraw objects shared by runtime/ddraw.m (surfaces, 2D) and runtime/d3d7.m (Direct3D 7 drawing on them). */
#pragma once
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <IOSurface/IOSurface.h>
#include "pe2.h"
#include <pthread.h>
#include <math.h>

typedef struct ddobj { int ref; uint32_t ifc[5]; } ddobj;   /* the wrapper handed out for each interface version */
typedef struct ddpal { ddobj o; uint32_t bgra[256]; uint8_t raw[256 * 4]; uint32_t caps; } ddpal;
typedef struct ddclip { ddobj o; uint32_t hwnd; } ddclip;
struct dddev;
typedef struct ddsurf {
    ddobj o; struct dddev *dd;
    int w, h, bpp, pitch; uint32_t caps, caps2; uint8_t *px;
    uint32_t rmask, gmask, bmask, amask;
    int has_srckey, has_dstkey; uint32_t srckey_lo, srckey_hi, dstkey_lo, dstkey_hi;
    ddpal *pal; ddclip *clip;
    struct ddsurf *back;          /* the flip chain (the primary's first back buffer), or an attached z-buffer */
    struct ddsurf *zbuf;
    struct ddsurf *mip; int mips; /* the next smaller level, and how many levels there are from here on */
    int primary, chain_n; struct ddsurf **chain;   /* the primary owns its chain: [0] = front */
    uint32_t dc, dcbmp; uint8_t *dcbits;            /* GetDC */
    uint32_t uniq;
    int zbits;                    /* a z-buffer's depth */
    /* drawing (d3d7.m) */
    int gpu_mem; uint8_t *px_base;   /* pixels on a page of their own, which the GPU draws into directly */
    void *rt;                     /* id<MTLTexture> over px: moves with px when the chain flips */
    void *tex; uint32_t tex_uniq; /* id<MTLTexture> copied from this texture's levels, and the state it was made from */
    void *depth; int depth_w, depth_h;   /* a z-buffer's id<MTLTexture> */
} ddsurf;
typedef struct dddev {
    ddobj o; uint32_t hwnd, coop; int mw, mh, mbpp, mode_set;
    ddsurf *primary;
    /* showing frames */
    CALayer *ly; NSView *view; IOSurfaceRef ring[3]; void *ringtex[3]; int rw, rh, rcur;   /* ringtex: id<MTLTexture> over a ring surface (d3d7.m) */
    uint64_t last_show; int dirty;
    dispatch_source_t timer; pthread_mutex_t mu;
} dddev;

static inline void *IMPL(uint32_t obj) { uint64_t p; memcpy(&p, (uint32_t *)P(obj) + CO_RES, 8); return (void *)(uintptr_t)p; }
static inline int VER(uint32_t obj) { return (int)((uint32_t *)P(obj))[CO_KIND]; }
static inline uint32_t ifc(ddobj *o, uint32_t vt, int slot) {
    if (!o->ifc[slot]) { uint32_t *w = com_new(vt, 32); uint64_t p = (uint64_t)(uintptr_t)o; memcpy(w + CO_RES, &p, 8); w[CO_KIND] = (uint32_t)slot; o->ifc[slot] = A32(w); }
    return o->ifc[slot];
}

/* EverQuest's stone page (runtime/eqclient.c): 640x480 pixels in the middle of a larger screen, shown as large as fits. A place
   p on the back buffer s is shown at p * k + x, p * k + y. 0: no page, everything is where the program puts it. The page
   starts at px, py on the back buffer. Its 2D parts are kept in a picture of their own (d3d7.m) */
typedef struct { double k, x, y; int px, py; } ddpage;
#define PAGE_W 640
#define PAGE_H 480
int pe2_eq_page(int w, int h, double *k, double *x, double *y);
static inline int page_of(const ddsurf *s, ddpage *g) {
    if (!(s->caps & 0x4) || !pe2_eq_page(s->w, s->h, &g->k, &g->x, &g->y)) return 0;
    g->px = (int)lround(((s->w - PAGE_W * g->k) / 2 - g->x) / g->k); g->py = (int)lround(((s->h - PAGE_H * g->k) / 2 - g->y) / g->k); return 1;
}
/* the first pixel of the screen whose middle is at or after an edge, as the GPU fills triangles. Each edge by itself, so
   neighbours still meet */
static inline int page_edge(double k, double o, int v) { return (int)ceil(v * k + o - .5); }

/* ddraw.m */
uint32_t dd_surface7(ddsurf *s);                      /* its IDirectDrawSurface7, no reference added */
uint32_t dd_device7(dddev *d);                        /* its IDirectDraw7, no reference added */
uint32_t dd_px_to_bgra(const ddsurf *s, uint32_t v);  /* a pixel as 0xAARRGGBB, alpha kept */

/* d3d7.m */
uint32_t d3d7_interface(dddev *d);                    /* IDirect3D7, a reference added */
void     d3d7_finish(void);                           /* wait for all drawing: before the CPU touches a target's pixels */
int      d3d7_copy(ddsurf *s, IOSurfaceRef to, void **tex);   /* have the GPU draw a target into a picture for the screen, as the last thing in a frame; 0: it cannot */
void     d3d7_submit(void (^done)(void));            /* the frame is complete: hand it to the GPU without waiting; done: when it is drawn */
int      d3d7_blt(ddsurf *d, int x, int y, int w, int h, ddsurf *s, int sx, int sy, int key, uint32_t klo, uint32_t khi, uint32_t color);   /* a 2D copy or fill (s = 0) in the GPU's turn; 0: finish, and do it here */
void     d3d7_page_down(ddsurf *s, int move);         /* the page's 2D parts onto the back buffer itself, for whoever uses its pixels; move: and off the page */
void     d3d7_forget(ddsurf *s);                      /* a surface's pixels are going away */
