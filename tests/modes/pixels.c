/* 2D drawing on DirectDraw surfaces, pixel by pixel, with no window: text and fills through GetDC, copies that leave
   out a colour, colour fills. In 32 bits (GDI draws on the surface itself) and 16 bits (through a copy). */
#include <windows.h>
#include <stdio.h>
typedef unsigned int U; typedef void *H;
#define VT(o,i) ((*(void***)(o))[i])
static int bad; static void is(const char *what, U got, U want) { if (got != want) bad++; fprintf(stderr, "%s %-42s %06x%s", got == want ? "ok  " : "FAIL", what, got, got == want ? "\n" : ""); if (got != want) fprintf(stderr, " want %06x\n", want); }
static U lock(H s, U *pitch) { U l[31] = {124}; ((HRESULT(WINAPI*)(H, H, U*, U, H))VT(s, 25))(s, 0, l, 1, 0); *pitch = l[4]; return l[9]; } static void unlock(H s) { ((HRESULT(WINAPI*)(H, H))VT(s, 32))(s, 0); }
static U px(H s, int b, int x, int y) { U p, a = lock(s, &p), v = b == 32 ? *(U*)(a + y * p + x * 4) : *(unsigned short*)(a + y * p + x * 2); unlock(s); return v; }
static H make(H d, int w, int h, int b) { U s[31] = {124, 0x1007, h, w}; s[18] = 32; s[19] = 0x40; s[21] = b; if (b == 32) { s[22] = 0xff0000; s[23] = 0xff00; s[24] = 0xff; } else { s[22] = 0xf800; s[23] = 0x7e0; s[24] = 0x1f; } s[26] = 0x40; H p = 0; HRESULT r = ((HRESULT(WINAPI*)(H, U*, H*, H))VT(d, 6))(d, s, &p, 0); if (r) fprintf(stderr, "surface %lx\n", r); return p; }
int main(void) {
  static const GUID I7 = {0x15e65ec0, 0x3b9c, 0x11d2, {0xb9, 0x2f, 0, 0x60, 0x97, 0x97, 0xea, 0x5b}}; HRESULT (WINAPI *mk)(H, H*, const GUID*, H) = (void*)GetProcAddress(LoadLibraryA("ddraw.dll"), "DirectDrawCreateEx"); H d = 0; mk(0, &d, &I7, 0); ((HRESULT(WINAPI*)(H, HWND, U))VT(d, 20))(d, 0, 8);
  for (int b = 32; b >= 16; b -= 16) { fprintf(stderr, "-- %d bits\n", b); H a = make(d, 200, 60, b), k = make(d, 200, 60, b); U fx[25] = {100}, red = b == 32 ? 0xff0000 : 0xf800, blue = b == 32 ? 0xff : 0x1f, key = b == 32 ? 0xff00ff : 0xf81f, white = b == 32 ? 0xffffff : 0xffff;
    #define FILL(s, r, c) (fx[20] = (c), ((HRESULT(WINAPI*)(H, RECT*, H, RECT*, U, U*))VT(s, 5))(s, r, 0, 0, 0x400, fx))
    FILL(a, 0, blue); is("fill, last pixel", px(a, b, 199, 59), blue); RECT r = {10, 10, 20, 20}; FILL(a, &r, red); is("fill in a rectangle", px(a, b, 19, 19), red); is("just outside it", px(a, b, 20, 19), blue); is("above it", px(a, b, 10, 9), blue);
    HDC dc = 0; HRESULT g = ((HRESULT(WINAPI*)(H, HDC*))VT(a, 17))(a, &dc); is("GetDC", g, 0); is("GDI sees the surface (red)", GetPixel(dc, 12, 12), 0x0000ff); is("GDI sees the surface (blue)", GetPixel(dc, 30, 12), 0xff0000);
    RECT q = {50, 20, 60, 30}; HBRUSH w = CreateSolidBrush(0xffffff); FillRect(dc, &q, w); SetBkMode(dc, 1); SetTextColor(dc, 0xffffff); SelectObject(dc, CreateFontA(16, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 3, 0, "Arial")); TextOutA(dc, 100, 20, "HHHH", 4); ((HRESULT(WINAPI*)(H, HDC))VT(a, 26))(a, dc);
    is("GDI's fill is on the surface", px(a, b, 59, 29), white); is("and only there", px(a, b, 60, 29), blue); int ink = 0, other = 0; for (int y = 15; y < 50; y++) for (int x = 98; x < 190; x++) { U v = px(a, b, x, y); if (v == white) ink++; else if (v != blue) other++; } is("text drew something", ink > 40, 1); is("text in no other colour", other, 0);
    g = ((HRESULT(WINAPI*)(H, HDC*))VT(a, 17))(a, &dc); is("a second GetDC sees the first's drawing", GetPixel(dc, 55, 25), 0xffffff); ((HRESULT(WINAPI*)(H, HDC))VT(a, 26))(a, dc);
    FILL(k, 0, key); FILL(k, &r, red); U ck[2] = {key, key}; ((HRESULT(WINAPI*)(H, U, U*))VT(k, 29))(k, 8, ck); FILL(a, 0, blue); ((HRESULT(WINAPI*)(H, RECT*, H, RECT*, U, U*))VT(a, 5))(a, 0, k, 0, 0x8000, 0); is("keyed copy: the picture", px(a, b, 15, 15), red); is("keyed copy: the colour left out", px(a, b, 30, 15), blue);
    /* as EverQuest writes a name: GDI text on the see-through colour, copied without it */
    FILL(a, 0, blue); g = ((HRESULT(WINAPI*)(H, HDC*))VT(k, 17))(k, &dc); RECT all = {0, 0, 200, 60}; FillRect(dc, &all, CreateSolidBrush(0xff00ff)); SetBkColor(dc, 0xff00ff); SetTextColor(dc, 0xffffff); SelectObject(dc, CreateFontA(16, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 3, 0, "Arial")); TextOutA(dc, 100, 20, "HHHH", 4); ((HRESULT(WINAPI*)(H, HDC))VT(k, 26))(k, dc);
    is("GDI's background is the see-through colour", px(k, b, 5, 5), key); ((HRESULT(WINAPI*)(H, RECT*, H, RECT*, U, U*))VT(a, 5))(a, 0, k, 0, 0x8000, 0); ink = other = 0; for (int y = 0; y < 60; y++) for (int x = 0; x < 200; x++) { U v = px(a, b, x, y); if (v == white) ink++; else if (v != blue) other++; } is("a name copied: letters", ink > 40, 1); is("a name copied: nothing of its background", other, 0);
    FILL(k, 0, key); FILL(k, &r, red);
    RECT t = {-5, -5, 15, 15}, z = {5, 5, 25, 25}; FILL(a, 0, blue); ((HRESULT(WINAPI*)(H, RECT*, H, RECT*, U, U*))VT(a, 5))(a, &t, k, &z, 0x8000, 0); is("keyed copy over the edge", px(a, b, 0, 0), red); is("its far side", px(a, b, 10, 10), blue); }
  fprintf(stderr, bad ? "FAILED: %d\n" : "PASS\n", bad); ExitProcess(bad); }
