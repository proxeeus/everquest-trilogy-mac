/* Play one of the game's music files to its end and listen on: what still sounds after it is done is a stuck note. */
#include <windows.h>
#include <stdio.h>
typedef void *H; static void say(const char *f, ...) { va_list a; va_start(a, f); vfprintf(stderr, f, a); va_end(a); fflush(stderr); }
int WINAPI WinMain(HINSTANCE a, HINSTANCE b, LPSTR cl, int d) {
  HMODULE m = LoadLibraryA("mss32.dll");
#define G(t, n, b, a) t (WINAPI *n) a = (void*)GetProcAddress(m, "_AIL_" #n "@" #b); if (!n) { say("no " #n "\n"); return 1; }
  G(int, startup, 0, (void)) G(int, set_preference, 8, (unsigned, int)) G(int, waveOutOpen, 16, (H*, H*, int, H)) G(int, midiOutOpen, 12, (H*, H*, int)) G(H, DLS_open, 28, (H, H, const char*, unsigned, unsigned, int, int)) G(H, file_read, 8, (const char*, H)) G(H, DLS_load_memory, 12, (H, H, unsigned)) G(H, allocate_sequence_handle, 4, (H)) G(int, init_sequence, 12, (H, H, int)) G(void, start_sequence, 4, (H)) G(int, sequence_status, 4, (H)) G(void, set_sequence_loop_count, 8, (H, int)) G(void, end_sequence, 4, (H))
  startup(); int pr[][2] = {{0xf,0},{0x21,1},{0x1b,1},{1,11},{2,0x80},{0x19,1},{0x28,0x10000},{0x14,0x78},{0x18,10},{0x1c,1},{0x12,1},{0x15,32}}; for (int i = 0; i < 12; i++) set_preference(pr[i][0], pr[i][1]);
  PCMWAVEFORMAT w = {{1, 2, 22050, 88200, 4}, 16}; H dig = 0, mid = 0; waveOutOpen(&dig, 0, -1, &w); midiOutOpen(&mid, 0, -2); H dls = DLS_open(mid, dig, 0, 0, 22050, 16, 2); DLS_load_memory(dls, file_read("synthusr.dls", 0), 0);
  char f[64] = "damage1.xmi"; int n = 0; while (*cl == ' ') cl++; if (*cl) { sscanf(cl, "%60s %d", f, &n); } H s = allocate_sequence_handle(mid); say("SEQ %s number %d init %d\n", f, n, init_sequence(s, file_read(f, 0), n)); set_sequence_loop_count(s, 1); DWORD t = GetTickCount(); start_sequence(s); int st, k = 0; while ((st = sequence_status(s)) == 4 && GetTickCount() - t < 20000) Sleep(20); say("SEQ ended: status %d after %lu ms\n", st, GetTickCount() - t); if (st == 4) { end_sequence(s); say("SEQ stopped by hand\n"); } Sleep(6000); say("SEQ six seconds later\n"); ExitProcess(0); }
