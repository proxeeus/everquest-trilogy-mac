/* A full-screen DirectDraw 7 program in each size named on its command line: what the game does when its resolution
   changes, without the game. Draws one-pixel lines, coloured corners and a cross under the pointer. */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
typedef unsigned int U; typedef void *H;
#define VT(o,i) ((*(void***)(o))[i])
static void say(const char *f, ...) { va_list a; va_start(a, f); vfprintf(stderr, f, a); va_end(a); fflush(stderr); }
static int mx = -1, my = -1, sized; static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l) { if (m == WM_MOUSEMOVE) { mx = (short)LOWORD(l); my = (short)HIWORD(l); } if (m == WM_SIZE) sized = (int)l; if (m == WM_CLOSE) { say("closed\n"); ExitProcess(0); } return DefWindowProcA(h, m, w, l); }
static void pump(void) { MSG m; while (PeekMessageA(&m, 0, 0, 0, 1)) DispatchMessageA(&m); }
static HRESULT WINAPI each(U *d, int *n) { if (d[21] == 32) { say(" %ux%u", d[3], d[2]); ++*n; } return 1; }
int main(int argc, char **argv) {
  static const GUID I7 = {0x15e65ec0, 0x3b9c, 0x11d2, {0xb9, 0x2f, 0, 0x60, 0x97, 0x97, 0xea, 0x5b}};
  HRESULT (WINAPI *make)(H, H*, const GUID*, H) = (void*)GetProcAddress(LoadLibraryA("ddraw.dll"), "DirectDrawCreateEx"); H d = 0; say("DirectDraw %lx\n", make(0, &d, &I7, 0));
  WNDCLASSA c = {0}; c.lpfnWndProc = proc; c.lpszClassName = "modes"; RegisterClassA(&c); HWND w = CreateWindowExA(0, "modes", "Resolution test", WS_POPUP | WS_VISIBLE, 0, 0, 640, 480, 0, 0, 0, 0); ShowCursor(0);
  say(" cooperative %lx;", ((HRESULT(WINAPI*)(H, HWND, U))VT(d, 20))(d, w, 0x11)); int n = 0; ((HRESULT(WINAPI*)(H, U, U*, H, H))VT(d, 8))(d, 0, 0, &n, each); say(" (%d modes)\n", n);
  int secs = argc > 1 ? atoi(argv[1]) : 2, bad = 0;
  for (int k = 2; k < argc; k++) { int W = 0, Hh = 0; sscanf(argv[k], "%dx%d", &W, &Hh); HRESULT r = ((HRESULT(WINAPI*)(H, U, U, U, U, U))VT(d, 21))(d, W, Hh, 32, 0, 0);
    U s[31] = {124, 0x21, 0, 0, 0, 1}; s[26] = 0x218 | 0x20; H p = 0, b = 0; HRESULT r2 = ((HRESULT(WINAPI*)(H, U*, H*, H))VT(d, 6))(d, s, &p, 0); U caps[4] = {4}; if (p) ((HRESULT(WINAPI*)(H, U*, H*))VT(p, 12))(p, caps, &b);
    pump(); RECT rc; GetClientRect(w, &rc); say("mode %dx%d: set %lx surface %lx client %ldx%ld metrics %dx%d", W, Hh, r, r2, rc.right, rc.bottom, GetSystemMetrics(0), GetSystemMetrics(1)); if (!b) { say(" NO BACK BUFFER\n"); bad++; continue; } if (rc.right != W || rc.bottom != Hh || GetSystemMetrics(0) != W) bad++;
    /* the pointer goes where it is sent, in the mode's own pixels, at each corner and the middle */
    int at[5][2] = {{0, 0}, {W - 1, 0}, {0, Hh - 1}, {W - 1, Hh - 1}, {W / 2, Hh / 2}}, worst = 0; for (int i = 0; i < 5; i++) { SetCursorPos(at[i][0], at[i][1]); for (int j = 0; j < 3; j++) { pump(); Sleep(10); } POINT q; GetCursorPos(&q); int e = abs(q.x - at[i][0]) > abs(q.y - at[i][1]) ? abs(q.x - at[i][0]) : abs(q.y - at[i][1]); if (e > worst) worst = e; } say("; pointer off by at most %d\n", worst); if (worst > 3) bad++;
    DWORD t0 = GetTickCount(); int f = 0; while (GetTickCount() - t0 < (DWORD)secs * 1000) { pump(); U l[31] = {124}; if (((HRESULT(WINAPI*)(H, H, U*, U, H))VT(b, 25))(b, 0, l, 1, 0)) break; U pitch = l[4] / 4, *x = (U*)l[9]; POINT q; GetCursorPos(&q);
      /* the whole picture into each of the buffers once, then only where the cross was and is: the rate is the showing's */
      static POINT was[4]; int part = f >= 4, y0 = 0, y1 = Hh, z0 = 0, z1 = W; if (part) { POINT o = was[f & 1]; y0 = min(o.y, q.y) - 13; y1 = max(o.y, q.y) + 14; z0 = min(o.x, q.x) - 13; z1 = max(o.x, q.x) + 14; if (y0 < 0) y0 = 0; if (z0 < 0) z0 = 0; if (y1 > Hh) y1 = Hh; if (z1 > W) z1 = W; } was[f & 1] = q;
      for (int y = y0; y < y1; y++) for (int z = z0; z < z1; z++) { U v = (y / 64 + z / 64) & 1 ? 0x303848 : 0x202830; if (y < 64 && z < 64) v = z & 1 ? 0xffffff : 0; if (y < 40 && z >= W - 40) v = 0xff3030; if (y >= Hh - 40 && z < 40) v = 0x30ff30; if (y >= Hh - 40 && z >= W - 40) v = 0x4040ff; if (!y || !z || y == Hh - 1 || z == W - 1) v = 0xffff00; if ((abs(z - q.x) < 12 && y == q.y) || (abs(y - q.y) < 12 && z == q.x)) v = 0xffffff; x[y * pitch + z] = v; }
      ((HRESULT(WINAPI*)(H, H))VT(b, 32))(b, 0); ((HRESULT(WINAPI*)(H, H, U))VT(p, 11))(p, 0, 1); f++; } say("  %d frames a second\n", f / (secs ? secs : 1));
    ((U(WINAPI*)(H))VT(p, 2))(p); }
  say(bad ? "FAILED: %d\n" : "PASS\n", bad); ExitProcess(bad); }
