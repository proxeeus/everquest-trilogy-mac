/* Windows functions of the 16-bit heritage that programs from before 2002 still call: OpenFile and _lopen's family,
   the A forms of the .ini writers, and a few GDI and system questions (EverQuest, 2001). */
#include "pe2.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

static pe2_fn k32(const char *n) { return pe2_native_fn("kernel32.dll", n); }
static uint32_t call(const char *fn, const uint32_t *v, uint32_t n) { pe2_fn f = k32(fn); uint32_t a[8] = {0}; if (!f) return 0; memcpy(a, v, 4 * n); return (uint32_t)f(a); }
/* is this path one of the program's own loaded modules? Windows keeps a running program's file from being written */
static int running(const char *p) { const char *b = p; for (const char *q = p; *q; q++) if (*q == '\\' || *q == '/') b = q + 1; return !strcasecmp(b, pe2_program_exe); }

#define HFILE_ERROR 0xffffffffu
static uint32_t open_mode(uint32_t name, uint32_t mode, uint32_t create) {
    uint32_t acc = (mode & 3) == 0 ? 0x80000000u : (mode & 3) == 1 ? 0x40000000u : 0xC0000000u;
    if ((acc & 0x40000000u) && running(P(name))) { set_last_error(32); return HFILE_ERROR; }   /* ERROR_SHARING_VIOLATION */
    uint32_t v[7] = {name, acc, 3, 0, create, 0x80, 0}; return call("CreateFileA", v, 7);
}
/* EverQuest opens its own running .exe for writing to see whether it was tampered with: that has to fail */
NATIVE(kernel32, OpenFile, 3) {
    const char *name = P(a[0]); uint8_t *of = P(a[1]); uint32_t st = a[2]; if (!name) { set_last_error(87); return HFILE_ERROR; }
    if (of && !(st & 0x8000)) { memset(of, 0, 136); of[0] = 136; of[1] = 1; uint32_t v[4] = {a[0], 128, A32(of + 8), 0}; if (!call("GetFullPathNameA", v, 4)) snprintf((char *)of + 8, 128, "%s", name); }
    if (st & 0x100) return 0;                                           /* OF_PARSE */
    uint32_t nm = (st & 0x8000) && of ? A32(of + 8) : a[0], r;          /* OF_REOPEN */
    if (st & 0x200) { uint32_t v[1] = {nm}; r = call("DeleteFileA", v, 1) ? 1 : HFILE_ERROR; }   /* OF_DELETE */
    else { r = open_mode(nm, st, (st & 0x1000) ? 2 : 3); if (r != HFILE_ERROR && (st & 0x4000)) { uint32_t v[1] = {r}; call("CloseHandle", v, 1); } }   /* OF_CREATE, OF_EXIST */
    if (r == HFILE_ERROR && of) { uint16_t e = (uint16_t)*teb32(TEB_LASTERR); memcpy(of + 2, &e, 2); }
    return r;
}
NATIVE(kernel32, _lopen, 2) { return a[0] ? open_mode(a[0], a[1], 3) : HFILE_ERROR; }
NATIVE(kernel32, _lcreat, 2) { return a[0] ? open_mode(a[0], 2, 2) : HFILE_ERROR; }
NATIVE(kernel32, _lclose, 1) { return call("CloseHandle", a, 1) ? 0 : HFILE_ERROR; }
static uint32_t lio(const char *fn, uint32_t *a) { uint32_t *n = lo_alloc(4, 1), v[5] = {a[0], a[1], a[2], A32(n), 0}, r = call(fn, v, 5) ? *n : HFILE_ERROR; lo_free(n); return r; }
NATIVE(kernel32, _lread, 3) { return lio("ReadFile", a); }
NATIVE(kernel32, _hread, 3) { return lio("ReadFile", a); }
NATIVE(kernel32, _lwrite, 3) { return lio("WriteFile", a); }
NATIVE(kernel32, _hwrite, 3) { return lio("WriteFile", a); }
NATIVE(kernel32, _llseek, 3) { uint32_t v[4] = {a[0], a[1], 0, a[2]}; return call("SetFilePointer", v, 4); }

static uint32_t wide(uint32_t s) { if (!s) return 0; const uint8_t *c = P(s); size_t n = strlen((const char *)c); uint16_t *w = lo_alloc((uint32_t)(2 * n + 2), 1); for (size_t i = 0; i < n; i++) w[i] = c[i]; return A32(w); }
NATIVE(kernel32, WritePrivateProfileStringA, 4) {
    uint32_t v[4]; for (int i = 0; i < 4; i++) v[i] = wide(a[i]);
    uint32_t r = call("WritePrivateProfileStringW", v, 4); for (int i = 0; i < 4; i++) if (v[i]) lo_free(P(v[i])); return r;
}
NATIVE(kernel32, GetLogicalDriveStringsA, 2) { if (a[0] < 5) return 5; memcpy(P(a[1]), "C:\\\0", 5); return 4; }
/* the program's folder first, then the current one, which are where a game's files are */
NATIVE(kernel32, SearchPathA, 6) {
    const char *dir = P(a[0]), *f = P(a[1]), *ext = P(a[2]); char t[2][600]; if (!f) return 0; const char *x = ext && !strrchr(f, '.') ? ext : "";
    int n = 0; if (dir) snprintf(t[n++], 600, "%s\\%s%s", dir, f, x); else { snprintf(t[n++], 600, "%s\\%s%s", pe2_gamedir_win, f, x); snprintf(t[n++], 600, "%s%s", f, x); }
    for (int i = 0; i < n; i++) {
        char *s = lo_strdup(t[i]); uint32_t v[1] = {A32(s)}; uint32_t at = call("GetFileAttributesA", v, 1);
        if (at != HFILE_ERROR) { uint32_t w[4] = {A32(s), a[3], a[4], a[5]}, r = call("GetFullPathNameA", w, 4); lo_free(s); return r; }
        lo_free(s);
    }
    set_last_error(2); return 0;
}
NATIVE(kernel32, GlobalHandle, 1) { return a[0]; }            /* fixed memory: the handle is the address */
NATIVE(kernel32, LoadModule, 2) { set_last_error(2); return 2; }   /* no 16-bit programs */

#ifdef PE2_GUI32
static uint32_t gdi(const char *fn, const uint32_t *v, uint32_t n) { pe2_fn f = pe2_native_fn("gdi32.dll", fn); uint32_t a[8] = {0}; if (!f) return 0; memcpy(a, v, 4 * n); return (uint32_t)f(a); }
NATIVE(gdi32, CreateICA, 4) { return gdi("CreateDCA", a, 4); }
NATIVE(gdi32, CreateICW, 4) { return gdi("CreateDCW", a, 4); }
NATIVE(gdi32, GetCharABCWidthsA, 4) { return a[3] ? gdi("GetCharABCWidthsW", a, 4) : 0; }   /* the same letters below 128; Latin-1 above */
NATIVE(user32, SetSysColors, 3) { return 1; }                /* the Mac's colours are the user's */
#endif

/* ---------------- sound devices that are not there: each says so, where a stub's 0 would mean success ---------------- */
NATIVE(winmm, waveOutGetID, 2) { return 5; }                 /* MMSYSERR_INVALHANDLE */
NATIVE(winmm, midiOutGetNumDevs, 0) { return 0; }
NATIVE(winmm, midiOutGetDevCapsA, 3) { return 2; }           /* MMSYSERR_BADDEVICEID */
NATIVE(winmm, midiOutOpen, 5) { if (a[0]) *(uint32_t *)P(a[0]) = 0; return 2; }
NATIVE(winmm, midiOutClose, 1) { return 5; }
NATIVE(winmm, midiOutReset, 1) { return 5; }
NATIVE(winmm, midiOutShortMsg, 2) { return 5; }
NATIVE(winmm, midiOutLongMsg, 3) { return 5; }
NATIVE(winmm, midiOutPrepareHeader, 3) { return 5; }
NATIVE(winmm, midiOutUnprepareHeader, 3) { return 5; }
NATIVE(winmm, auxGetNumDevs, 0) { return 0; }
NATIVE(winmm, auxGetDevCapsA, 3) { return 2; }
NATIVE(winmm, auxGetVolume, 2) { return 2; }
NATIVE(winmm, auxSetVolume, 2) { return 2; }
NATIVE(winmm, mciSendCommandA, 4) { return 263; }            /* MCIERR_INVALID_DEVICE_NAME */
NATIVE(winmm, mciSendStringA, 4) { if (a[1] && a[2]) *(char *)P(a[1]) = 0; return 263; }
NATIVE(winmm, mciGetErrorStringA, 3) { if (!a[1] || !a[2]) return 0; snprintf(P(a[1]), a[2], "There is no such device."); return 1; }
NATIVE(advapi32, RegDeleteKeyA, 2) { pe2_fn f = pe2_native_fn("advapi32.dll", "RegDeleteKeyW"); if (!f) return 2; uint32_t v[2] = {a[0], wide(a[1])}, r = (uint32_t)f(v); if (v[1]) lo_free(P(v[1])); return r; }

/* ---------------- Direct3D Retained Mode: a scene and frames, with nothing drawn ----------------
   EverQuest makes a scene and a camera frame for its sounds and asks the camera which scene it is in; it works out the
   positions itself. Any other method ends the program by name: its arguments are not known here. */
static const char *RM_M[] = {"QueryInterface", "AddRef", "Release", "CreateObject", "CreateFrame"};
static const char *RF_M[] = {"QueryInterface", "AddRef", "Release"};
static uint32_t rm_vt, rf_vt;
CDECL(d3drmobj, NotHere) { fprintf(stderr, "d3drm: a method that is not here was called\n"); fflush(stderr); _Exit(74); }
static void rm_tables(void) {
    if (rm_vt) return; const char *m[80]; for (int i = 0; i < 80; i++) m[i] = "NotHere";
    memcpy(m, RM_M, sizeof RM_M); rm_vt = com_vtable("d3drmobj", m, 40);
    for (int i = 0; i < 80; i++) m[i] = "NotHere"; memcpy(m, RF_M, sizeof RF_M); m[23] = "GetParent"; m[26] = "GetScene"; rf_vt = com_vtable("d3drmobj", m, 70);
}
typedef struct { uint32_t vtbl, ref, parent; } rmobj;
NATIVE(d3drm, Direct3DRMCreate, 1) { if (!a[0]) return 0x80070057u; rm_tables(); PUTPTR(a[0], com_new(rm_vt, sizeof(rmobj))); return 0; }
NATIVE(d3drmobj, QueryInterface, 3) { if (a[2]) PUTOBJ(a[2], 0); return 0x80004002u; }
NATIVE(d3drmobj, AddRef, 1) { return ++((rmobj *)P(a[0]))->ref; }
NATIVE(d3drmobj, Release, 1) { rmobj *o = P(a[0]); if (o->ref > 1) return --o->ref; if (o->ref) { o->ref = 0; lo_free(o); } return 0; }
NATIVE(d3drmobj, CreateObject, 5) { if (a[4]) PUTOBJ(a[4], 0); return 0x80004002u; }
NATIVE(d3drmobj, CreateFrame, 3) { if (!a[2]) return 0x80070057u; rm_tables(); rmobj *f = com_new(rf_vt, sizeof(rmobj)); f->parent = a[1]; PUTPTR(a[2], f); return 0; }
NATIVE(d3drmobj, GetParent, 2) { rmobj *f = P(a[0]); if (f->parent) ((rmobj *)P(f->parent))->ref++; PUTOBJ(a[1], f->parent); return 0; }
NATIVE(d3drmobj, GetScene, 2) { rmobj *f = P(a[0]); while (f->parent) f = P(f->parent); f->ref++; PUTPTR(a[1], f); return 0; }
