/* Direct3D 7 for 32-bit programs, drawn by Metal.

   A 3D target is an ordinary DirectDraw surface (runtime/ddraw.m) whose pixels the GPU draws into where they are: on
   Apple silicon a texture can lie over plain memory, so Lock, Blt, GetDC and Flip need no copies, only a wait for the
   drawing to end (d3d7_finish). Textures are copied to the GPU when their pixels have changed.

   Here: vertices the program has transformed and lit itself (D3DFVF_XYZRHW), two texture stages with D3D7's combiner,
   alpha test, blending, depth, and fog from the specular alpha, which is where a program with its own transform puts
   it. Vertices that need Direct3D's own transform and lighting are not drawn; the log says so. */
#include "ddraw_priv.h"
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define D3D_OK 0
#define D3DERR_INVALID 0x80070057u
#define E_NOINTERFACE_ 0x80004002u
static int trace(void) { static int t = -1; if (t < 0) t = getenv("DAISY_DD_TRACE") != 0; return t; }
#define TR(...) do { if (trace()) fprintf(stderr, "d3d7: " __VA_ARGS__); } while (0)
#define ONCE(...) do { static int o; if (!o) { o = 1; fprintf(stderr, "d3d7: " __VA_ARGS__); } } while (0)

/* ---------------- tables ---------------- */
static const char *D_M[] = {"QueryInterface", "AddRef", "Release", "EnumDevices", "CreateDevice", "CreateVertexBuffer", "EnumZBufferFormats", "EvictManagedTextures"};
static const char *V_M[] = {"QueryInterface", "AddRef", "Release", "GetCaps", "EnumTextureFormats", "BeginScene", "EndScene", "GetDirect3D",
    "SetRenderTarget", "GetRenderTarget", "Clear", "SetTransform", "GetTransform", "SetViewport", "MultiplyTransform", "GetViewport",
    "SetMaterial", "GetMaterial", "SetLight", "GetLight", "SetRenderState", "GetRenderState", "BeginStateBlock", "EndStateBlock", "PreLoad",
    "DrawPrimitive", "DrawIndexedPrimitive", "SetClipStatus", "GetClipStatus", "DrawPrimitiveStrided", "DrawIndexedPrimitiveStrided",
    "DrawPrimitiveVB", "DrawIndexedPrimitiveVB", "ComputeSphereVisibility", "GetTexture", "SetTexture", "GetTextureStageState",
    "SetTextureStageState", "ValidateDevice", "ApplyStateBlock", "CaptureStateBlock", "DeleteStateBlock", "CreateStateBlock", "Load",
    "LightEnable", "GetLightEnable", "SetClipPlane", "GetClipPlane", "GetInfo"};
static const char *B_M[] = {"QueryInterface", "AddRef", "Release", "Lock", "Unlock", "ProcessVertices", "GetVertexBufferDesc", "Optimize", "ProcessVerticesStrided"};
static uint32_t vt_d, vt_v, vt_b;
static void tables(void) { if (vt_d) return; vt_d = com_vtable("d3d7impl", D_M, 8); vt_v = com_vtable("d3dv7impl", V_M, 49); vt_b = com_vtable("d3db7impl", B_M, 9); }

/* ---------------- objects ---------------- */
typedef struct { ddobj o; dddev *dd; } d3d;
typedef struct { uint32_t rs[160], ts[8][32]; } state;
typedef struct { ddobj o; uint32_t fvf, count, caps, stride; uint8_t *data; } vbuf;
typedef struct d3dev {
    ddobj o; dddev *dd; d3d *parent; ddsurf *rt; uint8_t guid[16];
    state s; ddsurf *tex[8]; uint32_t vp[6]; float xf[32][16]; uint32_t mat[17]; uint32_t clipstatus[5]; float planes[6][4];
    state *blocks[256]; int recording;
} d3dev;

/* ---------------- Metal ---------------- */
static id<MTLDevice> g_mtl; static id<MTLCommandQueue> g_q; static id<MTLLibrary> g_lib;
static id<MTLCommandBuffer> g_cb; static id<MTLRenderCommandEncoder> g_enc; static ddsurf *g_enc_rt, *g_enc_z;
static id<MTLBuffer> g_ring; static uint32_t g_ring_at;   /* the one of g_rings in use, and how full */
static id<MTLTexture> g_white;
/* what draw() looks up each time: pipelines, depth states and samplers by a number that names their settings. A program uses
   few of each, so a short list is quicker than a dictionary */
typedef struct { uint64_t k; id o; } kept;
typedef struct { kept *v; int n, room; } keep;
static id kept_get(const keep *t, uint64_t k) { for (int i = 0; i < t->n; i++) if (t->v[i].k == k) return t->v[i].o; return nil; }
static void kept_put(keep *t, uint64_t k, id o) { if (t->n == t->room) { t->room = t->room ? t->room * 2 : 16; t->v = realloc(t->v, (size_t)t->room * sizeof *t->v); } t->v[t->n++] = (kept){k, o}; }
static keep g_pipes, g_depths, g_samplers;
/* vertices and indices of the frame being recorded. When one buffer is full the next is used, so a big frame does not wait for
   the GPU in its middle; only when all are full (RINGS * 32 MB in one frame) is it sent and waited for */
#define RING (32u << 20)
#define RINGS 8
static id<MTLBuffer> g_rings[2][RINGS]; static int g_ring_n;   /* two sets: the GPU may still read the last frame's */
static int g_set; static id<MTLCommandBuffer> g_prev;          /* the set in use; the last frame, while the GPU may be at it */

typedef struct { float x, y, z, rhw; uint32_t diffuse, specular; float u, v; } vtx;   /* the layout of FVF 0x1c4 */
typedef struct { float size[2]; float afunc, aref; float fog[4]; float tfactor[4]; int32_t op[2][6]; int32_t coord[2], fogon, specon; float bias[2]; int32_t flat_, has[2], pad; float page[4]; } uni;   /* page: scale, x, y (ddpage) */

static NSString *const SRC = @"#include <metal_stdlib>\nusing namespace metal;\n"
"struct U { float2 size; float afunc, aref; float4 fog; float4 tfactor; int op[2][6]; int coord[2]; int fogon, specon; float bias[2]; int flat_; int has[2]; int pad; float page[4]; };\n"
"struct V { packed_float4 p; uchar4 d, s; packed_float2 t; };\n"
"struct O { float4 p [[position]]; float4 d; float4 s; float2 t; float ps [[point_size]]; };\n"
"vertex O vs(uint i [[vertex_id]], const device V *v [[buffer(0)]], constant U &u [[buffer(1)]]) {\n"
"  O o; float4 p = v[i].p; float w = (p.w > 1e-12 && isfinite(p.w)) ? 1.0 / p.w : 1.0;\n"
"  p.x = p.x * u.page[0] + u.page[1]; p.y = p.y * u.page[0] + u.page[2];\n"
"  float2 n = float2(p.x / u.size.x * 2.0 - 1.0, 1.0 - p.y / u.size.y * 2.0);\n"
"  o.p = float4(n * w, clamp(p.z, 0.0, 1.0) * w, w); o.d = float4(v[i].d).zyxw / 255.0; o.s = float4(v[i].s).zyxw / 255.0; o.t = v[i].t; o.ps = max(1.0, u.page[0]); return o; }\n"
"static float4 arg(int a, float4 cur, float4 tex, float4 dif, float4 spc, float4 tf) {\n"
"  float4 r; switch (a & 15) { case 0: r = dif; break; case 1: r = cur; break; case 2: r = tex; break; case 3: r = tf; break; default: r = spc; }\n"
"  if (a & 16) r = 1.0 - r; if (a & 32) r = r.aaaa; return r; }\n"
"static float4 comb(int op, float4 a, float4 b, float4 cur, float4 tex, float4 dif, float4 tf) {\n"
"  switch (op) { case 2: return a; case 3: return b; case 4: return a * b; case 5: return saturate(a * b * 2.0); case 6: return saturate(a * b * 4.0);\n"
"    case 7: return saturate(a + b); case 8: return saturate(a + b - 0.5); case 9: return saturate((a + b - 0.5) * 2.0); case 10: return saturate(a - b);\n"
"    case 11: return saturate(a + b - a * b); case 12: return mix(b, a, dif.a); case 13: return mix(b, a, tex.a); case 14: return mix(b, a, tf.a);\n"
"    case 15: return saturate(a + b * (1.0 - tex.a)); case 16: return mix(b, a, cur.a); case 18: return saturate(a + a.a * b); case 19: return saturate(a * b + a.a);\n"
"    case 20: return saturate(a + (1.0 - a.a) * b); case 21: return saturate((1.0 - a) * b + a.a); case 24: return float4(saturate(4.0 * dot(a.rgb - 0.5, b.rgb - 0.5))); default: return cur; } }\n"
"fragment float4 fs(O i [[stage_in]], constant U &u [[buffer(1)]], texture2d<float> t0 [[texture(0)]], texture2d<float> t1 [[texture(1)]], sampler s0 [[sampler(0)]], sampler s1 [[sampler(1)]]) {\n"
"  float4 cur = i.d, tx[2]; tx[0] = t0.sample(s0, i.t, bias(u.bias[0])); tx[1] = t1.sample(s1, i.t, bias(u.bias[1]));\n"
"  for (int k = 0; k < 2; k++) { constant int *o = u.op[k]; if (o[0] == 1) break; float4 t = tx[k];\n"
"    float4 c = comb(o[0], arg(o[1], cur, t, i.d, i.s, u.tfactor), arg(o[2], cur, t, i.d, i.s, u.tfactor), cur, t, i.d, u.tfactor);\n"
"    float a = o[3] == 1 ? cur.a : comb(o[3], arg(o[4], cur, t, i.d, i.s, u.tfactor), arg(o[5], cur, t, i.d, i.s, u.tfactor), cur, t, i.d, u.tfactor).a;\n"
"    cur = float4(c.rgb, a); }\n"
"  if (u.specon) cur.rgb = saturate(cur.rgb + i.s.rgb);\n"
"  float a = round(cur.a * 255.0); bool ok = true; switch (int(u.afunc)) { case 1: ok = false; break; case 2: ok = a < u.aref; break; case 3: ok = a == u.aref; break;\n"
"    case 4: ok = a <= u.aref; break; case 5: ok = a > u.aref; break; case 6: ok = a != u.aref; break; case 7: ok = a >= u.aref; break; }\n"
"  if (!ok) discard_fragment(); if (u.fogon) cur.rgb = mix(u.fog.rgb, cur.rgb, i.s.a); return cur; }\n"
"fragment float4 fc(constant float4 &c [[buffer(1)]]) { return c; }\n"
"struct C { float4 p [[position]]; };\n"
"vertex C vc(uint i [[vertex_id]], constant float &z [[buffer(0)]]) { C o; o.p = float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, z, 1.0); return o; }\n"
"struct B { int2 at; uint row, bits, key, kb, klo, khi, fill, color; };\n"      /* a 2D copy: the source's own pixel values, nothing in between */
"fragment float4 fb(C i [[stage_in]], const device uint *p [[buffer(0)]], constant B &b [[buffer(1)]]) {\n"
"  int2 q = int2(i.p.xy) - b.at; uint n = uint(q.y) * b.row + uint(q.x), v = b.color; if (!b.fill) v = b.bits == 16 ? uint(((const device ushort *)p)[n]) : p[n];\n"
"  if (b.key && (v & b.kb) >= b.klo && (v & b.kb) <= b.khi) discard_fragment();\n"
"  if (b.bits == 16) return float4(float(v >> 11 & 31) / 31.0, float(v >> 5 & 63) / 63.0, float(v & 31) / 31.0, 1.0);\n"
"  return float4(float(v >> 16 & 255), float(v >> 8 & 255), float(v & 255), float(v >> 24)) / 255.0; }\n"
/* a part of the stone page, enlarged. The scale is seldom whole: a pixel of the page keeps its hard edges and is mixed with the
   next one only in the screen's pixels that lie over both. Where nothing was drawn on the page it is see-through */
"struct G { int2 at; uint row; int w, h; float k, x, y; };\n"
"fragment float4 fg(C i [[stage_in]], const device uint *p [[buffer(0)]], constant G &b [[buffer(1)]]) {\n"
"  float2 f = (i.p.xy - float2(b.x, b.y)) / b.k - float2(b.at) - 0.5, lo = floor(f), t = saturate((f - lo - 0.5) * b.k + 0.5); float4 sum = float4(0.0);\n"
"  for (int j = 0; j < 4; j++) { int2 o = int2(j & 1, j >> 1), q = clamp(int2(lo) + o, int2(0), int2(b.w - 1, b.h - 1)); float w = (o.x ? t.x : 1.0 - t.x) * (o.y ? t.y : 1.0 - t.y);\n"
"    uint v = p[uint(q.y) * b.row + uint(q.x)]; if (v >> 24) sum += w * float4(float3(float(v >> 16 & 255), float(v >> 8 & 255), float(v & 255)) / 255.0, 1.0); }\n"
"  if (sum.a <= 0.0) discard_fragment(); return sum.a > 0.999 ? float4(sum.rgb, 1.0) : sum; }\n"
"fragment float4 fz(C i [[stage_in]], texture2d<float> t [[texture(0)]], constant float4 &z [[buffer(1)]]) { constexpr sampler l(filter::linear), n(filter::nearest);\n"
"  float2 at = i.p.xy / z.xy; return float4((z.z > 0.0 ? t.sample(n, at) : t.sample(l, at)).rgb, 1.0); }\n"
"fragment float4 fp(C i [[stage_in]], texture2d<float> t [[texture(0)]]) { return float4(t.read(uint2(i.p.xy)).rgb, 1.0); }\n";

static int gpu(void) {
    if (g_mtl) return g_lib != nil;
    g_mtl = MTLCreateSystemDefaultDevice(); if (!g_mtl) { fprintf(stderr, "d3d7: this Mac has no Metal device\n"); return 0; }
    g_q = [g_mtl newCommandQueue]; NSError *e = nil; g_lib = [g_mtl newLibraryWithSource:SRC options:nil error:&e];
    if (!g_lib) { fprintf(stderr, "d3d7: shaders did not build: %s\n", e.localizedDescription.UTF8String); return 0; }
    g_ring = g_rings[0][0] = [g_mtl newBufferWithLength:RING options:MTLResourceStorageModeShared];
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1 height:1 mipmapped:NO];
    g_white = [g_mtl newTextureWithDescriptor:td]; uint32_t w = 0xFFFFFFFF; [g_white replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&w bytesPerRow:4];
    return 1;
}
static void draw_held(void);
static void end_pass(void) { if (g_enc) { draw_held(); [g_enc endEncoding]; [g_enc release]; g_enc = nil; g_enc_rt = g_enc_z = 0; } }
static void wait_for(id<MTLCommandBuffer> *b) {
    if (!*b) return;
    [*b waitUntilCompleted]; if ((*b).status == MTLCommandBufferStatusError) ONCE("the GPU refused a frame: %s\n", (*b).error.localizedDescription.UTF8String);
    [*b release]; *b = nil;
}
static void ring_start(int set) { g_set = set; g_ring_at = 0; g_ring_n = 0; g_ring = g_rings[set][0]; }
void d3d7_finish(void) {
    if (g_cb) { end_pass(); [g_cb commit]; }
    wait_for(&g_prev); if (g_cb) { wait_for(&g_cb); ring_start(g_set); }
}
/* The frame is complete: the GPU gets it, and the program goes on with the next one meanwhile. done runs when the GPU has
   drawn it. One frame may be under way at a time: this waits for the one before. */
void d3d7_submit(void (^done)(void)) {
    if (!g_cb) { d3d7_finish(); done(); return; }
    end_pass(); [g_cb addCompletedHandler:^(id<MTLCommandBuffer> b) { (void)b; done(); }]; [g_cb commit];
    wait_for(&g_prev); g_prev = g_cb; g_cb = nil;
    if (!g_rings[!g_set][0]) g_rings[!g_set][0] = [g_mtl newBufferWithLength:RING options:MTLResourceStorageModeShared];
    if (g_rings[!g_set][0]) ring_start(!g_set); else wait_for(&g_prev), ring_start(g_set);
}
static void page_forget(const ddsurf *s);
void d3d7_forget(ddsurf *s) {
    page_forget(s);
    if (s->rt || s->depth) d3d7_finish();
    [(id)s->rt release]; [(id)s->tex release]; [(id)s->depth release]; s->rt = s->tex = s->depth = 0; s->tex_uniq = 0;
}
/* room for n more bytes in one buffer (n <= RING), before a draw takes them */
static void ring_room(uint32_t n) {
    if (((g_ring_at + 255) & ~255u) + n <= RING) return;
    if (g_ring_n + 1 < RINGS && (g_rings[g_set][g_ring_n + 1] || (g_rings[g_set][g_ring_n + 1] = [g_mtl newBufferWithLength:RING options:MTLResourceStorageModeShared]))) { g_ring = g_rings[g_set][++g_ring_n]; g_ring_at = 0; return; }
    d3d7_finish();
}
static uint32_t ring_take(uint32_t n) { uint32_t at = (g_ring_at + 255) & ~255u; if (at + n > RING) return ~0u; g_ring_at = at + n; return at; }

/* the surface's own memory, seen as a texture to draw into */
static id<MTLTexture> target_of(ddsurf *s) {
    if (s->rt) return (id<MTLTexture>)s->rt;
    if (!s->gpu_mem || !s->px) return nil;
    NSUInteger len = ((NSUInteger)(s->pitch * s->h) + 0x3fff) & ~(NSUInteger)0x3fff;
    id<MTLBuffer> b = [g_mtl newBufferWithBytesNoCopy:s->px length:len options:MTLResourceStorageModeShared deallocator:nil];
    if (!b) { ONCE("no buffer over a target's memory\n"); return nil; }
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:s->bpp == 16 ? MTLPixelFormatB5G6R5Unorm : MTLPixelFormatBGRA8Unorm width:(NSUInteger)s->w height:(NSUInteger)s->h mipmapped:NO];
    td.storageMode = MTLStorageModeShared; td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> t = [b newTextureWithDescriptor:td offset:0 bytesPerRow:(NSUInteger)s->pitch]; [b release];
    if (!t) ONCE("no texture over a target's memory\n");
    s->rt = t; return t;
}
static void page_quad(id<MTLRenderCommandEncoder> e, id<MTLRenderPipelineState> ps, uint32_t at, int l, int t, int r, int b, double k, double x, double y, int tw, int th);
static uint32_t page_take(int l, int t, int r, int b); static id<MTLRenderPipelineState> page_pipe(MTLPixelFormat pf, int z); static int page_up(ddsurf *s, ddpage *g);
/* The finished back buffer into the picture for the screen. With a stone page up that picture may be larger: the 3D view in it is
   enlarged as the window would do it, and the page itself drawn over it at the picture's own pixels */
int d3d7_copy(ddsurf *s, IOSurfaceRef to, void **tex) {
    static id<MTLRenderPipelineState> p[2]; if (!s->gpu_mem || !s->px || !gpu()) return 0; id<MTLTexture> from = target_of(s); if (!from) return 0;
    int tw = (int)IOSurfaceGetWidth(to), th = (int)IOSurfaceGetHeight(to), big = tw != s->w || th != s->h; ddpage g; int page = page_up(s, &g); uint32_t at = 0; id<MTLRenderPipelineState> pp = nil;
    @autoreleasepool {
        if (!p[big]) { MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor new] autorelease]; pd.vertexFunction = [[g_lib newFunctionWithName:@"vc"] autorelease]; pd.fragmentFunction = [[g_lib newFunctionWithName:big ? @"fz" : @"fp"] autorelease];
            pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm; p[big] = [g_mtl newRenderPipelineStateWithDescriptor:pd error:nil]; if (!p[big]) return 0; }
        if (!*tex) { MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:(NSUInteger)tw height:(NSUInteger)th mipmapped:NO];
            td.storageMode = MTLStorageModeShared; td.usage = MTLTextureUsageRenderTarget; *tex = [g_mtl newTextureWithDescriptor:td iosurface:to plane:0]; if (!*tex) { ONCE("no texture over the screen's picture\n"); return 0; } }
        if (page) { pp = page_pipe(MTLPixelFormatBGRA8Unorm, 0); at = page_take(0, 0, PAGE_W, PAGE_H); if (!pp || at == ~0u) return 0; }
        end_pass(); if (!g_cb) g_cb = [[g_q commandBuffer] retain];
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor]; rp.colorAttachments[0].texture = (id<MTLTexture>)*tex; rp.colorAttachments[0].loadAction = MTLLoadActionDontCare; rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> e = [g_cb renderCommandEncoderWithDescriptor:rp]; float z = 0; double up = (double)tw / s->w; float size[4] = {(float)tw, (float)th, up >= 3 || up - floor(up + .01) < .02 ? 1 : 0, 0};
        [e setRenderPipelineState:p[big]]; [e setVertexBytes:&z length:4 atIndex:0]; [e setFragmentBytes:size length:16 atIndex:1]; [e setFragmentTexture:from atIndex:0]; [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        if (page) { double k = g.k * up; page_quad(e, pp, at, 0, 0, PAGE_W, PAGE_H, k, (tw - PAGE_W * k) / 2, (th - PAGE_H * k) / 2, tw, th); }
        [e endEncoding];
    }
    return 1;
}
static id<MTLTexture> depth_of(ddsurf *z, int w, int h, int *fresh) {
    if (z->depth && z->depth_w == w && z->depth_h == h) return (id<MTLTexture>)z->depth;
    [(id)z->depth release];
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float width:(NSUInteger)w height:(NSUInteger)h mipmapped:NO];
    td.storageMode = MTLStorageModePrivate; td.usage = MTLTextureUsageRenderTarget;
    id<MTLTexture> t = [g_mtl newTextureWithDescriptor:td]; z->depth = t; z->depth_w = w; z->depth_h = h; *fresh = 1; return t;
}
static int begin_on(ddsurf *s) {
    if (!s || !gpu()) return 0;
    if (g_enc && g_enc_rt == s && g_enc_z == s->zbuf) return 1;
    end_pass(); id<MTLTexture> t = target_of(s); if (!t) return 0;
    @autoreleasepool {
        if (!g_cb) g_cb = [[g_q commandBuffer] retain];
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor]; int fresh = 0;
        rp.colorAttachments[0].texture = t; rp.colorAttachments[0].loadAction = MTLLoadActionLoad; rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        if (s->zbuf) { rp.depthAttachment.texture = depth_of(s->zbuf, s->w, s->h, &fresh); rp.depthAttachment.loadAction = fresh ? MTLLoadActionClear : MTLLoadActionLoad; rp.depthAttachment.clearDepth = 1; rp.depthAttachment.storeAction = MTLStoreActionStore; }
        g_enc = [[g_cb renderCommandEncoderWithDescriptor:rp] retain]; g_enc_rt = s; g_enc_z = s->zbuf;
    }
    return g_enc != nil;
}
static int begin(d3dev *d) { return begin_on(d->rt); }
static MTLBlendFactor blend(uint32_t b) {
    static const MTLBlendFactor f[] = {MTLBlendFactorOne, MTLBlendFactorZero, MTLBlendFactorOne, MTLBlendFactorSourceColor, MTLBlendFactorOneMinusSourceColor, MTLBlendFactorSourceAlpha,
        MTLBlendFactorOneMinusSourceAlpha, MTLBlendFactorDestinationAlpha, MTLBlendFactorOneMinusDestinationAlpha, MTLBlendFactorDestinationColor, MTLBlendFactorOneMinusDestinationColor, MTLBlendFactorSourceAlphaSaturated};
    return b < 12 ? f[b] : MTLBlendFactorOne;
}
/* kind 0: the program's drawing; 1: a clear; 2: a 2D copy; 3: a part of the stone page */
static id<MTLRenderPipelineState> pipeline(int kind, MTLPixelFormat pf, int z, int on, uint32_t sb, uint32_t db, int color) {
    if (sb == 12) { sb = 5; db = 6; } else if (sb == 13) { sb = 6; db = 5; }   /* BOTHSRCALPHA, BOTHINVSRCALPHA */
    uint64_t k = (uint64_t)pf << 32 | (uint64_t)((kind == 1) | z << 1 | on << 2 | color << 3 | (kind == 2) << 4 | (kind == 3) << 5) << 16 | (on ? sb << 8 | db : 0);
    id<MTLRenderPipelineState> p = kept_get(&g_pipes, k); if (p) return p;
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor new] autorelease];
    pd.vertexFunction = [[g_lib newFunctionWithName:kind ? @"vc" : @"vs"] autorelease]; pd.fragmentFunction = [[g_lib newFunctionWithName:kind == 3 ? @"fg" : kind == 2 ? @"fb" : kind ? @"fc" : @"fs"] autorelease];
    MTLRenderPipelineColorAttachmentDescriptor *c = pd.colorAttachments[0]; c.pixelFormat = pf; c.writeMask = color ? MTLColorWriteMaskAll : MTLColorWriteMaskNone;
    if (on) { c.blendingEnabled = YES; c.sourceRGBBlendFactor = c.sourceAlphaBlendFactor = blend(sb); c.destinationRGBBlendFactor = c.destinationAlphaBlendFactor = blend(db); }
    if (z) pd.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
    NSError *e = nil; p = [g_mtl newRenderPipelineStateWithDescriptor:pd error:&e];
    if (!p) { ONCE("pipeline: %s\n", e.localizedDescription.UTF8String); return nil; }
    kept_put(&g_pipes, k, p); return p;
}
static id<MTLDepthStencilState> depth_state(uint32_t func, int write) {
    if (func < 1 || func > 8) func = 8;
    uint64_t k = func << 1 | (uint32_t)(write != 0); id<MTLDepthStencilState> s = kept_get(&g_depths, k); if (s) return s;
    MTLDepthStencilDescriptor *dd = [[MTLDepthStencilDescriptor new] autorelease]; dd.depthCompareFunction = (MTLCompareFunction)(func - 1); dd.depthWriteEnabled = write != 0;
    s = [g_mtl newDepthStencilStateWithDescriptor:dd]; kept_put(&g_depths, k, s); return s;
}
static id<MTLSamplerState> sampler(const uint32_t *t) {
    uint32_t u = t[13], v = t[14], mag = t[16], mn = t[17], mip = t[18];
    uint64_t k = u | v << 4 | mag << 8 | mn << 12 | mip << 16; id<MTLSamplerState> s = kept_get(&g_samplers, k); if (s) return s;
    MTLSamplerDescriptor *d = [[MTLSamplerDescriptor new] autorelease];
    #define AD(x) ((x) == 2 ? MTLSamplerAddressModeMirrorRepeat : (x) == 3 ? MTLSamplerAddressModeClampToEdge : (x) == 4 ? MTLSamplerAddressModeClampToZero : MTLSamplerAddressModeRepeat)
    d.sAddressMode = AD(u); d.tAddressMode = AD(v); d.magFilter = mag >= 2 ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest; d.minFilter = mn >= 2 ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
    d.mipFilter = mip == 2 ? MTLSamplerMipFilterNearest : mip >= 3 ? MTLSamplerMipFilterLinear : MTLSamplerMipFilterNotMipmapped;
    s = [g_mtl newSamplerStateWithDescriptor:d]; kept_put(&g_samplers, k, s); return s;
}
static uint32_t uniq_of(const ddsurf *s) { uint32_t u = 1; for (; s; s = s->mip) u = u * 31 + s->uniq; return u ? u : 1; }
static id<MTLTexture> texture_of(ddsurf *s) {
    if (!s || !s->px) return g_white;
    uint32_t u = uniq_of(s); if (s->pal) u = u * 31 + s->pal->bgra[1] + s->pal->bgra[255];
    if (s->tex && s->tex_uniq == u) return (id<MTLTexture>)s->tex;
    if (s->gpu_mem) wait_for(&g_prev);   /* its pixels are read here: the last frame has to be in them */
    int n = 0; for (ddsurf *m = s; m && m->px; m = m->mip) n++;
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:(NSUInteger)s->w height:(NSUInteger)s->h mipmapped:NO];
    td.mipmapLevelCount = (NSUInteger)n; td.storageMode = MTLStorageModeShared;
    id<MTLTexture> t = [g_mtl newTextureWithDescriptor:td]; if (!t) return g_white;   /* a new one: a frame in flight may still draw with the old */
    uint32_t *tmp = malloc((size_t)(s->w * s->h) * 4); int l = 0;
    for (ddsurf *m = s; m && m->px && l < n; m = m->mip, l++) {
        for (int y = 0; y < m->h; y++) { const uint8_t *r = m->px + y * m->pitch; uint32_t *o = tmp + y * m->w;
            if (m->bpp == 16) for (int x = 0; x < m->w; x++) o[x] = dd_px_to_bgra(m, ((const uint16_t *)r)[x]);
            else if (m->bpp == 32) { if (m->amask == 0xFF000000u && m->rmask == 0xFF0000) memcpy(o, r, (size_t)m->w * 4); else for (int x = 0; x < m->w; x++) o[x] = dd_px_to_bgra(m, ((const uint32_t *)r)[x]); }
            else for (int x = 0; x < m->w; x++) o[x] = dd_px_to_bgra(m, m->bpp == 24 ? (uint32_t)(r[3 * x] | r[3 * x + 1] << 8 | r[3 * x + 2] << 16) : r[x]); }
        uint32_t kb = m->bpp == 32 ? (m->rmask | m->gmask | m->bmask | m->amask) : ~0u; if (s->has_srckey) for (int y = 0; y < m->h; y++) for (int x = 0; x < m->w; x++) { uint32_t v = m->bpp == 16 ? ((uint16_t *)(m->px + y * m->pitch))[x] : m->bpp == 32 ? ((uint32_t *)(m->px + y * m->pitch))[x] : m->px[y * m->pitch + x];
            if (m->bpp == 32) v &= kb; if (v >= (s->srckey_lo & kb) && v <= (s->srckey_hi & kb)) tmp[y * m->w + x] &= 0xFFFFFF; }
        [t replaceRegion:MTLRegionMake2D(0, 0, (NSUInteger)m->w, (NSUInteger)m->h) mipmapLevel:(NSUInteger)l withBytes:tmp bytesPerRow:(NSUInteger)m->w * 4];
    }
    free(tmp); [(id)s->tex release]; s->tex = t; s->tex_uniq = u; return t;
}
static void bgra(uint32_t c, float *o) { o[0] = ((c >> 16) & 255) / 255.f; o[1] = ((c >> 8) & 255) / 255.f; o[2] = (c & 255) / 255.f; o[3] = (c >> 24) / 255.f; }
static float asf(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }
static int scissor_of(d3dev *d, int x0, int y0, int x1, int y1, MTLScissorRect *r) {
    int vx = (int)d->vp[0], vy = (int)d->vp[1], vw = (int)d->vp[2], vh = (int)d->vp[3];
    if (vw > 0 && vh > 0) { if (x0 < vx) x0 = vx; if (y0 < vy) y0 = vy; if (x1 > vx + vw) x1 = vx + vw; if (y1 > vy + vh) y1 = vy + vh; }
    ddpage g; if (page_of(d->rt, &g)) { x0 = page_edge(g.k, g.x, x0); y0 = page_edge(g.k, g.y, y0); x1 = page_edge(g.k, g.x, x1); y1 = page_edge(g.k, g.y, y1); }
    if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0; if (x1 > d->rt->w) x1 = d->rt->w; if (y1 > d->rt->h) y1 = d->rt->h;
    if (x1 <= x0 || y1 <= y0) return 0;
    *r = (MTLScissorRect){(NSUInteger)x0, (NSUInteger)y0, (NSUInteger)(x1 - x0), (NSUInteger)(y1 - y0)}; return 1;
}
static int scissor(d3dev *d, int x0, int y0, int x1, int y1) { MTLScissorRect r; if (!scissor_of(d, x0, y0, x1, y1, &r)) return 0; [g_enc setScissorRect:r]; return 1; }

/* ---------------- the stone page ---------------- */
/* The 2D parts of the page, at its own 640x480 pixels, 0xFFrrggbb; 0 where the 3D view shows. The client draws much of its text
   again and again over itself. Enlarged one by one, the soft edges of the letters added up until the strokes were a half too
   heavy (seen on 23 December 2026). Here a letter drawn twice is the same letter, and the whole page is enlarged once, when
   the frame is complete. What the 3D view is drawn over leaves the page, and is under it on the back buffer. */
typedef struct { const uint8_t *px; int on, w, h, l, t, r, b; uint32_t p[PAGE_H][PAGE_W]; } pagepic;   /* l t r b: known to be empty (the 3D view) */
/* one for each buffer of the flip chain, found by its pixels: the client takes its pointer away where it was two pictures ago */
static pagepic g_pages[4], *g_pg = g_pages;
static int page_up(ddsurf *s, ddpage *g) {   /* does s have one now? It is g_pg then */
    for (int i = 0; i < 4; i++) if (g_pages[i].on && g_pages[i].px == s->px) { g_pg = &g_pages[i]; if (page_of(s, g) && s->w == g_pg->w && s->h == g_pg->h) return 1; g_pg->on = 0; }
    return 0;
}
static void page_forget(const ddsurf *s) { for (int i = 0; i < 4; i++) if (g_pages[i].px == s->px) g_pages[i].on = 0; }
static void page_new(ddsurf *s) {
    static int next; int i = 0; while (i < 4 && g_pages[i].on) i++; if (i == 4) i = next++ & 3;
    g_pg = &g_pages[i]; memset(g_pg, 0, sizeof *g_pg); g_pg->px = s->px; g_pg->on = 1; g_pg->w = s->w; g_pg->h = s->h;
}
static id<MTLRenderPipelineState> page_pipe(MTLPixelFormat pf, int z) { return pipeline(3, pf, z, 1, 2, 6, 1); }
static uint32_t page_take(int l, int t, int r, int b) {
    uint32_t n = (uint32_t)((r - l) * (b - t)) * 4; ring_room(n); uint32_t at = ring_take(n); if (at == ~0u) return at;
    for (int y = t; y < b; y++) memcpy((uint8_t *)g_ring.contents + at + (size_t)(y - t) * (size_t)(r - l) * 4, g_pg->p[y] + l, (size_t)(r - l) * 4); return at;
}
static void page_quad(id<MTLRenderCommandEncoder> e, id<MTLRenderPipelineState> ps, uint32_t at, int l, int t, int r, int b, double k, double x, double y, int tw, int th) {
    int x0 = page_edge(k, x, l), y0 = page_edge(k, y, t), x1 = page_edge(k, x, r), y1 = page_edge(k, y, b); if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0; if (x1 > tw) x1 = tw; if (y1 > th) y1 = th; if (x1 <= x0 || y1 <= y0) return;
    struct { int32_t at[2]; uint32_t row; int32_t w, h; float k, x, y; } u = {{l, t}, (uint32_t)(r - l), r - l, b - t, (float)k, (float)x, (float)y}; float z = 0;
    [e setRenderPipelineState:ps]; [e setCullMode:MTLCullModeNone]; [e setTriangleFillMode:MTLTriangleFillModeFill]; [e setScissorRect:(MTLScissorRect){(NSUInteger)x0, (NSUInteger)y0, (NSUInteger)(x1 - x0), (NSUInteger)(y1 - y0)}];
    [e setVertexBytes:&z length:4 atIndex:0]; [e setFragmentBuffer:g_ring offset:at atIndex:0]; [e setFragmentBytes:&u length:sizeof u atIndex:1]; [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
}
/* a part of the page onto the back buffer, in the GPU's turn */
static void page_onto(ddsurf *d, const ddpage *g, int l, int t, int r, int b) {
    @autoreleasepool {
        uint32_t at = page_take(l, t, r, b); if (at == ~0u || !begin_on(d)) return; draw_held();
        id<MTLRenderPipelineState> ps = page_pipe(((id<MTLTexture>)d->rt).pixelFormat, d->zbuf != 0); if (!ps) return; if (d->zbuf) [g_enc setDepthStencilState:depth_state(8, 0)];
        page_quad(g_enc, ps, at, l, t, r, b, g->k, (d->w - PAGE_W * g->k) / 2, (d->h - PAGE_H * g->k) / 2, d->w, d->h);
    }
}
/* 3D is about to be drawn on this part of the back buffer: it goes over the page. all: every pixel of the part is painted */
static void page_under(ddsurf *d, ddpage *g, int l, int t, int r, int b, int all) {
    if (!page_up(d, g)) return; l -= g->px; r -= g->px; t -= g->py; b -= g->py;
    if (l < 0) l = 0; if (t < 0) t = 0; if (r > PAGE_W) r = PAGE_W; if (b > PAGE_H) b = PAGE_H; if (r <= l || b <= t) return;
    if (l >= g_pg->l && t >= g_pg->t && r <= g_pg->r && b <= g_pg->b) return;
    int any = 0; for (int y = t; y < b && !any; y++) for (int x = l; x < r; x++) if (g_pg->p[y][x]) { any = 1; break; }
    if (any) { if (!all) page_onto(d, g, l, t, r, b); for (int y = t; y < b; y++) memset(g_pg->p[y] + l, 0, (size_t)(r - l) * 4); }
    g_pg->l = l; g_pg->t = t; g_pg->r = r; g_pg->b = b;
}
void d3d7_page_down(ddsurf *s, int move) {
    ddpage g; if (!s->gpu_mem || !s->px || !gpu() || !page_up(s, &g)) return;
    if (move) page_under(s, &g, g.px, g.py, g.px + PAGE_W, g.py + PAGE_H, 0); else page_onto(s, &g, 0, 0, PAGE_W, PAGE_H);
}
static uint32_t opaque(const ddsurf *d, uint32_t v) {
    if (d->bpp == 32) return v | 0xFF000000u; uint32_t r = v >> 11 & 31, g = v >> 5 & 63, b = v & 31; return 0xFF000000u | (r * 255 + 15) / 31 << 16 | (g * 255 + 31) / 63 << 8 | (b * 255 + 15) / 31;
}
/* a 2D copy or fill (d3d7_blt), x, y on the back buffer, all of it inside both surfaces */
static int page_put(ddsurf *d, ddpage *g, int x, int y, int w, int h, ddsurf *s, int sx, int sy, int key, uint32_t klo, uint32_t khi, uint32_t color) {
    if (!page_up(d, g)) page_new(d);
    int l = x - g->px, t = y - g->py, r = l + w, b = t + h;
    if (!s && (l < 0 || t < 0 || r > PAGE_W || b > PAGE_H)) @autoreleasepool {   /* a fill of more than the page: beside it too */
        if (!begin_on(d)) return 0; draw_held(); id<MTLRenderPipelineState> ps = pipeline(1, ((id<MTLTexture>)d->rt).pixelFormat, d->zbuf != 0, 0, 0, 0, 1); if (!ps) return 0;
        int x0 = page_edge(g->k, g->x, x), y0 = page_edge(g->k, g->y, y), x1 = page_edge(g->k, g->x, x + w), y1 = page_edge(g->k, g->y, y + h); if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0; if (x1 > d->w) x1 = d->w; if (y1 > d->h) y1 = d->h;
        float z = 0, c[4]; bgra(opaque(d, color), c); [g_enc setRenderPipelineState:ps]; if (d->zbuf) [g_enc setDepthStencilState:depth_state(8, 0)]; [g_enc setCullMode:MTLCullModeNone]; [g_enc setTriangleFillMode:MTLTriangleFillModeFill];
        [g_enc setVertexBytes:&z length:4 atIndex:0]; [g_enc setFragmentBytes:c length:16 atIndex:1]; if (x1 > x0 && y1 > y0) { [g_enc setScissorRect:(MTLScissorRect){(NSUInteger)x0, (NSUInteger)y0, (NSUInteger)(x1 - x0), (NSUInteger)(y1 - y0)}]; [g_enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3]; }
    }
    if (l < 0) { sx -= l; l = 0; } if (t < 0) { sy -= t; t = 0; } if (r > PAGE_W) r = PAGE_W; if (b > PAGE_H) b = PAGE_H; if (r <= l || b <= t) return 1;
    if (l < g_pg->r && r > g_pg->l && t < g_pg->b && b > g_pg->t) g_pg->l = g_pg->t = g_pg->r = g_pg->b = 0;
    uint32_t kb = s && s->bpp == 32 ? s->rmask | s->gmask | s->bmask | s->amask : ~0u, fill = opaque(d, color); klo &= kb; khi &= kb;
    for (int j = t; j < b; j++) { uint32_t *o = g_pg->p[j] + l; int n = r - l;
        if (!s) for (int i = 0; i < n; i++) o[i] = fill;
        else if (s->bpp == 32) { const uint32_t *v = (const uint32_t *)(s->px + (sy + j - t) * s->pitch) + sx; for (int i = 0; i < n; i++) if (!key || (v[i] & kb) < klo || (v[i] & kb) > khi) o[i] = v[i] | 0xFF000000u; }
        else { const uint16_t *v = (const uint16_t *)(s->px + (sy + j - t) * s->pitch) + sx; for (int i = 0; i < n; i++) if (!key || v[i] < klo || v[i] > khi) o[i] = opaque(d, v[i]); } }
    return 1;
}

/* ---------------- drawing ---------------- */
static uint32_t fvf_stride(uint32_t f) {
    static const uint8_t pos[8] = {0, 12, 16, 16, 20, 24, 28, 32}; uint32_t n = pos[(f >> 1) & 7];
    if (f & 0x10) n += 12; if (f & 0x20) n += 4; if (f & 0x40) n += 4; if (f & 0x80) n += 4;
    static const uint8_t tc[4] = {8, 12, 16, 4}; for (uint32_t i = 0; i < ((f >> 8) & 15); i++) n += tc[(f >> (16 + 2 * i)) & 3];
    return n;
}
static void convert(vtx *o, const uint8_t *v, uint32_t fvf, uint32_t stride, uint32_t n) {
    if (fvf == 0x1c4) { memcpy(o, v, (size_t)n * 32); return; }
    for (uint32_t i = 0; i < n; i++, v += stride, o++) {
        const uint8_t *p = v; memcpy(o, p, 16); p += 16; if (fvf & 0x10) p += 12; if (fvf & 0x20) p += 4;
        o->diffuse = 0xFFFFFFFF; o->specular = 0xFF000000; o->u = o->v = 0;
        if (fvf & 0x40) { memcpy(&o->diffuse, p, 4); p += 4; } if (fvf & 0x80) { memcpy(&o->specular, p, 4); p += 4; }
        if ((fvf >> 8) & 15) memcpy(&o->u, p, 8);
    }
}
/* The vertices a triangle list uses, numbered in the order it first uses them. The 2001 client draws one texture's triangles at
   a time out of one array shared by all of them (up to 40000 vertices), so from the lowest index to the highest is mostly other
   textures' vertices, copied again for each: in a crowd that was over 32 MB a frame. How many; slot[] has the new numbers. */
static uint16_t g_slot[65536], g_used[65536];
static uint32_t used_vertices(const uint16_t *idx, uint32_t ni, uint32_t hi) {
    static uint32_t seen[65536], now; uint32_t n = 0; if (!++now) { memset(seen, 0, sizeof seen); now = 1; }
    for (uint32_t i = 0; i < ni; i++) { uint32_t x = idx[i] > hi ? hi : idx[i]; if (seen[x] != now) { seen[x] = now; g_slot[x] = (uint16_t)n; g_used[n++] = (uint16_t)x; } }
    return n;
}
/* One draw, ready for the GPU. Pipelines, depth states, samplers and buffers are kept for good; a held draw keeps its textures. */
typedef struct { id<MTLRenderPipelineState> ps; id<MTLDepthStencilState> ds; id<MTLBuffer> vb; id<MTLTexture> tex[2]; id<MTLSamplerState> ss[2];
    MTLScissorRect sc; MTLCullMode cull; MTLTriangleFillMode fill; MTLPrimitiveType prim; uint32_t va, ia, in, cnt; uni u; } cmd;
static void encode(const cmd *c) {
    [g_enc setScissorRect:c->sc]; [g_enc setRenderPipelineState:c->ps]; if (c->ds) [g_enc setDepthStencilState:c->ds];
    [g_enc setFrontFacingWinding:MTLWindingClockwise]; [g_enc setCullMode:c->cull]; [g_enc setTriangleFillMode:c->fill];
    [g_enc setVertexBuffer:c->vb offset:c->va atIndex:0]; [g_enc setVertexBytes:&c->u length:sizeof c->u atIndex:1]; [g_enc setFragmentBytes:&c->u length:sizeof c->u atIndex:1];
    for (NSUInteger k = 0; k < 2; k++) { [g_enc setFragmentTexture:c->tex[k] atIndex:k]; [g_enc setFragmentSamplerState:c->ss[k] atIndex:k]; }
    if (c->in) [g_enc drawIndexedPrimitives:c->prim indexCount:c->in indexType:MTLIndexTypeUInt16 indexBuffer:c->vb indexBufferOffset:c->ia];
    else [g_enc drawPrimitives:c->prim vertexStart:0 vertexCount:c->cnt];
}
/* The 2001 engine keeps see-through polygons (glass, spells) until all solid ones are drawn, as they leave no depth behind:
   what is drawn after them paints over them. Its list holds 10000. When a scene has more, the engine draws the full list at
   once (10046165), in the middle of the solid ones, and glass and spells vanish behind walls drawn later, or not, from one frame
   to the next. So what such an early call draws is held here, and drawn when the scene's own turn for them comes, before the
   rest of the list. Nothing changes in a scene that never fills the list. */
static cmd *g_held; static uint32_t g_nheld, g_held_room; static int g_hold;
static void draw_held(void) {
    uint32_t n = g_nheld; g_nheld = 0;
    for (uint32_t i = 0; i < n; i++) { encode(g_held + i); for (int k = 0; k < 2; k++) [g_held[i].tex[k] release]; }
}
static void hold(const cmd *c) {
    if (g_nheld == g_held_room) { g_held_room = g_held_room ? g_held_room * 2 : 256; g_held = realloc(g_held, g_held_room * sizeof *g_held); }
    g_held[g_nheld++] = *c; for (int k = 0; k < 2; k++) [c->tex[k] retain];
}
/* 10046165 starts and ends with a SetRenderState of its own. ret: where that call returns to; who: where 10046165 does (both
   from the engine's start) */
static void see_through(uint32_t ret, uint32_t who) {
    if (ret == 0x466c6) { g_hold = 0; return; }
    if (ret != 0x4640d) return;
    g_hold = who == 0x45e81 || who == 0x48178 || who == 0x481a4 || who == 0x48687 || who == 0x486b3;   /* the five that found the list full */
    if (g_hold) ONCE("more see-through polygons in a scene than the engine's list holds: drawn after the solid ones\n"); else draw_held();
}
static uint32_t engine(void) {   /* where eqgfx_dx7.dll of 2001 is, or 0 */
    static uint32_t at = 1; if (at != 1) return at; at = pe2_module_by_name("eqgfx_dx7.dll"); if (!at) return 0;
    uint32_t pe = *(uint32_t *)P(at + 0x3c); if (pe >= 0x1000 || *(uint32_t *)P(at + pe + 8) != 0x3b6211f3u) at = 0; return at;
}
static uint32_t draw(d3dev *d, uint32_t prim, uint32_t fvf, const uint8_t *v, uint32_t nv, const uint16_t *idx, uint32_t ni) {
    if (!v || !nv || prim < 1 || prim > 6) return D3D_OK;
    if ((fvf & 0xE) != 4) { ONCE("vertices that need Direct3D's transform (FVF %#x) are not drawn\n", fvf); return D3D_OK; }
    if (idx && !ni) return D3D_OK;
    ddpage g; int page = page_of(d->rt, &g);
    if (page) {   /* the view it is drawn in; when that is everything, what the vertices reach */
        int l = (int)d->vp[0], t = (int)d->vp[1], r = l + (int)d->vp[2], b = t + (int)d->vp[3];
        if (l <= g.px && t <= g.py && r >= g.px + PAGE_W && b >= g.py + PAGE_H) { float e[4] = {1e9f, 1e9f, -1e9f, -1e9f}; uint32_t st = fvf_stride(fvf); for (uint32_t i = 0; i < nv; i++) { float q[2]; memcpy(q, v + (size_t)i * st, 8); e[0] = fminf(e[0], q[0]); e[1] = fminf(e[1], q[1]); e[2] = fmaxf(e[2], q[0]); e[3] = fmaxf(e[3], q[1]); }
            l = (int)floorf(fmaxf(e[0], (float)l)); t = (int)floorf(fmaxf(e[1], (float)t)); r = (int)ceilf(fminf(e[2], (float)r)); b = (int)ceilf(fminf(e[3], (float)b)); }
        page_under(d->rt, &g, l, t, r, b, 0);
    }
    @autoreleasepool {
        uint32_t stride = fvf_stride(fvf), lo = 0, hi = nv - 1;
        if (idx) { lo = 0xFFFF; hi = 0; for (uint32_t i = 0; i < ni; i++) { if (idx[i] < lo) lo = idx[i]; if (idx[i] > hi) hi = idx[i]; } if (hi >= nv) { ONCE("an index past the vertices: %u of %u\n", hi, nv); hi = nv - 1; if (lo > hi) return D3D_OK; } }
        int pack = idx && prim == 4 && hi - lo >= ni / 4;   /* fewer than that: nearly all are used */
        uint32_t cnt = pack ? used_vertices(idx, ni, hi) : hi - lo + 1, n = idx ? ni : cnt, fan = prim == 6 ? (n < 3 ? 0 : (n - 2) * 3) : 0;
        if (prim == 6 && !fan) return D3D_OK;
        uint32_t need = cnt * 32 + (fan ? fan : ni) * 2 + 1024; if (need > RING) { ONCE("a draw of %u vertices is too big\n", cnt); return D3D_OK; }
        ring_room(need);
        if (!begin(d)) return 0x80004005u;
        uint32_t va = ring_take(cnt * 32); vtx *vo = (vtx *)((uint8_t *)g_ring.contents + va);
        if (!pack) convert(vo, v + (size_t)lo * stride, fvf, stride, cnt);
        else if (fvf == 0x1c4) for (uint32_t i = 0; i < cnt; i++) memcpy(vo + i, v + (size_t)g_used[i] * 32, 32);
        else for (uint32_t i = 0; i < cnt; i++) convert(vo + i, v + (size_t)g_used[i] * stride, fvf, stride, 1);
        uint32_t ia = 0, in = 0;
        if (idx || fan) {
            in = fan ? fan : ni; ia = ring_take(in * 2); uint16_t *q = (uint16_t *)((uint8_t *)g_ring.contents + ia);
            #define IX(i) (uint16_t)((idx ? (idx[i] > hi ? hi : idx[i]) : (i)) - (idx ? lo : 0))
            if (fan) for (uint32_t i = 0; i + 2 < n; i++) { *q++ = IX(0); *q++ = IX(i + 1); *q++ = IX(i + 2); }
            else if (pack) for (uint32_t i = 0; i < ni; i++) q[i] = g_slot[idx[i] > hi ? hi : idx[i]];
            else for (uint32_t i = 0; i < ni; i++) q[i] = IX(i);
        }
        const uint32_t *rs = d->s.rs; uni u; memset(&u, 0, sizeof u);
        /* Direct3D 7 puts the middle of a pixel on a whole number, so half a pixel is added. Not on a page shown larger: there the
           engine's edges, which are whole numbers, have to meet the edges of the pictures around them */
        u.page[0] = page ? (float)g.k : 1.f; u.page[1] = page ? (float)g.x : .5f; u.page[2] = page ? (float)g.y : .5f;
        u.size[0] = (float)d->rt->w; u.size[1] = (float)d->rt->h; u.afunc = rs[15] ? (float)rs[25] : 8.f; u.aref = (float)(rs[24] & 255);
        bgra(rs[34], u.fog); bgra(rs[60], u.tfactor); u.fogon = rs[28] != 0 && (fvf & 0x80); u.specon = rs[29] != 0;
        for (int k = 0; k < 2; k++) { const uint32_t *t = d->s.ts[k]; for (int j = 0; j < 6; j++) u.op[k][j] = (int32_t)t[1 + j]; u.bias[k] = asf(t[19]); }
        int zon = d->rt->zbuf && rs[7];
        id<MTLRenderPipelineState> ps = pipeline(0, ((id<MTLTexture>)d->rt->rt).pixelFormat, d->rt->zbuf != 0, rs[27] != 0, rs[19], rs[20], 1); if (!ps) return 0x80004005u;
        cmd c = {.ps = ps, .ds = d->rt->zbuf ? depth_state(zon ? rs[23] : 8, zon && rs[14]) : nil, .vb = g_ring, .va = va, .ia = ia, .in = in, .cnt = cnt, .u = u};
        if (!scissor_of(d, 0, 0, d->rt->w, d->rt->h, &c.sc)) return D3D_OK;
        c.cull = rs[22] == 3 ? MTLCullModeBack : rs[22] == 2 ? MTLCullModeFront : MTLCullModeNone; c.fill = rs[8] == 2 ? MTLTriangleFillModeLines : MTLTriangleFillModeFill;
        for (int k = 0; k < 2; k++) { c.tex[k] = texture_of(d->tex[k]); c.ss[k] = sampler(d->s.ts[k]); }
        static const MTLPrimitiveType pt[] = {0, MTLPrimitiveTypePoint, MTLPrimitiveTypeLine, MTLPrimitiveTypeLineStrip, MTLPrimitiveTypeTriangle, MTLPrimitiveTypeTriangleStrip, MTLPrimitiveTypeTriangle};
        c.prim = pt[prim]; if (g_hold) hold(&c); else encode(&c);
        d->rt->uniq++;
    }
    return D3D_OK;
}

/* DirectDraw's copy or fill onto a surface the GPU is drawing on, done by the GPU in its turn: the client copies the parts of its
   interface over each finished 3D picture, and waiting for that picture first cost up to 15% of a frame. Same size only, both
   with the same pixels; x, y: where on d, sx, sy: where on s (0 for a fill with color). 0: the processor has to do it. */
int d3d7_blt(ddsurf *d, int x, int y, int w, int h, ddsurf *s, int sx, int sy, int key, uint32_t klo, uint32_t khi, uint32_t color) {
    ddpage g; int page = page_of(d, &g) && gpu();
    if ((!page && !(g_cb || g_prev)) || !d->gpu_mem || !d->px || (d->bpp != 16 && d->bpp != 32)) return 0;
    if (d->bpp == 16 ? d->rmask != 0xF800 || d->gmask != 0x7E0 || d->bmask != 0x1F : d->rmask != 0xFF0000 || d->gmask != 0xFF00 || d->bmask != 0xFF) return 0;
    if (s && (s->gpu_mem || !s->px || s->bpp != d->bpp || s->rmask != d->rmask || s->gmask != d->gmask || s->bmask != d->bmask)) return 0;
    int l = 0, t = 0, r = w, b = h;            /* what lies outside either surface is left out */
    if (x < 0) l = -x; if (y < 0) t = -y; if (s && sx + l < 0) l = -sx; if (s && sy + t < 0) t = -sy;
    if (r > d->w - x) r = d->w - x; if (b > d->h - y) b = d->h - y; if (s && r > s->w - sx) r = s->w - sx; if (s && b > s->h - sy) b = s->h - sy;
    if (r <= l || b <= t) return 1;
    x += l; y += t; sx += l; sy += t; w = r - l; h = b - t; if (page) return page_put(d, &g, x, y, w, h, s, sx, sy, key, klo, khi, color);
    uint32_t bp = (uint32_t)d->bpp / 8, row = (uint32_t)w * bp + 3 & ~3u, len = s ? row * (uint32_t)h : 4; if (len > RING) return 0;
    @autoreleasepool {
        ring_room(len + 256); if (!begin_on(d)) return 0; draw_held(); uint32_t at = ring_take(len); if (at == ~0u) return 0;
        id<MTLRenderPipelineState> ps = pipeline(2, ((id<MTLTexture>)d->rt).pixelFormat, d->zbuf != 0, 0, 0, 0, 1); if (!ps) return 0;
        if (s) for (int i = 0; i < h; i++) memcpy((uint8_t *)g_ring.contents + at + (size_t)i * row, s->px + (sy + i) * s->pitch + sx * (int)bp, (size_t)w * bp);
        uint32_t kb = s && s->bpp == 32 ? s->rmask | s->gmask | s->bmask | s->amask : ~0u;
        struct { int32_t at[2]; uint32_t row, bits, key, kb, klo, khi, fill, color; } u = {{x, y}, row / bp, (uint32_t)d->bpp, key != 0, kb, klo & kb, khi & kb, !s, color}; float z = 0;
        [g_enc setRenderPipelineState:ps]; if (d->zbuf) [g_enc setDepthStencilState:depth_state(8, 0)]; [g_enc setCullMode:MTLCullModeNone]; [g_enc setTriangleFillMode:MTLTriangleFillModeFill];
        [g_enc setScissorRect:(MTLScissorRect){(NSUInteger)x, (NSUInteger)y, (NSUInteger)w, (NSUInteger)h}]; [g_enc setVertexBytes:&z length:4 atIndex:0];
        [g_enc setFragmentBuffer:g_ring offset:at atIndex:0]; [g_enc setFragmentBytes:&u length:sizeof u atIndex:1]; [g_enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    }
    return 1;
}

/* ---------------- IDirect3D7 ---------------- */
static const uint8_t HAL[16] = {0xe0, 0x3d, 0xe6, 0x84, 0xaa, 0x46, 0xcf, 0x11, 0x81, 0x6f, 0x00, 0x00, 0xc0, 0x20, 0x15, 0x6e};
static void fill_caps(uint32_t *c) {   /* D3DDEVICEDESC7, 236 bytes */
    memset(c, 0, 236);
    c[0] = 0x1 | 0x10 | 0x20 | 0x40 | 0x80 | 0x200 | 0x400 | 0x800 | 0x2000 | 0x8000 | 0x80000;   /* TL vertices, textures in video memory, DrawPrimitive, HWRASTERIZATION */
    for (int k = 0; k < 2; k++) { uint32_t *p = c + 1 + 14 * k; p[0] = 56; p[1] = 0x2 | 0x10 | 0x20 | 0x40;          /* MASKZ CULLNONE CULLCW CULLCCW */
        p[2] = 0x1 | 0x10 | 0x80 | 0x100 | 0x2000 | 0x10000 | 0x20000; p[3] = 0xFF; p[4] = 0x1FFF; p[5] = 0x1FFF; p[6] = 0xFF;   /* DITHER ZTEST FOGVERTEX FOGTABLE MIPMAPLODBIAS.. */
        p[7] = 0x2 | 0x8 | 0x200 | 0x4000 | 0x80000;                                                                /* colour, specular, alpha and fog, smooth */
        p[8] = 0x1 | 0x4 | 0x8; p[9] = 0x3F | 0x100 | 0x200 | 0x10000 | 0x20000 | 0x1000000 | 0x2000000; p[10] = 0xFF; p[11] = 0x1 | 0x2 | 0x4 | 0x10; }   /* PERSPECTIVE ALPHA TRANSPARENCY; filters; blends; WRAP MIRROR CLAMP INDEPENDENTUV */
    c[29] = 0x100 | 0x200 | 0x400; c[30] = 0x100 | 0x200 | 0x400; c[31] = c[32] = 1; c[33] = c[34] = 4096; c[35] = 8192; c[36] = 4096; c[37] = 1;   /* 16, 24 and 32 bit targets */
    float gb = 8192.f, m; m = -gb; memcpy(c + 38, &m, 4); memcpy(c + 39, &m, 4); memcpy(c + 40, &gb, 4); memcpy(c + 41, &gb, 4);
    c[44] = 8; c[45] = 0x03FFFFFF & ~(0x200000u | 0x400000u | 0x10000u); c[46] = 2u << 16 | 8; c[47] = 8; float w = 1e10f; memcpy(c + 48, &w, 4); memcpy(c + 49, HAL, 16);
}
uint32_t d3d7_interface(dddev *d) { tables(); d3d *x = calloc(1, sizeof *x); x->o.ref = 1; x->dd = d; TR("IDirect3D7\n"); return ifc(&x->o, vt_d, 0); }
#define D(x) ((d3d *)IMPL(x))
NATIVE(d3d7impl, QueryInterface, 3) {
    uint32_t i = a[1] ? *(uint32_t *)P(a[1]) : 0; if (!a[2]) return D3DERR_INVALID;
    if (i == 0 || i == 0xF5049E77) { D(a[0])->o.ref++; PUTOBJ(a[2], a[0]); return D3D_OK; }
    if (i == 0x15E65EC0) { D(a[0])->dd->o.ref++; PUTOBJ(a[2], dd_device7(D(a[0])->dd)); return D3D_OK; }
    PUTOBJ(a[2], 0); return E_NOINTERFACE_;
}
NATIVE(d3d7impl, AddRef, 1) { return (uint32_t)++D(a[0])->o.ref; }
NATIVE(d3d7impl, Release, 1) { d3d *x = D(a[0]); return x->o.ref > 0 ? (uint32_t)--x->o.ref : 0; }
NATIVE(d3d7impl, EnumDevices, 3) {
    char *desc = lo_strdup("Microsoft Direct3D Hardware acceleration through Direct3D HAL"), *name = lo_strdup("Direct3D HAL"); uint32_t *c = lo_alloc(236, 1); fill_caps(c);
    uint32_t args[4] = {A32(desc), A32(name), A32(c), a[2]}; pe2_callback(a[1], args, 4); lo_free(desc); lo_free(name); lo_free(c); return D3D_OK;
}
static void defaults(state *s) {
    memset(s, 0, sizeof *s); uint32_t *r = s->rs; float one = 1.f;
    r[4] = 1; r[7] = 1; r[8] = 3; r[9] = 2; r[14] = 1; r[16] = 1; r[19] = 2; r[20] = 1; r[22] = 3; r[23] = 4; r[25] = 8; memcpy(r + 37, &one, 4); memcpy(r + 38, &one, 4);
    r[56] = 8; r[58] = r[59] = 0xFFFFFFFF; r[60] = 0xFFFFFFFF; r[136] = 1; r[137] = 1; r[141] = 1; r[142] = 1; r[145] = 1; r[146] = 2;
    for (int i = 0; i < 8; i++) { uint32_t *t = s->ts[i]; t[1] = i ? 1 : 4; t[2] = 2; t[3] = 1; t[4] = i ? 1 : 2; t[5] = 2; t[6] = 1; t[11] = (uint32_t)i; t[12] = t[13] = t[14] = 1; t[16] = t[17] = 1; t[18] = 1; t[21] = 1; }
}
NATIVE(d3d7impl, CreateDevice, 4) {
    d3d *x = D(a[0]); if (!a[2] || !a[3]) return D3DERR_INVALID; ddsurf *t = IMPL(a[2]);
    if (!gpu()) return 0x80004005u;
    if (!t->gpu_mem || (t->bpp != 16 && t->bpp != 32)) { fprintf(stderr, "d3d7: CreateDevice: a %dx%d %d bpp surface with caps %#x cannot be drawn into\n", t->w, t->h, t->bpp, t->caps); return D3DERR_INVALID; }
    d3dev *d = calloc(1, sizeof *d); d->o.ref = 1; d->dd = x->dd; d->parent = x; d->rt = t; t->o.ref++; x->o.ref++; if (a[1]) memcpy(d->guid, P(a[1]), 16); else memcpy(d->guid, HAL, 16);
    defaults(&d->s); d->vp[2] = (uint32_t)t->w; d->vp[3] = (uint32_t)t->h; float one = 1.f; memcpy(d->vp + 5, &one, 4); for (int i = 0; i < 32; i++) for (int k = 0; k < 4; k++) d->xf[i][5 * k] = 1.f;
    PUTOBJ(a[3], ifc(&d->o, vt_v, 0)); fprintf(stderr, "d3d7: device on %s, target %dx%d %d bpp, %s\n", g_mtl.name.UTF8String, t->w, t->h, t->bpp, t->zbuf ? "with a z-buffer" : "no z-buffer"); return D3D_OK;
}
NATIVE(d3d7impl, CreateVertexBuffer, 4) {
    const uint32_t *v = P(a[1]); if (!v || !a[2]) return D3DERR_INVALID; tables();
    vbuf *b = calloc(1, sizeof *b); b->o.ref = 1; b->caps = v[1]; b->fvf = v[2]; b->count = v[3]; b->stride = fvf_stride(v[2]); b->data = lo_alloc(b->stride * b->count + 16, 1); PUTOBJ(a[2], ifc(&b->o, vt_b, 0)); return D3D_OK;
}
NATIVE(d3d7impl, EnumZBufferFormats, 4) {
    uint32_t *pf = lo_alloc(32, 1); static const uint32_t z[] = {16, 24, 32};
    for (int i = 0; i < 3; i++) { memset(pf, 0, 32); pf[0] = 32; pf[1] = 0x400; pf[2] = 0; pf[3] = z[i] == 24 ? 32 : z[i]; pf[5] = z[i] == 16 ? 0xFFFF : z[i] == 24 ? 0xFFFFFF : 0xFFFFFFFF; uint32_t args[2] = {A32(pf), a[3]}; if (!(uint32_t)pe2_callback(a[2], args, 2)) break; }
    lo_free(pf); return D3D_OK;
}
NATIVE(d3d7impl, EvictManagedTextures, 1) { return D3D_OK; }

/* ---------------- vertex buffers ---------------- */
#define B(x) ((vbuf *)IMPL(x))
NATIVE(d3db7impl, QueryInterface, 3) { B(a[0])->o.ref++; PUTOBJ(a[2], a[0]); return D3D_OK; }
NATIVE(d3db7impl, AddRef, 1) { return (uint32_t)++B(a[0])->o.ref; }
NATIVE(d3db7impl, Release, 1) { vbuf *b = B(a[0]); if (b->o.ref > 0 && !--b->o.ref) { lo_free(b->data); b->data = 0; } return (uint32_t)b->o.ref; }
NATIVE(d3db7impl, Lock, 4) { vbuf *b = B(a[0]); if (!a[2]) return D3DERR_INVALID; PUTPTR(a[2], b->data); if (a[3]) *(uint32_t *)P(a[3]) = b->stride * b->count; return D3D_OK; }
NATIVE(d3db7impl, Unlock, 1) { return D3D_OK; }
NATIVE(d3db7impl, ProcessVertices, 8) { ONCE("ProcessVertices is not here\n"); return 0x80004001u; }
NATIVE(d3db7impl, GetVertexBufferDesc, 2) { vbuf *b = B(a[0]); uint32_t *o = P(a[1]); if (!o) return D3DERR_INVALID; o[0] = 16; o[1] = b->caps; o[2] = b->fvf; o[3] = b->count; return D3D_OK; }
NATIVE(d3db7impl, Optimize, 3) { return D3D_OK; }
NATIVE(d3db7impl, ProcessVerticesStrided, 8) { ONCE("ProcessVerticesStrided is not here\n"); return 0x80004001u; }

/* ---------------- IDirect3DDevice7 ---------------- */
#define V(x) ((d3dev *)IMPL(x))
NATIVE(d3dv7impl, QueryInterface, 3) { uint32_t i = a[1] ? *(uint32_t *)P(a[1]) : 0; if (i && i != 0xF5049E79) { PUTOBJ(a[2], 0); return E_NOINTERFACE_; } V(a[0])->o.ref++; PUTOBJ(a[2], a[0]); return D3D_OK; }
NATIVE(d3dv7impl, AddRef, 1) { return (uint32_t)++V(a[0])->o.ref; }
NATIVE(d3dv7impl, Release, 1) {
    d3dev *d = V(a[0]); if (d->o.ref <= 0) return 0;
    if (!--d->o.ref) { d3d7_finish(); for (int i = 0; i < 8; i++) if (d->tex[i]) { d->tex[i]->o.ref--; d->tex[i] = 0; } if (d->rt) d->rt->o.ref--; d->rt = 0; d->parent->o.ref--; TR("device released\n"); }
    return (uint32_t)d->o.ref;
}
NATIVE(d3dv7impl, GetCaps, 2) { uint32_t *c = P(a[1]); if (!c) return D3DERR_INVALID; fill_caps(c); memcpy(c + 49, V(a[0])->guid, 16); return D3D_OK; }
NATIVE(d3dv7impl, EnumTextureFormats, 3) {
    static const uint32_t f[][6] = {{0x40, 16, 0xF800, 0x7E0, 0x1F, 0}, {0x41, 16, 0x7C00, 0x3E0, 0x1F, 0x8000}, {0x41, 16, 0xF00, 0xF0, 0xF, 0xF000}, {0x40, 32, 0xFF0000, 0xFF00, 0xFF, 0}, {0x41, 32, 0xFF0000, 0xFF00, 0xFF, 0xFF000000}};
    uint32_t *pf = lo_alloc(32, 1);
    for (size_t i = 0; i < sizeof f / sizeof *f; i++) { pf[0] = 32; pf[1] = f[i][0]; pf[2] = 0; pf[3] = f[i][1]; pf[4] = f[i][2]; pf[5] = f[i][3]; pf[6] = f[i][4]; pf[7] = f[i][5]; uint32_t args[2] = {A32(pf), a[2]}; if (!(uint32_t)pe2_callback(a[1], args, 2)) break; }
    lo_free(pf); return D3D_OK;
}
NATIVE(d3dv7impl, BeginScene, 1) { return D3D_OK; }
NATIVE(d3dv7impl, EndScene, 1) { return D3D_OK; }
NATIVE(d3dv7impl, GetDirect3D, 2) { d3dev *d = V(a[0]); d->parent->o.ref++; PUTOBJ(a[1], ifc(&d->parent->o, vt_d, 0)); return D3D_OK; }
NATIVE(d3dv7impl, SetRenderTarget, 3) {
    d3dev *d = V(a[0]); if (!a[1]) return D3DERR_INVALID; ddsurf *t = IMPL(a[1]); if (!t->gpu_mem) { ONCE("SetRenderTarget: a surface with caps %#x cannot be drawn into\n", t->caps); return D3DERR_INVALID; }
    t->o.ref++; if (d->rt) d->rt->o.ref--; d->rt = t; d->vp[0] = d->vp[1] = 0; d->vp[2] = (uint32_t)t->w; d->vp[3] = (uint32_t)t->h; return D3D_OK;
}
NATIVE(d3dv7impl, GetRenderTarget, 2) { d3dev *d = V(a[0]); if (!d->rt) return 0x887600FFu; d->rt->o.ref++; PUTOBJ(a[1], dd_surface7(d->rt)); return D3D_OK; }
NATIVE(d3dv7impl, Clear, 7) {
    d3dev *d = V(a[0]); uint32_t n = a[1], fl = a[3]; const int32_t *rc = P(a[2]); if (!d->rt) return D3DERR_INVALID; if (!d->rt->zbuf) fl &= ~2u; if (!(fl & 3)) return D3D_OK;
    @autoreleasepool {
        ddpage g; if ((fl & 1) && page_of(d->rt, &g)) for (uint32_t i = 0; i < (rc && n ? n : 1); i++) {   /* the page's parts there are painted over */
            int l = (int)d->vp[0], t = (int)d->vp[1], r = l + (int)d->vp[2], b = t + (int)d->vp[3]; if (rc && n) { const int32_t *q = rc + 4 * i; if (q[0] > l) l = q[0]; if (q[1] > t) t = q[1]; if (q[2] < r) r = q[2]; if (q[3] < b) b = q[3]; }
            page_under(d->rt, &g, l, t, r, b, 1); }
        if (!begin(d)) return 0x80004005u;
        draw_held();
        id<MTLRenderPipelineState> ps = pipeline(1, ((id<MTLTexture>)d->rt->rt).pixelFormat, d->rt->zbuf != 0, 0, 0, 0, fl & 1); if (!ps) return 0x80004005u;
        float z = asf(a[5]), c[4]; bgra(a[4], c); if (!(z >= 0 && z <= 1)) z = 1;
        [g_enc setRenderPipelineState:ps]; if (d->rt->zbuf) [g_enc setDepthStencilState:depth_state(8, (fl & 2) != 0)]; [g_enc setCullMode:MTLCullModeNone]; [g_enc setTriangleFillMode:MTLTriangleFillModeFill];
        [g_enc setVertexBytes:&z length:4 atIndex:0]; [g_enc setFragmentBytes:c length:16 atIndex:1];
        for (uint32_t i = 0; i < (rc && n ? n : 1); i++) if (rc && n ? scissor(d, rc[4 * i], rc[4 * i + 1], rc[4 * i + 2], rc[4 * i + 3]) : scissor(d, 0, 0, d->rt->w, d->rt->h)) [g_enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        d->rt->uniq++;
    }
    return D3D_OK;
}
NATIVE(d3dv7impl, SetTransform, 3) { if (a[1] < 32 && a[2]) memcpy(V(a[0])->xf[a[1]], P(a[2]), 64); return D3D_OK; }
NATIVE(d3dv7impl, GetTransform, 3) { if (a[1] < 32 && a[2]) memcpy(P(a[2]), V(a[0])->xf[a[1]], 64); return D3D_OK; }
NATIVE(d3dv7impl, SetViewport, 2) { if (!a[1]) return D3DERR_INVALID; memcpy(V(a[0])->vp, P(a[1]), 24); return D3D_OK; }
NATIVE(d3dv7impl, MultiplyTransform, 3) {
    if (a[1] >= 32 || !a[2]) return D3DERR_INVALID; float *m = V(a[0])->xf[a[1]], r[16]; const float *x = P(a[2]);
    for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j++) { r[4 * i + j] = 0; for (int k = 0; k < 4; k++) r[4 * i + j] += x[4 * i + k] * m[4 * k + j]; } memcpy(m, r, 64); return D3D_OK;
}
NATIVE(d3dv7impl, GetViewport, 2) { if (!a[1]) return D3DERR_INVALID; memcpy(P(a[1]), V(a[0])->vp, 24); return D3D_OK; }
NATIVE(d3dv7impl, SetMaterial, 2) { if (a[1]) memcpy(V(a[0])->mat, P(a[1]), 68); return D3D_OK; }
NATIVE(d3dv7impl, GetMaterial, 2) { if (a[1]) memcpy(P(a[1]), V(a[0])->mat, 68); return D3D_OK; }
NATIVE(d3dv7impl, SetLight, 3) { return D3D_OK; }
NATIVE(d3dv7impl, GetLight, 3) { if (a[2]) memset(P(a[2]), 0, 104); return D3D_OK; }
NATIVE(d3dv7impl, SetRenderState, 3) {
    if ((a[1] == 27 || a[1] == 15) && engine()) see_through(a[-1] - engine(), a[8] - engine());   /* a[-1]: the call's return address; a[3..7]: what 10046165 saved */
    if (a[1] < 160) V(a[0])->s.rs[a[1]] = a[2]; return D3D_OK; }
NATIVE(d3dv7impl, GetRenderState, 3) { if (!a[2]) return D3DERR_INVALID; *(uint32_t *)P(a[2]) = a[1] < 160 ? V(a[0])->s.rs[a[1]] : 0; return D3D_OK; }
/* state blocks hold every state; a recorded one holds what was set when recording ended */
static uint32_t block_new(d3dev *d) { for (uint32_t i = 1; i < 256; i++) if (!d->blocks[i]) { d->blocks[i] = malloc(sizeof(state)); *d->blocks[i] = d->s; return i; } return 0; }
NATIVE(d3dv7impl, BeginStateBlock, 1) { V(a[0])->recording = 1; return D3D_OK; }
NATIVE(d3dv7impl, EndStateBlock, 2) { d3dev *d = V(a[0]); d->recording = 0; if (a[1]) *(uint32_t *)P(a[1]) = block_new(d); return D3D_OK; }
NATIVE(d3dv7impl, PreLoad, 2) { return D3D_OK; }
NATIVE(d3dv7impl, DrawPrimitive, 6) { return draw(V(a[0]), a[1], a[2], P(a[3]), a[4], 0, 0); }
NATIVE(d3dv7impl, DrawIndexedPrimitive, 8) { return a[5] ? draw(V(a[0]), a[1], a[2], P(a[3]), a[4], P(a[5]), a[6]) : D3DERR_INVALID; }
NATIVE(d3dv7impl, SetClipStatus, 2) { if (a[1]) memcpy(V(a[0])->clipstatus, P(a[1]), 20); return D3D_OK; }
NATIVE(d3dv7impl, GetClipStatus, 2) { if (a[1]) memcpy(P(a[1]), V(a[0])->clipstatus, 20); return D3D_OK; }
NATIVE(d3dv7impl, DrawPrimitiveStrided, 6) { ONCE("DrawPrimitiveStrided is not here\n"); return D3D_OK; }
NATIVE(d3dv7impl, DrawIndexedPrimitiveStrided, 8) { ONCE("DrawIndexedPrimitiveStrided is not here\n"); return D3D_OK; }
NATIVE(d3dv7impl, DrawPrimitiveVB, 6) { vbuf *b = a[2] ? B(a[2]) : 0; if (!b || !b->data || a[3] >= b->count) return D3DERR_INVALID; uint32_t n = a[4]; if (n > b->count - a[3]) n = b->count - a[3]; return draw(V(a[0]), a[1], b->fvf, b->data + a[3] * b->stride, n, 0, 0); }
NATIVE(d3dv7impl, DrawIndexedPrimitiveVB, 8) { vbuf *b = a[2] ? B(a[2]) : 0; if (!b || !b->data || a[3] >= b->count || !a[5]) return D3DERR_INVALID; uint32_t n = a[4]; if (n > b->count - a[3]) n = b->count - a[3]; return draw(V(a[0]), a[1], b->fvf, b->data + a[3] * b->stride, n, P(a[5]), a[6]); }
NATIVE(d3dv7impl, ComputeSphereVisibility, 6) { uint32_t *o = P(a[5]); for (uint32_t i = 0; o && i < a[3]; i++) o[i] = 0; return D3D_OK; }
NATIVE(d3dv7impl, GetTexture, 3) { d3dev *d = V(a[0]); if (a[1] > 7 || !a[2]) return D3DERR_INVALID; ddsurf *t = d->tex[a[1]]; if (t) t->o.ref++; PUTOBJ(a[2], t ? dd_surface7(t) : 0); return D3D_OK; }
NATIVE(d3dv7impl, SetTexture, 3) { d3dev *d = V(a[0]); if (a[1] > 7) return D3DERR_INVALID; ddsurf *t = a[2] ? IMPL(a[2]) : 0; if (t) t->o.ref++; if (d->tex[a[1]]) d->tex[a[1]]->o.ref--; d->tex[a[1]] = t; return D3D_OK; }
NATIVE(d3dv7impl, GetTextureStageState, 4) { if (!a[3]) return D3DERR_INVALID; *(uint32_t *)P(a[3]) = a[1] < 8 && a[2] < 32 ? V(a[0])->s.ts[a[1]][a[2]] : 0; return D3D_OK; }
NATIVE(d3dv7impl, SetTextureStageState, 4) { if (a[1] < 8 && a[2] < 32) { uint32_t *t = V(a[0])->s.ts[a[1]]; t[a[2]] = a[3]; if (a[2] == 12) t[13] = t[14] = a[3]; } return D3D_OK; }   /* ADDRESS sets both directions */
NATIVE(d3dv7impl, ValidateDevice, 2) { if (a[1]) *(uint32_t *)P(a[1]) = 1; return D3D_OK; }
NATIVE(d3dv7impl, ApplyStateBlock, 2) { d3dev *d = V(a[0]); if (a[1] < 256 && d->blocks[a[1]]) d->s = *d->blocks[a[1]]; return D3D_OK; }
NATIVE(d3dv7impl, CaptureStateBlock, 2) { d3dev *d = V(a[0]); if (a[1] < 256 && d->blocks[a[1]]) *d->blocks[a[1]] = d->s; return D3D_OK; }
NATIVE(d3dv7impl, DeleteStateBlock, 2) { d3dev *d = V(a[0]); if (a[1] < 256) { free(d->blocks[a[1]]); d->blocks[a[1]] = 0; } return D3D_OK; }
NATIVE(d3dv7impl, CreateStateBlock, 3) { if (a[2]) *(uint32_t *)P(a[2]) = block_new(V(a[0])); return D3D_OK; }
/* copy a texture, every level (no scaling: the sizes of the two match) */
NATIVE(d3dv7impl, Load, 6) {
    if (!a[1] || !a[3]) return D3DERR_INVALID; ddsurf *t = IMPL(a[1]), *s = IMPL(a[3]); const int32_t *pt = P(a[2]), *r = P(a[4]); int l = 0;
    while (s && t && t->w < s->w && !r && !pt) s = s->mip;   /* a smaller copy starts at its own level */
    for (; s && t && s->px && t->px; s = s->mip, t = t->mip, l++) {
        int sx = r ? r[0] >> l : 0, sy = r ? r[1] >> l : 0, w = r ? (r[2] - r[0]) >> l : s->w, h = r ? (r[3] - r[1]) >> l : s->h, dx = pt ? pt[0] >> l : 0, dy = pt ? pt[1] >> l : 0, bp = s->bpp / 8;
        if (w < 1) w = 1; if (h < 1) h = 1; if (s->bpp != t->bpp) { ONCE("Load between %d and %d bpp\n", s->bpp, t->bpp); return D3DERR_INVALID; }
        if (dx + w > t->w) w = t->w - dx; if (sx + w > s->w) w = s->w - sx;
        for (int y = 0; y < h && dy + y < t->h && sy + y < s->h && w > 0; y++) memcpy(t->px + (dy + y) * t->pitch + dx * bp, s->px + (sy + y) * s->pitch + sx * bp, (size_t)(w * bp));
        t->uniq++;
    }
    return D3D_OK;
}
NATIVE(d3dv7impl, LightEnable, 3) { return D3D_OK; }
NATIVE(d3dv7impl, GetLightEnable, 3) { if (a[2]) *(uint32_t *)P(a[2]) = 0; return D3D_OK; }
NATIVE(d3dv7impl, SetClipPlane, 3) { if (a[1] < 6 && a[2]) memcpy(V(a[0])->planes[a[1]], P(a[2]), 16); return D3D_OK; }
NATIVE(d3dv7impl, GetClipPlane, 3) { if (a[1] < 6 && a[2]) memcpy(P(a[2]), V(a[0])->planes[a[1]], 16); return D3D_OK; }
NATIVE(d3dv7impl, GetInfo, 4) { return 1; }
