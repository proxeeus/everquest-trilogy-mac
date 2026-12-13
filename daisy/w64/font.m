/* Windows fonts and text on Core Text. A font's glyph numbers are the Mac font's own. */
#include "w64.h"
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "gdi.h"
#define G(n, r, ...) W64(gdi32, n, r, __VA_ARGS__)
static NSString *u16s(const uint16_t *s, int n) { if (n < 0) { n = 0; while (s[n]) n++; } return [NSString stringWithCharacters:s length:n]; }
static NSString *face(NSString *f) { static NSDictionary *m; if (!m) m = [@{@"ms shell dlg": @"Arial", @"ms shell dlg 2": @"Arial", @"ms sans serif": @"Arial", @"segoe ui": @"Arial", @"tahoma": @"Tahoma", @"system": @"Arial", @"consolas": @"Menlo", @"courier": @"Courier New", @"lucida console": @"Menlo", @"calibri": @"Arial", @"cambria": @"Times New Roman", @"ms serif": @"Times New Roman", @"": @"Arial"} retain]; NSString *r = m[f.lowercaseString]; return r ? r : f; }
NSString *w64_face(NSString *f) { return face(f); }   /* gdip.m */
static gobj *mkfont(int height, int weight, int italic, const uint16_t *fc) { @autoreleasepool { gobj *o = calloc(1, sizeof *o); o->kind = 4; int n = 0; while (fc && n < 31 && fc[n]) n++; NSString *req = fc ? u16s(fc, n) : @""; memcpy(o->face, fc ? fc : (const uint16_t *)"", n * 2); o->weight = weight ? weight : 400; o->italic = italic; o->height = height; NSString *fam = face(req);
    NSFontManager *fm = [NSFontManager sharedFontManager]; NSFont *f = [fm fontWithFamily:fam traits:(italic ? NSItalicFontMask : 0) | (o->weight >= 600 ? NSBoldFontMask : 0) weight:o->weight >= 600 ? 9 : 5 size:100]; if (!f) f = [fm fontWithFamily:fam traits:0 weight:5 size:100]; if (!f) f = [NSFont fontWithName:fam size:100]; if (!f) f = [fm fontWithFamily:@"Arial" traits:o->weight >= 600 ? NSBoldFontMask : 0 weight:5 size:100]; if (!f) f = [NSFont systemFontOfSize:100];
    CTFontRef c = (CTFontRef)f; double a = CTFontGetAscent(c) / 100, d = CTFontGetDescent(c) / 100; double em = height < 0 ? -height : height > 0 ? height / (a + d) : 12; CTFontRef r = CTFontCreateCopyWithAttributes(c, em, NULL, NULL); o->ct = (void *)r; o->em = em; o->asc = ceil(a * em); o->desc = ceil(d * em); o->lead = CTFontGetLeading(r); return o; } }
static gobj *cur(gdc *d) { static gobj *def; if (!def) { static const uint16_t a[] = {'A', 'r', 'i', 'a', 'l', 0}; def = mkfont(-12, 400, 0, a); } return d && d->font ? d->font : def; }
/* fonts a program carries (in its resources or beside it): registered for this process, then found by family name
   like an installed font */
G(AddFontMemResourceEx, void *, const void *p, uint32_t n, void *res, uint32_t *count) { @autoreleasepool {
    (void)res; if (count) *count = 0; if (!p || !n) return NULL;
    CFDataRef d = CFDataCreate(NULL, p, n); CGDataProviderRef dp = CGDataProviderCreateWithCFData(d); CGFontRef f = CGFontCreateWithDataProvider(dp);
    CGDataProviderRelease(dp); CFRelease(d); if (!f) return NULL;
    CFErrorRef e = NULL; int ok = CTFontManagerRegisterGraphicsFont(f, &e) || (e && CFErrorGetCode(e) == kCTFontManagerErrorAlreadyRegistered);
    if (e) CFRelease(e);
    static uintptr_t next = 0x4600; if (!ok) { CGFontRelease(f); return NULL; }
    if (count) *count = 1; return (void *)next++; } }
G(RemoveFontMemResourceEx, int, void *h) { (void)h; return 1; }       /* it stays registered: drawn text may still use it */
static int add_font_file(const char *path) { @autoreleasepool { CFURLRef u = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)path, (CFIndex)strlen(path), false); if (!u) return 0; CFErrorRef e = NULL; int ok = CTFontManagerRegisterFontsForURL(u, kCTFontManagerScopeProcess, &e) || (e && CFErrorGetCode(e) == kCTFontManagerErrorAlreadyRegistered); if (e) CFRelease(e); CFRelease(u); return ok; } }
#ifdef DAISY_W32
extern char *win2host(const char *);              /* the 32-bit runtime's path map */
static int font_path(const char *w, char *o, int n) { char *h = win2host(w); if (!h) return 0; snprintf(o, n, "%s", h); free(h); return 1; }
#else
int w64_hpath(const char *w, char *o, int n);       /* the 64-bit layer's (k32.c) */
static int font_path(const char *w, char *o, int n) { return w64_hpath(w, o, n) > 0; }
#endif
/* A font file is registered for a plug-in's editor only. A program that finds its own font files usable lays its
   text out with Uniscribe (usp10), which this layer does not have (measured: OpenTTD 14 stopped in ScriptItemize);
   told no, it draws with its own fonts as before. */
extern int w64_plugin_mode;
G(AddFontResourceExW, int, const uint16_t *f, uint32_t fl, void *r) { (void)fl; (void)r; if (!f || !w64_plugin_mode) return 0; char w[1024], h[2048]; int i = 0; for (; f[i] && i < 1023; i++) w[i] = f[i] < 128 ? (char)f[i] : '_'; w[i] = 0; return font_path(w, h, sizeof h) && add_font_file(h); }
G(AddFontResourceW, int, const uint16_t *f) { return w_gdi32_AddFontResourceExW(f, 0, NULL); }
/* ---- fonts the way Windows sizes and draws them
   A height above zero is the height of a line, and Windows takes the largest size whose line fits it, by the VDMX table
   in the font: Arial asked for at 20 is drawn at 17 pixels an em, not 18, where its strokes turn two pixels wide. Letter
   widths are whole pixels, as the font's own instructions make them (what hdmx lists). With smoothing off the shapes
   are theirs too. FreeType runs those instructions; Core Text does so only in part (at 8 pixels an em, EverQuest's
   smallest text, four fifths of Arial came out different). Built without it, Core Text's shapes and widths are used. */
static int be16(const uint8_t *p) { return (int16_t)(p[0] << 8 | p[1]); }
static int vdmx(CTFontRef c, int want, int by_height, int *asc, int *desc) {   /* the size for a line of this height (or this size), and its line */
    CFDataRef d = CTFontCopyTable(c, kCTFontTableVDMX, kCTFontTableOptionNoOptions); if (!d) return 0; const uint8_t *p = CFDataGetBytePtr(d); long n = CFDataGetLength(d); int best = 0;
    if (n > 6) { int nr = be16(p + 4); for (int i = 0; i < nr && !best; i++) { const uint8_t *r = p + 6 + 4 * i; if (6 + 4 * i + 4 > n || !((r[1] == 1 && r[2] <= 1 && r[3] >= 1) || (!r[1] && !r[2] && !r[3]))) continue;
        long o = (uint16_t)be16(p + 6 + 4 * nr + 2 * i); if (o + 4 > n) continue; int m = (uint16_t)be16(p + o);
        for (int k = 0; k < m && o + 4 + 6 * k + 6 <= n; k++) { const uint8_t *e = p + o + 4 + 6 * k; int y = (uint16_t)be16(e), A = be16(e + 2), B = -be16(e + 4); if (by_height ? A + B <= want : y == want) { best = y; *asc = A; *desc = B; } } } }
    CFRelease(d); return best;
}
#ifdef DAISY_FREETYPE
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_MODULE_H
static pthread_mutex_t g_ftm = PTHREAD_MUTEX_INITIALIZER;
static FT_Face ft_face(const gobj *o) {   /* called with g_ftm held */
    static FT_Library lib; static int tried; if (!tried) { tried = 1; if (FT_Init_FreeType(&lib)) lib = 0; else { FT_UInt v = 35; FT_Property_Set(lib, "truetype", "interpreter-version", &v); } }   /* 35: the rules of Windows' black and white text */
    if (!lib) return 0; CFURLRef u = CTFontCopyAttribute(o->ct, kCTFontURLAttribute); CFStringRef ps = CTFontCopyPostScriptName(o->ct); char f[1024] = "", nm[128] = ""; FT_Face r = 0;
    if (u) { CFURLGetFileSystemRepresentation(u, true, (UInt8 *)f, sizeof f); CFRelease(u); } if (ps) { CFStringGetCString(ps, nm, sizeof nm, kCFStringEncodingUTF8); CFRelease(ps); }
    for (int i = 0, n = 1; f[0] && i < n; i++) { FT_Face t; if (FT_New_Face(lib, f, i, &t)) break; n = (int)t->num_faces; const char *q = FT_Get_Postscript_Name(t); if (n == 1 || (q && !strcmp(q, nm))) { r = t; break; } FT_Done_Face(t); }
    if (r && (!FT_IS_SFNT(r) || FT_Set_Pixel_Sizes(r, 0, (FT_UInt)o->ppem))) { FT_Done_Face(r); r = 0; } return r;
}
/* the glyph at the font's size, as black and white pixels; 0 when FreeType cannot */
static FT_GlyphSlot ft_glyph(gobj *o, CGGlyph g, int render) { FT_Face f = o->ftf; if (!f || FT_Load_Glyph(f, g, FT_LOAD_TARGET_MONO | (render ? FT_LOAD_RENDER : 0))) return 0; return f->glyph; }
static int ft_adv(gobj *o, CGGlyph g) {
    if (!o->ftf) return -1; if (!o->fadv) { int16_t *t = malloc(65536 * 2); for (int i = 0; i < 65536; i++) t[i] = -1; o->fadv = t; }
    if (o->fadv[g] < 0) { pthread_mutex_lock(&g_ftm); FT_GlyphSlot s = ft_glyph(o, g, 0); o->fadv[g] = s ? (int16_t)(s->advance.x >> 6) : (int16_t)lround(CTFontGetAdvancesForGlyphs(o->ct, kCTFontOrientationHorizontal, &g, NULL, 1)); pthread_mutex_unlock(&g_ftm); } return o->fadv[g];
}
/* a glyph's black and white picture, kept once made: a game draws the same lines of text every frame, and shaping a
   letter by the font's own program takes far longer than drawing it */
typedef struct { int left, top, w, rows, pitch; uint8_t b[]; } ftg;
static const ftg *ft_pic(gobj *o, CGGlyph g) {   /* called with g_ftm held */
    if (!o->fgl && !(o->fgl = calloc(65536, sizeof *o->fgl))) return 0; if (o->fgl[g]) return o->fgl[g];
    FT_GlyphSlot s = ft_glyph(o, g, 1); if (!s) return 0; int p = abs(s->bitmap.pitch), n = (int)s->bitmap.rows * p; ftg *r = calloc(1, sizeof *r + (size_t)n); if (!r) return 0;
    r->left = s->bitmap_left; r->top = s->bitmap_top; r->w = (int)s->bitmap.width; r->rows = (int)s->bitmap.rows; r->pitch = p; if (n) memcpy(r->b, s->bitmap.buffer, (size_t)n); return o->fgl[g] = r;
}
/* one glyph in the text colour: its runs of pixels, through the same fill that clips everything else */
static void ft_draw(gdc *d, gobj *o, CGGlyph g, int x, int base, const int32_t *clip) {
    pthread_mutex_lock(&g_ftm); const ftg *s = ft_pic(o, g); pthread_mutex_unlock(&g_ftm); gobj ink = {2}; ink.color = d->text;
    if (s) for (int j = 0; j < s->rows; j++) { const uint8_t *r = s->b + j * s->pitch; int y = base - s->top + j; if (clip && (y < clip[1] || y >= clip[3])) continue;
        for (int i = 0, w = s->w; i < w; i++) if (r[i >> 3] & (0x80 >> (i & 7))) { int e = i + 1; while (e < w && r[e >> 3] & (0x80 >> (e & 7))) e++; int a = x + s->left + i, b = x + s->left + e; if (clip) { if (a < clip[0]) a = clip[0]; if (b > clip[2]) b = clip[2]; } if (b > a) w64_rop_fill(d, a, y, b - a, 1, &ink, 0xf00021); i = e; } }
}
#else
static int ft_adv(gobj *o, CGGlyph g) { (void)o; (void)g; return -1; }
static void ft_draw(gdc *d, gobj *o, CGGlyph g, int x, int base, const int32_t *clip) { (void)d; (void)o; (void)g; (void)x; (void)base; (void)clip; }
#endif
static gobj *quality(gobj *o, uint32_t q) {
    if (!o) return o; int a = 0, b = 0, pp = o->height < 0 ? -o->height : 0;
    if (pp) { if (!vdmx(o->ct, pp, 0, &a, &b)) { double k = o->em; a = (int)ceil(CTFontGetAscent(o->ct) / k * pp); b = (int)ceil(CTFontGetDescent(o->ct) / k * pp); } }
    else if (o->height > 0 && !(pp = vdmx(o->ct, o->height, 1, &a, &b))) { double k = (CTFontGetAscent(o->ct) + CTFontGetDescent(o->ct)) / o->em; pp = (int)(o->height / k); if (pp < 1) pp = 1; a = (int)lround(CTFontGetAscent(o->ct) / o->em * pp); b = o->height - a; }
    if (!pp) { if (q == 3) o->noaa = 1; return o; }
    CTFontRef r = CTFontCreateCopyWithAttributes(o->ct, pp, NULL, NULL); CFRelease(o->ct); o->ct = (void *)r; o->em = pp; o->ppem = pp; o->asc = a; o->desc = b; o->noaa = q == 3;
#ifdef DAISY_FREETYPE
    pthread_mutex_lock(&g_ftm); o->ftf = ft_face(o); pthread_mutex_unlock(&g_ftm);
#endif
    return o;
}
/* EverQuest's windowed-mode settings carry NoFontShadow=1 ([EQW2] in eqw2.ini): its Windows hook made every
   CreateFontIndirectA font unsmoothed, because the 3D engine turns each grey edge pixel of a name plate solid */
static int no_font_shadow(void) {
#ifdef DAISY_W32
    static int v = -1; if (v >= 0) return v; v = 0; extern const char *pe2_gamedir_win; char w[300], line[400]; snprintf(w, sizeof w, "%s\\eqw2.ini", pe2_gamedir_win);
    char *h = win2host(w); FILE *f = h ? fopen(h, "r") : 0; free(h); int in = 0; if (!f) return 0;
    while (fgets(line, sizeof line, f)) { if (line[0] == '[') in = !strncasecmp(line, "[EQW2]", 6); else if (in && !strncasecmp(line, "NoFontShadow=", 13)) v = atoi(line + 13) != 0; }
    fclose(f); if (v) fprintf(stderr, "gdi: NoFontShadow=1 in eqw2.ini: fonts are not smoothed\n"); return v;
#else
    return 0;
#endif
}
G(CreateFontIndirectW, void *, const uint8_t *l) { int32_t v[5]; memcpy(v, l, 20); return quality(mkfont(v[0], v[4], l[20], (const uint16_t *)(l + 28)), l[26]); }
G(CreateFontIndirectA, void *, const uint8_t *l) { int32_t v[5]; memcpy(v, l, 20); uint16_t f[32] = {0}; for (int i = 0; i < 31 && l[28 + i]; i++) f[i] = l[28 + i]; return quality(mkfont(v[0], v[4], l[20], f), no_font_shadow() ? 3 : l[26]); }
G(CreateFontW, void *, int h, int w, int e, int o, int wt, uint32_t it, uint32_t u, uint32_t s, uint32_t cs, uint32_t op, uint32_t cp, uint32_t q, uint32_t pf, const uint16_t *f) { return quality(mkfont(h, wt, it != 0, f), q); }
G(CreateFontA, void *, int h, int w, int e, int o, int wt, uint32_t it, uint32_t u, uint32_t s, uint32_t cs, uint32_t op, uint32_t cp, uint32_t q, uint32_t pf, const char *c) { uint16_t f[32] = {0}; for (int i = 0; c && i < 31 && c[i]; i++) f[i] = (uint8_t)c[i]; return quality(mkfont(h, wt, it != 0, f), q); }
static void logfont(const gobj *o, uint8_t *l) { memset(l, 0, 92); int32_t v[5] = {o->height ? o->height : -12, 0, 0, 0, o->weight}; memcpy(l, v, 20); l[20] = o->italic; l[27] = CTFontGetSymbolicTraits(o->ct) & kCTFontTraitMonoSpace ? 0x31 : 0x22; memcpy(l + 28, o->face, 62); }
static void tm(const gobj *o, uint8_t *t) { int32_t v[11] = {o->asc + o->desc, o->asc, o->desc, o->asc + o->desc - o->em > 0 ? o->asc + o->desc - o->em : 0, o->lead, o->em * 0.5, CTFontGetBoundingBox(o->ct).size.width, o->weight, 0, 96, 96}; UniChar x = 'x'; CGGlyph g; if (CTFontGetGlyphsForCharacters(o->ct, &x, &g, 1)) v[5] = lround(CTFontGetAdvancesForGlyphs(o->ct, kCTFontOrientationHorizontal, &g, NULL, 1)); memset(t, 0, 60); memcpy(t, v, 44); uint16_t c[4] = {32, 0xfffc, 31, 32}; memcpy(t + 44, c, 8); t[52] = o->italic; t[55] = (CTFontGetSymbolicTraits(o->ct) & kCTFontTraitMonoSpace ? 0 : 1) | 2 | 4 | 0x20; }
G(GetTextMetricsW, int, gdc *d, uint8_t *t) { tm(cur(d), t); return 1; }
G(GetTextMetricsA, int, gdc *d, uint8_t *t) { uint8_t w[60]; tm(cur(d), w); memcpy(t, w, 44); t[44] = 32; t[45] = 255; t[46] = 31; t[47] = 32; memcpy(t + 48, w + 52, 5); return 1; }
G(GetOutlineTextMetricsW, uint32_t, gdc *d, uint32_t n, uint8_t *o) { @autoreleasepool { gobj *f = cur(d); NSString *nm = [(NSFont *)f->ct familyName]; int k = (int)nm.length; uint32_t need = 232 + (k + 1) * 2 * 3 + 16; if (!o) return need; if (n < 232) return 0; uint8_t b[232] = {0}; uint32_t sz = n < need ? n : need; memcpy(b, &sz, 4); tm(f, b + 4);
    int32_t v[] = {(int)f->em >= 0 ? (int)CTFontGetUnitsPerEm(f->ct) : 0, f->asc, -f->desc, f->lead, CTFontGetCapHeight(f->ct), CTFontGetXHeight(f->ct)}; memcpy(b + 96, v, 24); CGRect r = CTFontGetBoundingBox(f->ct); int32_t bx[4] = {r.origin.x, r.origin.y + r.size.height, r.origin.x + r.size.width, r.origin.y}; memcpy(b + 120, bx, 16); int32_t mac[3] = {f->asc, -f->desc, f->lead}; memcpy(b + 136, mac, 12); int32_t us[4] = {f->em / 14 + 1, f->em / 4, f->em / 14 + 1, CTFontGetUnderlinePosition(f->ct)}; memcpy(b + 184, us, 16); b[76] = f->weight >= 600 ? 0x20 : 0x40;
    if (n >= need) { uint16_t *q = (uint16_t *)(o + 232); uint64_t of[4] = {232, 232 + (k + 1) * 2, 232 + (k + 1) * 4, 232}; for (int j = 0; j < 2; j++) { [nm getCharacters:q + j * (k + 1) range:NSMakeRange(0, k)]; q[j * (k + 1) + k] = 0; } uint16_t *st = q + 2 * (k + 1); const char *rs = f->weight >= 600 ? "Bold" : "Regular"; int z = 0; for (; rs[z]; z++) st[z] = rs[z]; st[z] = 0; memcpy(b + 200, of, 32); } memcpy(o, b, 232); return sz; } }
G(GetTextFaceW, int, gdc *d, int n, uint16_t *o) { gobj *f = cur(d); int k = 0; while (f->face[k]) k++; if (o) { if (k > n - 1) k = n - 1; memcpy(o, f->face, k * 2); o[k] = 0; } return k + 1; }
G(EnumFontFamiliesExW, int, gdc *d, const uint8_t *lf, WINAPI64 int (*cb)(const uint8_t *, const uint8_t *, uint32_t, int64_t), int64_t lp, uint32_t fl) { @autoreleasepool { const uint16_t *want = (const uint16_t *)(lf + 28); NSArray *all = want[0] ? @[u16s(want, -1)] : [(NSArray *)CTFontManagerCopyAvailableFontFamilyNames() autorelease]; int r = 1;
    for (NSString *fam in all) { if ([fam hasPrefix:@"."]) continue; if (want[0] && ![[NSFontManager sharedFontManager] availableMembersOfFontFamily:face(fam)].count) continue; uint16_t fc[32] = {0}; NSUInteger k = fam.length > 31 ? 31 : fam.length; [fam getCharacters:fc range:NSMakeRange(0, k)]; for (int bold = 0; bold < (want[0] ? 2 : 1); bold++) { gobj *o = mkfont(-32, bold ? 700 : 400, 0, fc); uint8_t e[348], t[100]; memset(e, 0, 348); logfont(o, e); memcpy(e + 92, fc, 64); const char *st = bold ? "Bold" : "Regular"; for (int i = 0; st[i]; i++) e[220 + 2 * i] = st[i]; const char *sc = "Western"; for (int i = 0; sc[i]; i++) e[284 + 2 * i] = sc[i]; memset(t, 0, 100); tm(o, t); uint32_t nt[4] = {bold ? 0x20 : 0x40, CTFontGetUnitsPerEm(o->ct), CTFontGetUnitsPerEm(o->ct), CTFontGetUnitsPerEm(o->ct) / 2}; memcpy(t + 60, nt, 16); uint32_t sig[6] = {0x3, 0, 0, 0, 0x1, 0}; memcpy(t + 76, sig, 24); r = GCALL(int, cb, 4, W32_LOW(e, sizeof e), W32_LOW(t, sizeof t), 4, lp); CFRelease(o->ct); free(o); if (!r) return r; } } return r; } }
static int glyphs(gobj *f, const uint16_t *s, int n, CGGlyph *g) { CTFontGetGlyphsForCharacters(f->ct, s, g, n); return n; }
static int adv(gobj *f, CGGlyph g) { if (g == 0xffff) return 0; int w = ft_adv(f, g); if (w >= 0) return w; return (int)lround(CTFontGetAdvancesForGlyphs(f->ct, kCTFontOrientationHorizontal, &g, NULL, 1)); }
G(GetGlyphIndicesW, uint32_t, gdc *d, const uint16_t *s, int n, uint16_t *o, uint32_t fl) { glyphs(cur(d), s, n, o); if (fl & 1) for (int i = 0; i < n; i++) if (!o[i]) o[i] = 0xffff; return n; }
static int ext(gdc *d, const uint16_t *s, int n, int32_t *o) { gobj *f = cur(d); if (n < 0) { n = 0; while (s[n]) n++; } CGGlyph *g = malloc(n * 2 + 2); glyphs(f, s, n, g); int w = 0; for (int i = 0; i < n; i++) w += adv(f, g[i]); free(g); o[0] = w; o[1] = f->asc + f->desc; return 1; }
G(GetTextExtentPoint32W, int, gdc *d, const uint16_t *s, int n, int32_t *o) { return ext(d, s, n, o); }
/* Text in bytes is code page 1252: Latin-1, but with a character of Windows' own for most of 0x80-0x9f (a dash, curly
   quotes, the euro sign). `utf`: bytes that make up a whole UTF-8 character are that character. A 2001 program never
   wrote them, but a server of today sends them: EQEmu's trainers say "Step forward - we have much to discuss" with a
   long dash, e2 80 94, which Windows itself shows as three odd letters. Not where the caller counts in bytes. */
static uint16_t cp1252(uint8_t c) { static const uint16_t t[32] = {0x20ac, 0x81, 0x201a, 0x192, 0x201e, 0x2026, 0x2020, 0x2021, 0x2c6, 0x2030, 0x160, 0x2039, 0x152, 0x8d, 0x17d, 0x8f, 0x90, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014, 0x2dc, 0x2122, 0x161, 0x203a, 0x153, 0x9d, 0x17e, 0x178}; return c >= 0x80 && c < 0xa0 ? t[c - 0x80] : c; }
static uint16_t *wide8(const char *str, int n, int *k, int utf) {
    const uint8_t *s = (const uint8_t *)str; if (n < 0) n = (int)strlen(str); uint16_t *w = malloc(n * 2 + 2); int m = 0;
    for (int i = 0; i < n; i++) { uint32_t c = s[i];
        if (utf && c >= 0xc2 && c < 0xf0) { int more = c >= 0xe0 ? 2 : 1, j = 1; uint32_t u = c & (0x3f >> more); while (j <= more && i + j < n && (s[i + j] & 0xc0) == 0x80) u = u << 6 | (s[i + j++] & 63); if (j > more && u >= (more == 2 ? 0x800u : 0x80u) && (u & 0xf800) != 0xd800) { w[m++] = (uint16_t)u; i += more; continue; } }
        w[m++] = cp1252((uint8_t)c); }
    w[m] = 0; *k = m; return w; }
G(GetTextExtentPoint32A, int, gdc *d, const char *s, int n, int32_t *o) { int k; uint16_t *w = wide8(s, n, &k, 1); int r = ext(d, w, k, o); free(w); return r; }
G(GetTextExtentExPointW, int, gdc *d, const uint16_t *s, int n, int mx, int32_t *fit, int32_t *dx, int32_t *o) { gobj *f = cur(d); int w = 0, k = 0, done = 0; for (int i = 0; i < n; i++) { CGGlyph g; CTFontGetGlyphsForCharacters(f->ct, &s[i], &g, 1); w += adv(f, g); if (dx) dx[i] = w; if (w <= mx && !done) k = i + 1; else done = 1; } if (fit) *fit = k; o[0] = w; o[1] = f->asc + f->desc; return 1; }
static void abc(gobj *f, CGGlyph g, int32_t *o) {
#ifdef DAISY_FREETYPE
    if (f->ftf) { int w = adv(f, g), a = 0, b = 1; pthread_mutex_lock(&g_ftm); FT_GlyphSlot s = ft_glyph(f, g, 1); if (s && s->bitmap.width) { a = s->bitmap_left; b = (int)s->bitmap.width; } pthread_mutex_unlock(&g_ftm); o[0] = a; o[1] = b; o[2] = w - a - b; return; }
#endif
    CGRect r = CTFontGetBoundingRectsForGlyphs(f->ct, kCTFontOrientationHorizontal, &g, NULL, 1); int a = floor(r.origin.x), b = ceil(r.origin.x + r.size.width) - a; if (b < 1) b = 1; o[0] = a; o[1] = b; o[2] = adv(f, g) - a - b; }
G(GetCharABCWidthsI, int, gdc *d, uint32_t first, uint32_t n, const uint16_t *gi, int32_t *o) { for (uint32_t i = 0; i < n; i++) abc(cur(d), gi ? gi[i] : first + i, o + 3 * i); return 1; }
G(GetCharABCWidthsW, int, gdc *d, uint32_t a, uint32_t z, int32_t *o) { for (uint32_t c = a; c <= z; c++) { UniChar u = c; CGGlyph g; CTFontGetGlyphsForCharacters(cur(d)->ct, &u, &g, 1); abc(cur(d), g, o + 3 * (c - a)); } return 1; }
G(GetCharABCWidthsFloatW, int, gdc *d, uint32_t a, uint32_t z, float *o) { for (uint32_t c = a; c <= z; c++) { UniChar u = c; CGGlyph g; CTFontGetGlyphsForCharacters(cur(d)->ct, &u, &g, 1); int32_t v[3]; abc(cur(d), g, v); for (int k = 0; k < 3; k++) o[3 * (c - a) + k] = v[k]; } return 1; }
G(GetCharWidth32W, int, gdc *d, uint32_t a, uint32_t z, int32_t *o) { for (uint32_t c = a; c <= z; c++) { UniChar u = c; CGGlyph g; CTFontGetGlyphsForCharacters(cur(d)->ct, &u, &g, 1); o[c - a] = adv(cur(d), g); } return 1; }
/* the A and older forms PuTTY calls: one code per character here, so the same widths */
G(GetCharWidth32A, int, gdc *d, uint32_t a, uint32_t z, int32_t *o) { for (uint32_t c = a; c <= z && c < 256; c++) w_gdi32_GetCharWidth32W(d, cp1252((uint8_t)c), cp1252((uint8_t)c), o + (c - a)); return 1; }
G(GetCharWidthA, int, gdc *d, uint32_t a, uint32_t z, int32_t *o) { return w_gdi32_GetCharWidth32A(d, a, z, o); }
G(GetCharWidthW, int, gdc *d, uint32_t a, uint32_t z, int32_t *o) { return w_gdi32_GetCharWidth32W(d, a, z, o); }
G(GetCharABCWidthsFloatA, int, gdc *d, uint32_t a, uint32_t z, float *o) { return w_gdi32_GetCharABCWidthsFloatW(d, a, z, o); }
G(GetTextExtentPointA, int, gdc *d, const char *s, int n, int32_t *o) { return w_gdi32_GetTextExtentPoint32A(d, s, n, o); }
G(GetFontData, uint32_t, gdc *d, uint32_t tag, uint32_t off, void *o, uint32_t n) { if (!tag) return ~0u; CFDataRef t = CTFontCopyTable(cur(d)->ct, __builtin_bswap32(tag), kCTFontTableOptionNoOptions); if (!t) return ~0u; uint32_t l = (uint32_t)CFDataGetLength(t), r = ~0u; if (!o) r = l; else if (off <= l) { r = n < l - off ? n : l - off; memcpy(o, CFDataGetBytePtr(t) + off, r); } CFRelease(t); return r; }
/* glyph shapes: metrics, grey bitmaps and outlines */
typedef struct { uint8_t *o, *b; uint32_t n, cap, poly; int open; CGPoint p0, p; } path;
static void put(path *q, const void *d, uint32_t n) { if (q->o && q->n + n <= q->cap) memcpy(q->o + q->n, d, n); q->n += n; }
static void fx(path *q, CGPoint p) { int32_t v[2] = {lround(p.x * 65536), lround(p.y * 65536)}; put(q, v, 8); }
static void fin(path *q) { if (q->open && q->o && q->poly + 4 <= q->cap) { uint32_t k = q->n - q->poly; memcpy(q->o + q->poly, &k, 4); } q->open = 0; }
static void walk(void *u, const CGPathElement *e) { path *q = u; uint16_t h[2]; switch (e->type) { case kCGPathElementMoveToPoint: { fin(q); q->poly = q->n; q->open = 1; uint32_t hd[2] = {0, 24}; put(q, hd, 8); fx(q, e->points[0]); q->p = q->p0 = e->points[0]; break; } case kCGPathElementAddLineToPoint: h[0] = 1; h[1] = 1; put(q, h, 4); fx(q, e->points[0]); q->p = e->points[0]; break; case kCGPathElementAddQuadCurveToPoint: h[0] = 2; h[1] = 2; put(q, h, 4); fx(q, e->points[0]); fx(q, e->points[1]); q->p = e->points[1]; break;
    case kCGPathElementAddCurveToPoint: { CGPoint a = q->p, b = e->points[0], c = e->points[1], z = e->points[2]; CGPoint m = {(a.x + 3 * b.x + 3 * c.x + z.x) / 8, (a.y + 3 * b.y + 3 * c.y + z.y) / 8}, c1 = {(-a.x + 9 * b.x + 3 * c.x - 3 * z.x / 1 + 2 * a.x - 2 * b.x + 2 * z.x) / 10, 0}; c1 = CGPointMake((3 * b.x - a.x) / 2 * 0.5 + (m.x) * 0.5, (3 * b.y - a.y) / 2 * 0.5 + m.y * 0.5); CGPoint c2 = CGPointMake((3 * c.x - z.x) / 2 * 0.5 + m.x * 0.5, (3 * c.y - z.y) / 2 * 0.5 + m.y * 0.5); h[0] = 2; h[1] = 4; put(q, h, 4); fx(q, c1); fx(q, m); fx(q, c2); fx(q, z); q->p = z; break; } default: break; } }
G(GetGlyphOutlineW, uint32_t, gdc *d, uint32_t ch, uint32_t fmt, uint8_t *gm, uint32_t cap, uint8_t *o, void *m2) { gobj *f = cur(d); CGGlyph g = ch; if (!(fmt & 0x80)) { UniChar u = ch; CTFontGetGlyphsForCharacters(f->ct, &u, &g, 1); } fmt &= 0x7f; CGRect r = CTFontGetBoundingRectsForGlyphs(f->ct, kCTFontOrientationHorizontal, &g, NULL, 1); int x0 = floor(r.origin.x), x1 = ceil(r.origin.x + r.size.width), y0 = floor(r.origin.y), y1 = ceil(r.origin.y + r.size.height); int w = x1 - x0 < 1 ? 1 : x1 - x0, h = y1 - y0 < 1 ? 1 : y1 - y0; int32_t v[4] = {w, h, x0, y1}; memcpy(gm, v, 16); int16_t c[2] = {adv(f, g), 0}; memcpy(gm + 16, c, 4);
    if (fmt == 0) return 0; if (fmt == 2) { path q = {o, 0, 0, o ? cap : 0}; CGPathRef p = CTFontCreatePathForGlyph(f->ct, g, NULL); if (p) { CGPathApply(p, &q, walk); CGPathRelease(p); } fin(&q); return q.n; }
    if (fmt == 1 || (fmt >= 4 && fmt <= 6)) { if (r.size.width <= 0) return 0; int st = fmt == 1 ? ((w + 31) / 32) * 4 : (w + 3) & ~3; if (!o) return st * h; if (cap < (uint32_t)(st * h)) return ~0u; uint8_t *b = calloc(w * h, 1); CGContextRef cx = CGBitmapContextCreate(b, w, h, 8, w, NULL, kCGImageAlphaOnly); CGPoint p = {-x0, -y0}; CTFontDrawGlyphs(f->ct, &g, &p, 1, cx); CGContextRelease(cx); int lv = fmt == 4 ? 4 : fmt == 5 ? 16 : 64; memset(o, 0, st * h); for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { uint8_t a = b[y * w + x]; if (fmt == 1) { if (a > 127) o[y * st + x / 8] |= 0x80 >> (x & 7); } else o[y * st + x] = (a * lv + 127) / 255; } free(b); return st * h; } return ~0u; }
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include "draw.h"
G(GetObjectW, int, gobj *o, int n, uint8_t *p) { if (!o || (uint64_t)o < 0x10000) return 0; if (o->kind == 4) { uint8_t l[92]; logfont(o, l); if (p) memcpy(p, l, n < 92 ? n : 92); return 92; } if (o->kind == 1) { uint8_t b[104] = {0}; int32_t v[4] = {0, o->w, abs(o->h), o->stride}; memcpy(b, v, 16); uint16_t pb[2] = {1, o->bpp}; memcpy(b + 16, pb, 4); memcpy(b + 24, &o->bits, 8); uint32_t hd[10] = {40, o->w, o->h, o->bpp << 16 | 1, 0, o->stride * abs(o->h)}; memcpy(b + 32, hd, 40); int k = n >= 104 ? 104 : 32; if (p) memcpy(p, b, n < k ? n : k); return k; } if (o->kind == 2) { uint32_t b[4] = {0, o->color, 0, 0}; if (p) memcpy(p, b, n < 16 ? n : 16); return 16; } return 0; }
G(GetCharWidthI, int, gdc *d, uint32_t first, uint32_t n, const uint16_t *gi, int32_t *o) { for (uint32_t i = 0; i < n; i++) o[i] = adv(cur(d), gi ? gi[i] : first + i); return 1; }
G(GetObjectA, int, gobj *o, int n, uint8_t *p) {   /* a font's LOGFONTA is LOGFONTW with a byte face name */
    uint8_t w[92]; int r = w_gdi32_GetObjectW(o, sizeof w, w);
    if (r != 92) return w_gdi32_GetObjectW(o, n, p);
    if (!p) return 60;
    uint8_t a[60]; memcpy(a, w, 28); for (int i = 0; i < 32; i++) { uint16_t c; memcpy(&c, w + 28 + 2 * i, 2); a[28 + i] = c < 128 ? (uint8_t)c : '?'; }
    a[59] = 0; memcpy(p, a, n < 60 ? n : 60); return n < 60 ? n : 60;
}
#ifndef DAISY_W32   /* the 32-bit runtime has its own (runtime/sys_more.c) */
/* the older form: every family, or the faces of one, through the Ex form with a LOGFONTW naming it */
G(EnumFontFamiliesW, int, gdc *d, const uint16_t *fam, WINAPI64 int (*cb)(const uint8_t *, const uint8_t *, uint32_t, int64_t), int64_t lp) {
    uint16_t lf[46] = {0}; ((uint8_t *)lf)[23] = 1;   /* lfCharSet = DEFAULT_CHARSET */
    if (fam) for (int i = 0; i < 31 && fam[i]; i++) lf[14 + i] = fam[i];
    return w_gdi32_EnumFontFamiliesExW(d, (const uint8_t *)lf, cb, lp, 0);
}
#endif
#ifdef DAISY_W32   /* 64-bit and .NET programs: gdip.m */
/* ---- GDI+ flat API, the part SumatraPDF draws its frame with: solid fills, lines and string formats over GDI */
typedef struct { gdc *dc; int own; void *img; } gpg;   /* own: a DC made for an image (img), freed with the Graphics */
typedef struct { uint32_t argb; float w; } gpb;
static uint32_t argb_ref(uint32_t c) { return (c & 0xff) << 16 | (c & 0xff00) | (c >> 16 & 0xff); }
W64(gdiplus, GdipAlloc, void *, uint64_t n) { return malloc(n ? n : 1); }
W64(gdiplus, GdipFree, void, void *p) { free(p); }
W64(gdiplus, GdipCreateFontFromLogfontA, int, void *dc, const void *lf, void **o) { if (o) *o = 0; return 6; }
W64(gdiplus, GdipCreateFromHDC, int, gdc *d, gpg **o) { if (!o) return 2; gpg *g = calloc(1, sizeof *g); g->dc = d; *o = g; return 0; }
W64(gdiplus, GdipCreateFromHWND, int, void *w, gpg **o) { if (!o) return 2; *o = calloc(1, sizeof(gpg)); return 0; }
static void gp_ungraphics(void *img);
W64(gdiplus, GdipDeleteGraphics, int, gpg *g) { if (g && g->own && g->dc) w_gdi32_DeleteDC(g->dc); if (g && g->img) gp_ungraphics(g->img); free(g); return 0; }
W64(gdiplus, GdipGetDC, int, gpg *g, gdc **d) { if (d) *d = g ? g->dc : 0; return 0; }
W64(gdiplus, GdipReleaseDC, int, gpg *g, gdc *d) { return 0; }
W64(gdiplus, GdipCreateSolidFill, int, uint32_t c, gpb **o) { if (!o) return 2; gpb *b = calloc(1, sizeof *b); b->argb = c; *o = b; return 0; }
W64(gdiplus, GdipCreatePen1, int, uint32_t c, float w, int unit, gpb **o) { if (!o) return 2; gpb *b = calloc(1, sizeof *b); b->argb = c; b->w = w; *o = b; return 0; }
W64(gdiplus, GdipDeleteBrush, int, gpb *b) { free(b); return 0; }
W64(gdiplus, GdipDeletePen, int, gpb *b) { free(b); return 0; }
W64(gdiplus, GdipFillRectangleI, int, gpg *g, gpb *b, int x, int y, int w, int h) {
    if (!g || !b || !g->dc) return 2; if ((b->argb >> 24) == 0) return 0;
    int32_t r[4] = {x, y, x + w, y + h}; gobj *br = w_gdi32_CreateSolidBrush(argb_ref(b->argb)); w_user32_FillRect(g->dc, r, br); w_gdi32_DeleteObject(br); return 0;
}
W64(gdiplus, GdipFillRectangle, int, gpg *g, gpb *b, float x, float y, float w, float h) { return w_gdiplus_GdipFillRectangleI(g, b, (int)x, (int)y, (int)(w + .5f), (int)(h + .5f)); }
W64(gdiplus, GdipDrawLineI, int, gpg *g, gpb *p, int x1, int y1, int x2, int y2) {
    if (!g || !p || !g->dc) return 2;
    gobj *pen = w_gdi32_CreatePen(0, p->w < 1 ? 1 : (int)(p->w + .5f), argb_ref(p->argb)), *old = w_gdi32_SelectObject(g->dc, pen);
    w_gdi32_MoveToEx(g->dc, x1, y1, 0); w_gdi32_LineTo(g->dc, x2, y2); w_gdi32_SelectObject(g->dc, old); w_gdi32_DeleteObject(pen); return 0;
}
W64(gdiplus, GdipDrawRectangleI, int, gpg *g, gpb *p, int x, int y, int w, int h) {
    w_gdiplus_GdipDrawLineI(g, p, x, y, x + w, y); w_gdiplus_GdipDrawLineI(g, p, x + w, y, x + w, y + h);
    w_gdiplus_GdipDrawLineI(g, p, x + w, y + h, x, y + h); return w_gdiplus_GdipDrawLineI(g, p, x, y + h, x, y);
}
/* ---- GDI+ images (WinMerge's toolbars and icons are PNGs read from resources through a memory IStream).
   An image is a 32-bit top-down DIB holding premultiplied BGRA, so GDI draws into it (GdipGetImageGraphicsContext)
   and AlphaBlend draws it out. LockBits converts to and from the format the program asks for. */
/* raw: the pixels are the caller's Scan0 memory in non-premultiplied ARGB (GDI+ draws into the program's own buffer:
   WinMerge reads its toolbar strip back out of it); they are premultiplied while a Graphics draws into them */
typedef struct { uint32_t magic; gobj *b; int w, h; uint32_t fmt; uint8_t *lk; int lx, ly, lw, lh, lst; uint32_t lfmt, lfl; int luser, raw, ng; uint8_t *top; int64_t rs; } gpimg;
#define GPIM 0x4d495047u
static gpimg *gp_new(int w, int h, uint32_t fmt) { if (w <= 0 || h <= 0 || (int64_t)w * h > (1 << 28)) return 0; gpimg *m = calloc(1, sizeof *m); m->magic = GPIM; m->w = w; m->h = h; m->fmt = fmt; m->b = bmp(w, -h, 32); m->top = m->b->bits; m->rs = (int64_t)w * 4; return m; }
static gpimg *GI(void *p) { gpimg *m = p; return m && m->magic == GPIM ? m : 0; }
static uint32_t *gp_px(gpimg *m) { return (uint32_t *)m->b->bits; }
static uint32_t *gp_row(gpimg *m, int y) { return (uint32_t *)(m->top + y * m->rs); }
static uint32_t pm(uint32_t v) { uint32_t a = v >> 24; if (a == 255) return v; uint32_t o = a << 24; for (int k = 0; k < 24; k += 8) o |= (((v >> k & 255) * a + 127) / 255) << k; return o; }
static uint32_t upm(uint32_t v) { uint32_t a = v >> 24; if (a == 255 || !a) return a ? v : 0; uint32_t o = a << 24; for (int k = 0; k < 24; k += 8) { uint32_t c = ((v >> k & 255) * 255 + a / 2) / a; o |= (c > 255 ? 255 : c) << k; } return o; }
static gpimg *gp_decode(const void *data, size_t n) {
    if (!data || !n) return 0;
    @autoreleasepool {
        NSBitmapImageRep *r = [NSBitmapImageRep imageRepWithData:[NSData dataWithBytes:data length:n]]; CGImageRef ci = r.CGImage; if (!ci) return 0;
        gpimg *m = gp_new((int)CGImageGetWidth(ci), (int)CGImageGetHeight(ci), 0x26200A); if (!m) return 0;
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef c = CGBitmapContextCreate(m->b->bits, m->w, m->h, 8, m->w * 4, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        CGColorSpaceRelease(cs); if (!c) { w_gdi32_DeleteObject(m->b); free(m); return 0; }
        CGContextSetBlendMode(c, kCGBlendModeCopy); CGContextDrawImage(c, CGRectMake(0, 0, m->w, m->h), ci); CGContextRelease(c);
        if (!CGImageGetAlphaInfo(ci) || CGImageGetAlphaInfo(ci) == kCGImageAlphaNoneSkipLast || CGImageGetAlphaInfo(ci) == kCGImageAlphaNoneSkipFirst) m->fmt = 0x22009;
        return m;
    }
}
/* a COM method of a program's object: 64-bit vtables hold pointers, 32-bit ones guest addresses */
#ifdef DAISY_W32
#define VTFN(o, i) ((void *)(uintptr_t)w32_px(((uint32_t *)(uintptr_t)w32_px(*(uint32_t *)(o)))[i]))
#else
#define VTFN(o, i) (((void **)*(void **)(o))[i])
#endif
W64(gdiplus, GdipCreateBitmapFromStream, int, void *st, gpimg **o) {   /* void *, not void **: the 32-bit entry would pass a converted copy of a pointer array */
    if (!st || !o) return 2; *o = 0; size_t n = 0, cap = 1 << 16; uint8_t *buf = malloc(cap); uint32_t *got = malloc(4);   /* both where a 32-bit program can write */
    WINAPI64 uint32_t (*rd)(void *, void *, uint32_t, uint32_t *) = VTFN(st, 3);
    for (;;) { if (n + 65536 > cap) { cap *= 2; uint8_t *q = realloc(buf, cap); if (!q) break; buf = q; } *got = 0; uint32_t hr = GCALL(uint32_t, rd, 4, (void *)st, (void *)(buf + n), (uint32_t)65536, got); n += *got; if (hr || *got < 65536) break; }
    *o = gp_decode(buf, n);
    if (!*o) fprintf(stderr, "w64: GdipCreateBitmapFromStream: %zu bytes (%02x %02x %02x %02x) did not decode\n", n, n > 0 ? buf[0] : 0, n > 1 ? buf[1] : 0, n > 2 ? buf[2] : 0, n > 3 ? buf[3] : 0);
    free(buf); free(got); return *o ? 0 : 2;   /* InvalidParameter, as GDI+ answers an undecodable stream */
}
W64(gdiplus, GdipCreateBitmapFromFile, int, const uint16_t *f, gpimg **o) {
    if (!f || !o) return 2; *o = 0; char a[1024], h[1024]; int k = 0; for (; f[k] && k < 1023; k++) a[k] = f[k] < 128 ? (char)f[k] : '?'; a[k] = 0;
    int w64_hpath(const char *, char *, int); if (!w64_hpath(a, h, sizeof h)) snprintf(h, sizeof h, "%s", a);
    NSData *d = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:h]]; if (!d) return 10;   /* FileNotFound */
    *o = gp_decode(d.bytes, d.length); return *o ? 0 : 2;
}
W64(gdiplus, GdipCreateBitmapFromScan0, int, int w, int h, int stride, uint32_t fmt, const uint8_t *bits, gpimg **o) {
    if (!o) return 2; *o = gp_new(w, h, fmt ? fmt : 0x26200A); if (!*o) return 2; gpimg *m = *o; uint32_t *px = gp_px(m);
    if (bits && (fmt == 0x26200A || fmt == 0xE200B || fmt == 0x22009) && stride && (stride < 0 ? -stride : stride) >= w * 4) {
        /* GDI+ uses the caller's memory itself: point the DIB at it (lowest row first, as a bottom-up DIB when the stride runs backwards) */
        int as = stride < 0 ? -stride : stride; uint8_t *low = stride < 0 ? (uint8_t *)bits + (int64_t)(h - 1) * stride : (uint8_t *)bits;
        if (m->b->own) free(m->b->bits); m->b->bits = low; m->b->own = 0; m->b->stride = as; m->b->h = stride < 0 ? h : -h;
        m->top = (uint8_t *)bits; m->rs = stride; m->raw = fmt == 0x26200A; return 0;
    }
    if (bits) for (int y = 0; y < h; y++) { const uint8_t *r = bits + (int64_t)y * stride; for (int x = 0; x < w; x++) {
        uint32_t v; if ((fmt >> 8 & 255) == 24) v = 0xff000000u | r[3*x+2] << 16 | r[3*x+1] << 8 | r[3*x]; else { memcpy(&v, r + 4 * x, 4); if (fmt == 0x22009) v |= 0xff000000u; else if (fmt != 0xE200B) v = pm(v); }
        px[y * w + x] = v; } }
    return 0;
}
W64(gdiplus, GdipCreateBitmapFromHBITMAP, int, gobj *hb, void *pal, gpimg **o) {
    if (!o || !OK(hb) || hb->kind != 1) return 2; *o = gp_new(abs(hb->w), abs(hb->h), 0x22009); if (!*o) return 2; gpimg *m = *o;
    uint8_t bi[44] = {0}; *(uint32_t *)bi = 40; *(int32_t *)(bi + 4) = m->w; *(int32_t *)(bi + 8) = -m->h; *(uint16_t *)(bi + 12) = 1; *(uint16_t *)(bi + 14) = 32;
    w_gdi32_GetDIBits(0, hb, 0, m->h, m->b->bits, bi, 0); uint32_t *px = gp_px(m); for (int i = 0; i < m->w * m->h; i++) px[i] |= 0xff000000u; return 0;
}
W64(gdiplus, GdipCloneBitmapAreaI, int, int x, int y, int w, int h, uint32_t fmt, gpimg *s, gpimg **o) {
    if (!GI(s) || !o || x < 0 || y < 0 || x + w > s->w || y + h > s->h) return 2; *o = gp_new(w, h, fmt ? fmt : s->fmt); if (!*o) return 2;
    for (int r = 0; r < h; r++) { const uint32_t *sp = gp_row(s, y + r) + x; uint32_t *dp = gp_row(*o, r); for (int c = 0; c < w; c++) dp[c] = s->raw && !s->ng ? pm(sp[c]) : sp[c]; } return 0;
}
W64(gdiplus, GdipCloneImage, int, gpimg *s, gpimg **o) { if (!GI(s)) return 2; return w_gdiplus_GdipCloneBitmapAreaI(0, 0, s->w, s->h, s->fmt, s, o); }
W64(gdiplus, GdipDisposeImage, int, gpimg *m) { if (!GI(m)) return 2; m->magic = 0; w_gdi32_DeleteObject(m->b); free(m->lk); free(m); return 0; }
W64(gdiplus, GdipGetImageWidth, int, gpimg *m, uint32_t *o) { if (!GI(m) || !o) return 2; *o = m->w; return 0; }
W64(gdiplus, GdipGetImageHeight, int, gpimg *m, uint32_t *o) { if (!GI(m) || !o) return 2; *o = m->h; return 0; }
W64(gdiplus, GdipGetImagePixelFormat, int, gpimg *m, uint32_t *o) { if (!GI(m) || !o) return 2; *o = m->fmt; return 0; }
W64(gdiplus, GdipGetImagePaletteSize, int, gpimg *m, int *n) { if (!GI(m) || !n) return 2; *n = 12; return 0; }   /* no palette: Flags, Count 0, one spare entry */
W64(gdiplus, GdipGetImagePalette, int, gpimg *m, uint32_t *p, int n) { if (!GI(m) || !p || n < 8) return 2; memset(p, 0, n); return 0; }
/* BitmapData (the 32-bit glue converts it to this 64-bit layout): Width, Height, Stride, PixelFormat, Scan0, Reserved */
W64(gdiplus, GdipBitmapLockBits, int, gpimg *m, const int32_t *rc, uint32_t fl, uint32_t fmt, uint8_t *bd) {
    if (!GI(m) || !bd || m->lk || m->luser) return 2; int x = rc ? rc[0] : 0, y = rc ? rc[1] : 0, w = rc ? rc[2] : m->w, h = rc ? rc[3] : m->h;
    if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > m->w || y + h > m->h) return 2;
    int bpp = (fmt >> 8 & 255) == 24 ? 3 : 4; if ((fmt >> 8 & 255) != 24 && (fmt >> 8 & 255) != 32) return 6;
    int user = (fl & 4) != 0; int st = user ? *(int32_t *)(bd + 8) : (w * bpp + 3) & ~3; uint8_t *buf = user ? *(uint8_t **)(bd + 16) : calloc((size_t)st * h, 1); if (!buf) return 3;
    if (fl & 1) for (int r = 0; r < h; r++) { uint8_t *d = buf + (int64_t)r * st; const uint32_t *sp = gp_row(m, y + r) + x;
        for (int c = 0; c < w; c++) { uint32_t v = sp[c]; if (m->raw && !m->ng) { if (fmt == 0xE200B) v = pm(v); } else if (fmt != 0xE200B) v = upm(v); if (bpp == 3) { d[3*c] = v; d[3*c+1] = v >> 8; d[3*c+2] = v >> 16; } else memcpy(d + 4 * c, &v, 4); } }
    m->lk = user ? 0 : buf; m->luser = user; m->lx = x; m->ly = y; m->lw = w; m->lh = h; m->lst = st; m->lfmt = fmt; m->lfl = fl;
    *(uint32_t *)bd = w; *(uint32_t *)(bd + 4) = h; *(int32_t *)(bd + 8) = st; *(uint32_t *)(bd + 12) = fmt; *(uint8_t **)(bd + 16) = buf; return 0;
}
W64(gdiplus, GdipBitmapUnlockBits, int, gpimg *m, uint8_t *bd) {
    if (!GI(m) || !bd || (!m->lk && !m->luser)) return 2; uint8_t *buf = *(uint8_t **)(bd + 16); int bpp = (m->lfmt >> 8 & 255) == 24 ? 3 : 4;
    if (m->lfl & 2) for (int r = 0; r < m->lh; r++) { const uint8_t *d = buf + (int64_t)r * m->lst; uint32_t *dp = gp_row(m, m->ly + r) + m->lx; int rw = m->raw && !m->ng;
        for (int c = 0; c < m->lw; c++) { uint32_t v; if (bpp == 3) v = 0xff000000u | d[3*c+2] << 16 | d[3*c+1] << 8 | d[3*c]; else { memcpy(&v, d + 4 * c, 4); if (m->lfmt == 0x22009) v |= 0xff000000u; else if (rw && m->lfmt == 0xE200B) v = upm(v); else if (!rw && m->lfmt != 0xE200B) v = pm(v); } dp[c] = v; } }
    free(m->lk); m->lk = 0; m->luser = 0; return 0;
}
W64(gdiplus, GdipGetImageGraphicsContext, int, gpimg *m, gpg **o) {
    if (!o) return 2; *o = 0; if (!GI(m)) return 2; gdc *d = w_gdi32_CreateCompatibleDC(0); w_gdi32_SelectObject(d, m->b);
    if (m->raw && !m->ng++) for (int y = 0; y < m->h; y++) { uint32_t *r = gp_row(m, y); for (int x = 0; x < m->w; x++) r[x] = pm(r[x]); }
    gpg *g = calloc(1, sizeof *g); g->dc = d; g->own = 1; g->img = m; *o = g; return 0;
}
W64(gdiplus, GdipDrawImageRectRectI, int, gpg *g, gpimg *m, int dx, int dy, int dw, int dh, int sx, int sy, int sw, int sh, int unit, void *attr, void *cb, void *cbd) {
    if (!g || !g->dc || !GI(m)) return 2; if (dw <= 0 || dh <= 0 || sw <= 0 || sh <= 0) return 0;
    gpimg *c = 0; if (m->raw && !m->ng) { if (w_gdiplus_GdipCloneImage(m, &c)) return 3; m = c; }
    gdc *s = w_gdi32_CreateCompatibleDC(0); w_gdi32_SelectObject(s, m->b); ablend(g->dc, dx, dy, dw, dh, s, sx, sy, sw, sh, 0x01ff0000u); w_gdi32_DeleteDC(s);
    if (c) w_gdiplus_GdipDisposeImage(c); return 0;
}
W64(gdiplus, GdipDrawImageRectI, int, gpg *g, gpimg *m, int x, int y, int w, int h) { if (!GI(m)) return 2; return w_gdiplus_GdipDrawImageRectRectI(g, m, x, y, w, h, 0, 0, m->w, m->h, 2, 0, 0, 0); }
W64(gdiplus, GdipDrawImageI, int, gpg *g, gpimg *m, int x, int y) { if (!GI(m)) return 2; return w_gdiplus_GdipDrawImageRectI(g, m, x, y, m->w, m->h); }
#ifndef DAISY_W32   /* reads 64-bit COM vtables and structs; the 32-bit layer answers NotImplemented */
/* encoders: PNG, BMP, JPEG, GIF, TIFF through ImageIO-backed NSBitmapImageRep. ImageCodecInfo is 104 bytes on x64. */
static const struct { uint8_t last; const char *mime, *ext; int type; } g_enc[] = { {0x06, "image/png", "*.PNG", 4}, {0x00, "image/bmp", "*.BMP;*.DIB", 1}, {0x01, "image/jpeg", "*.JPG;*.JPEG", 3}, {0x02, "image/gif", "*.GIF", 2}, {0x05, "image/tiff", "*.TIF;*.TIFF", 0} };
static const uint8_t g_encclsid[16] = {0x06, 0xf4, 0x7c, 0x55, 0x04, 0x1a, 0xd3, 0x11, 0x9a, 0x73, 0x00, 0x00, 0xf8, 0x1e, 0xf3, 0x2e};   /* {557CF40x-1A04-11D3-9A73-0000F81EF32E} */
W64(gdiplus, GdipGetImageEncodersSize, int, uint32_t *n, uint32_t *sz) { if (!n || !sz) return 2; *n = 5; *sz = 5 * 104 + 5 * 64; return 0; }
W64(gdiplus, GdipGetImageEncoders, int, uint32_t n, uint32_t sz, uint8_t *o) {
    if (!o || n < 5 || sz < 5 * 104 + 5 * 64) return 2; memset(o, 0, sz); uint16_t *str = (uint16_t *)(o + 5 * 104);
    for (int i = 0; i < 5; i++) { uint8_t *e = o + i * 104; memcpy(e, g_encclsid, 16); e[0] = g_enc[i].last;   /* Data1 low byte: 0x00 BMP .. 0x06 PNG */
        uint16_t *mime = str + i * 32, *ext = mime + 16; for (int k = 0; g_enc[i].mime[k] && k < 15; k++) mime[k] = g_enc[i].mime[k]; for (int k = 0; g_enc[i].ext[k] && k < 15; k++) ext[k] = g_enc[i].ext[k];
        *(uint16_t **)(e + 56) = ext; *(uint16_t **)(e + 64) = mime; *(uint32_t *)(e + 72) = 0x10007; *(uint32_t *)(e + 76) = 1; }   /* Encoder|SupportBitmap|Builtin */
    return 0;
}
W64(gdiplus, GdipSaveImageToStream, int, gpimg *m, void **st, const uint8_t *clsid, const void *params) {
    if (!GI(m) || !st || !clsid || memcmp(clsid + 1, g_encclsid + 1, 15)) return 2; int t = -1; for (int i = 0; i < 5; i++) if (clsid[0] == g_enc[i].last) t = g_enc[i].type; if (t < 0) return 2;
    @autoreleasepool {
        NSBitmapImageRep *r = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:0 pixelsWide:m->w pixelsHigh:m->h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bitmapFormat:NSBitmapFormatAlphaNonpremultiplied bytesPerRow:m->w * 4 bitsPerPixel:32] autorelease];
        uint8_t *d = r.bitmapData; for (int y = 0, i = 0; y < m->h; y++) { const uint32_t *row = gp_row(m, y); for (int x = 0; x < m->w; x++, i++) { uint32_t v = m->raw && !m->ng ? row[x] : upm(row[x]); d[4*i] = v >> 16; d[4*i+1] = v >> 8; d[4*i+2] = v; d[4*i+3] = v >> 24; } }
        NSData *out = [r representationUsingType:(NSBitmapImageFileType)t properties:@{}]; if (!out) return 7;   /* Win32Error */
        WINAPI64 uint32_t (*wr)(void *, const void *, uint32_t, uint32_t *) = ((void **)*st)[4]; uint32_t put = 0;
        return GCALL(uint32_t, wr, 4, (void *)st, out.bytes, (uint32_t)out.length, &put) ? 7 : 0;
    }
}
#endif
W64(gdiplus, GdiplusShutdown, void, uint64_t tok) { (void)tok; }
#ifdef DAISY_W32
/* 64-bit programs get this from pro.c. Input: version, debug callback, SuppressBackgroundThread, SuppressExternalCodecs. */
W64(gdiplus, GdiplusStartup, int, uint32_t *tok, const uint32_t *in, uint32_t *out) {
    if (!tok || !in) return 2; *tok = 1; if (in[0] < 1 || in[0] > 3) return 4;   /* UnsupportedGdiplusVersion */
    if (out && in[2]) { out[0] = out[1] = 0; fprintf(stderr, "w64: GdiplusStartup without a background thread: no notification hooks\n"); } return 0;
}
#endif
static void gp_ungraphics(void *img) { gpimg *m = GI(img); if (m && m->raw && m->ng && !--m->ng) for (int y = 0; y < m->h; y++) { uint32_t *r = gp_row(m, y); for (int x = 0; x < m->w; x++) r[x] = upm(r[x]); } }
/* ---- GDI+ paths, flattened to points and drawn with GDI Polygon / Polyline (WinMerge's rounded tabs and arrows) */
typedef struct { int fill, n, cap, nf, fcap, open; int32_t *pt; int *fs; uint8_t *fc; } gppath;
static void pa_pt(gppath *p, float x, float y, int newfig) {
    if (newfig || p->open) { if (p->nf == p->fcap) { p->fcap = p->fcap ? p->fcap * 2 : 8; p->fs = realloc(p->fs, p->fcap * sizeof *p->fs); p->fc = realloc(p->fc, p->fcap); } p->fs[p->nf] = p->n; p->fc[p->nf++] = 0; p->open = 0; }
    if (p->n == p->cap) { p->cap = p->cap ? p->cap * 2 : 64; p->pt = realloc(p->pt, p->cap * 8); }
    p->pt[2 * p->n] = (int32_t)lroundf(x); p->pt[2 * p->n + 1] = (int32_t)lroundf(y); p->n++;
}
W64(gdiplus, GdipCreatePath, int, int fill, gppath **o) { if (!o) return 2; gppath *p = calloc(1, sizeof *p); p->fill = fill; p->open = 1; *o = p; return 0; }
W64(gdiplus, GdipDeletePath, int, gppath *p) { if (!p) return 2; free(p->pt); free(p->fs); free(p->fc); free(p); return 0; }
W64(gdiplus, GdipStartPathFigure, int, gppath *p) { if (!p) return 2; p->open = 1; return 0; }
W64(gdiplus, GdipClosePathFigure, int, gppath *p) { if (!p) return 2; if (p->nf) p->fc[p->nf - 1] = 1; p->open = 1; return 0; }
W64(gdiplus, GdipAddPathLineI, int, gppath *p, int x1, int y1, int x2, int y2) { if (!p) return 2; pa_pt(p, x1, y1, 0); pa_pt(p, x2, y2, 0); return 0; }
W64(gdiplus, GdipAddPathArcI, int, gppath *p, int x, int y, int w, int h, float a0, float sw) {
    if (!p) return 2; float cx = x + w / 2.f, cy = y + h / 2.f, rx = w / 2.f, ry = h / 2.f; int k = (int)(fabsf(sw) / 6) + 2;
    for (int i = 0; i <= k; i++) { float a = (a0 + sw * i / k) * (float)M_PI / 180; pa_pt(p, cx + rx * cosf(a), cy + ry * sinf(a), 0); } return 0;
}
static void bez(gppath *p, float x1, float y1, float x2, float y2, float x3, float y3, float x4, float y4) {
    for (int i = 0; i <= 16; i++) { float t = i / 16.f, u = 1 - t; pa_pt(p, u*u*u*x1 + 3*u*u*t*x2 + 3*u*t*t*x3 + t*t*t*x4, u*u*u*y1 + 3*u*u*t*y2 + 3*u*t*t*y3 + t*t*t*y4, 0); }
}
W64(gdiplus, GdipAddPathBezierI, int, gppath *p, int x1, int y1, int x2, int y2, int x3, int y3, int x4, int y4) { if (!p) return 2; bez(p, x1, y1, x2, y2, x3, y3, x4, y4); return 0; }
static gobj *gp_gdipen(gpb *b) { return w_gdi32_CreatePen(0, b->w < 1 ? 1 : (int)(b->w + .5f), argb_ref(b->argb)); }
W64(gdiplus, GdipFillPath, int, gpg *g, gpb *b, gppath *p) {
    if (!g || !g->dc || !b || !p) return 2; if (!(b->argb >> 24)) return 0;
    gobj *br = w_gdi32_CreateSolidBrush(argb_ref(b->argb)), *ob = w_gdi32_SelectObject(g->dc, br), *op = w_gdi32_SelectObject(g->dc, w_gdi32_GetStockObject(8));   /* NULL_PEN */
    for (int f = 0; f < p->nf; f++) { int s0 = p->fs[f], e = f + 1 < p->nf ? p->fs[f + 1] : p->n; if (e - s0 >= 3) w_gdi32_Polygon(g->dc, p->pt + 2 * s0, e - s0); }
    w_gdi32_SelectObject(g->dc, op); w_gdi32_SelectObject(g->dc, ob); w_gdi32_DeleteObject(br); return 0;
}
static void gp_lines(gpg *g, gpb *pen, const int32_t *pt, int n, int closed) {
    gobj *pe = gp_gdipen(pen), *op = w_gdi32_SelectObject(g->dc, pe); w_gdi32_Polyline(g->dc, pt, n);
    if (closed && n > 2) { int32_t q[4] = {pt[2 * n - 2], pt[2 * n - 1], pt[0], pt[1]}; w_gdi32_Polyline(g->dc, q, 2); }
    w_gdi32_SelectObject(g->dc, op); w_gdi32_DeleteObject(pe);
}
W64(gdiplus, GdipDrawPath, int, gpg *g, gpb *pen, gppath *p) {
    if (!g || !g->dc || !pen || !p) return 2; if (!(pen->argb >> 24)) return 0;
    for (int f = 0; f < p->nf; f++) { int s0 = p->fs[f], e = f + 1 < p->nf ? p->fs[f + 1] : p->n; if (e - s0 >= 2) gp_lines(g, pen, p->pt + 2 * s0, e - s0, p->fc[f]); } return 0;
}
W64(gdiplus, GdipDrawLinesI, int, gpg *g, gpb *pen, const int32_t *pt, int n) { if (!g || !g->dc || !pen || !pt) return 2; if (n >= 2 && pen->argb >> 24) gp_lines(g, pen, pt, n, 0); return 0; }
W64(gdiplus, GdipDrawBezierI, int, gpg *g, gpb *pen, int x1, int y1, int x2, int y2, int x3, int y3, int x4, int y4) {
    if (!g || !g->dc || !pen) return 2; gppath p = {0}; p.open = 1; bez(&p, x1, y1, x2, y2, x3, y3, x4, y4); if (pen->argb >> 24) gp_lines(g, pen, p.pt, p.n, 0); free(p.pt); free(p.fs); free(p.fc); return 0;
}
W64(gdiplus, GdipDrawLine, int, gpg *g, gpb *pen, float x1, float y1, float x2, float y2) { return w_gdiplus_GdipDrawLineI(g, pen, (int)lroundf(x1), (int)lroundf(y1), (int)lroundf(x2), (int)lroundf(y2)); }
W64(gdiplus, GdipCloneBrush, int, gpb *b, gpb **o) { if (!b || !o) return 2; *o = malloc(sizeof **o); **o = *b; return 0; }
/* rendering hints change nothing GDI draws */
W64(gdiplus, GdipSetCompositingMode, int, gpg *g, int m) { return 0; }
W64(gdiplus, GdipSetCompositingQuality, int, gpg *g, int m) { return 0; }
W64(gdiplus, GdipSetPageUnit, int, gpg *g, int m) { return 0; }
W64(gdiplus, GdipSetSmoothingMode, int, gpg *g, int m) { return 0; }
W64(gdiplus, GdipSetTextRenderingHint, int, gpg *g, int m) { return 0; }
W64(gdiplus, GdipSetPixelOffsetMode, int, gpg *g, int m) { return 0; }
W64(gdiplus, GdipSetInterpolationMode, int, gpg *g, int m) { return 0; }
typedef struct { int flags, align, line, trim; } gpsf;
W64(gdiplus, GdipStringFormatGetGenericDefault, int, gpsf **o) { static gpsf d; if (o) *o = &d; return 0; }
W64(gdiplus, GdipStringFormatGetGenericTypographic, int, gpsf **o) { static gpsf d; if (o) *o = &d; return 0; }
W64(gdiplus, GdipCreateStringFormat, int, int fl, uint16_t lang, gpsf **o) { if (!o) return 2; *o = calloc(1, sizeof(gpsf)); (*o)->flags = fl; return 0; }
W64(gdiplus, GdipCloneStringFormat, int, gpsf *f, gpsf **o) { if (!o) return 2; *o = malloc(sizeof(gpsf)); if (f) **o = *f; else memset(*o, 0, sizeof(gpsf)); return 0; }
W64(gdiplus, GdipDeleteStringFormat, int, gpsf *f) { return 0; }   /* the generic defaults are static: freeing one would break the next */
W64(gdiplus, GdipSetStringFormatFlags, int, gpsf *f, int v) { if (f) f->flags = v; return 0; }
W64(gdiplus, GdipSetStringFormatAlign, int, gpsf *f, int v) { if (f) f->align = v; return 0; }
W64(gdiplus, GdipSetStringFormatLineAlign, int, gpsf *f, int v) { if (f) f->line = v; return 0; }
W64(gdiplus, GdipSetStringFormatTrimming, int, gpsf *f, int v) { if (f) f->trim = v; return 0; }
typedef struct { gobj *f; } gpf;
W64(gdiplus, GdipCreateFontFromDC, int, gdc *d, gpf **o) { if (!o) return 2; gpf *f = calloc(1, sizeof *f); f->f = d ? w_gdi32_GetCurrentObject(d, 6) : 0; *o = f; return 0; }
W64(gdiplus, GdipDeleteFont, int, gpf *f) { free(f); return 0; }
#endif   /* DAISY_W32: the 32-bit GDI+ */
