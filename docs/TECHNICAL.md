# Technical notes

Addresses are those of the original modules. File names are those in `daisy/` (`runtime/`, `w64/`).

## What was fixed or added, and why
1. A Windows NULL was a non-NULL pointer on arm64 (`P(0)`, pe2.h).
2. Freeing or decommitting 4 KB pages could wipe neighbours on 16 KB pages (lowheap.c, k32_core.c, sys_more.c).
3. No Direct3D 7: new `runtime/d3d7.m`, drawn by Metal into DirectDraw surfaces; mip chains, z-buffers, caps in ddraw.m.
4. Modal dialogs did not cancel mouse capture, so the licence buttons ignored clicks (menu.h, win.h).
5. Guest addresses used as host pointers (w32glue.m main module, ddraw.m window).
6. Callbacks to Windows functions, such as DefWindowProcA as a window procedure (loader.c).
7. Full-screen DirectDraw did not show or size its window (win.h, user32.m, ddraw.m).
8. Flips of system-memory primaries swapped instead of copying: the login flicker (ddraw.m).
9. Missing old Windows functions, in the new `runtime/oldapi.c`. OpenFile mattered most: the client opens its own running
   .exe for writing as a tamper check, and only a failure is a pass. The stub returned 0, which gave error 1017.
10. Fonts, as Windows sizes and draws them (font.m, draw.h). The size for a line height comes from the font's VDMX table
    (Arial at 20 is 17 pixels an em; at 18 its strokes double and thin text looks bold). Widths and unsmoothed shapes
    come from the font's own instructions, run by FreeType (Homebrew's, linked in: `DAISY_FREETYPE` in build.sh).
    `lfQuality` 3 means no smoothing, and `NoFontShadow=1` in `client/eqw2.ini` forces that for every
    CreateFontIndirectA font, exactly as the `NoFontShadow` hook (a patched wsock32.dll) does on Windows. `tests/fonts/run.sh` compares
    chat lines with a Windows screenshot: 1 to 5 pixels differ per line.
11. Pointer: hidden over a full-screen game's window, and the game's own pointer follows it exactly. With the right
    button held the raw motion is used (user32.m, and `runtime/eqclient.c`, which holds EQ addresses).
12. CLSID_DirectSound through COM; a minimal Direct3D Retained Mode (scene and camera only); absent MIDI, CD and aux
    devices answer with errors (client_misc.c, oldapi.c). Music is synthesised by Miles from synthusr.dls.
13. The primary sound buffer reports the format it was set to. Told 44.1 kHz after setting 22 kHz, Miles played every
    sample twice, a harsh edge on all music. Four-point interpolation instead of a straight line (dsound.c).
    `PE2_SND_DUMP=<file>` records the mixer; `tests/av/analyse.py` looks for jumps, repeats and gaps in it.

A stub that returns 0 tells Windows code "success". That caused both error 1017 and a crash, so give a missing function
its real failure value. `tests/av/run.sh` tests text, 3D sound and music without logging in.

14. Colours given by palette number (`0x010000nn`, PALETTEINDEX) are looked up in Windows' 20 standard colours. The game
    asks for most of its text that way (15 yellow, 10 nearly white) and it came out black (draw.h). "Default" text (colour 0) is white in the
    full-screen view and black on parchment by the game's own choice (0040be28), so compare like with like.

15. The 3D sound distance factor (EverQuest sets 0.3) was applied to distances but not to ranges, so every effect was
    heard over three times too near. It only belongs to Doppler shift (dsound.c; avtest measures it).

16. DuplicateHandle gave the same handle back instead of a new one. The archive reader reads a block, duplicates its file
    and closes the first, which closed both; each sound longer than 8,192 bytes was then its first 0.37 s repeated
    (proven by comparing a recorded session with spell_4.wav). Now every duplicate is a handle of its own, and files
    share their position (k32_core.c, k32_files.c; avtest "DUP"). Confirmed by ear and in a recording.

17. Resolutions. The client knows five sizes, as constants in its code: 107 in eqgame.exe (the mode switch 0040e58b, the
    tests that choose a window layout, where a 640x480 page sits on a larger screen) and 16 in eqgfx_dx7.dll
    (t3dChangeDeviceResolution). `daisy/runtime/imm/<link time>.txt` lists each one. The translator takes those values
    from `pe2_imm[]` instead, and stops the build if one is not where the list says. `runtime/eqclient.c` fills the table
    before the client's first instruction: modes 1 to 4 are sizes macOS has for this screen, in its shape without the
    strip beside the camera. The menu's labels and the layouts' section names are rewritten in memory, and a size with no
    layout yet gets one made from the 1024x768 one. Everything else in the client asks for the width and height of the
    moment, the camera's shape too (the resolution button's staff check, 0045d9af, is given a stand-in, as the client kept
    its two largest sizes for staff): a wider screen shows less above and below, not a stretched picture.
18. The game's window is scaled (win.h `mode_place`, `mode_layout`): points per game pixel `g_modek`, the picture's corner
    `g_modex, g_modey`. Pointer positions go through `mode_px`. Full screen is the same window without a frame over the
    whole screen, not a macOS Space, so the client's mode changes do not animate. The app is now marked as Retina-aware;
    ordinary windows keep one pixel to a point (`viewDidChangeBackingProperties`).
19. Processor use, as a share of one core, standing in East Commonlands: 157% at first (640x480), 56 to 68% after the
    first three changes below (1280x800), 47% after the fourth (1280x800). Also after the fourth: 43% in West
    Commonlands, 37% in Great Divide. `scripts/measure.py` takes the figure and says what each thread does.
    - One full core was the client's sound listener thread (004ee325), which only looks at a flag and calls Sleep(0). A
      thread that comes straight back 50 times now sleeps a millisecond (k32_core.c `give_way`).
    - 12% was Miles' music timer, whose SuspendThread searched every function's name each time.
    - The copy of each frame to the screen is drawn by the GPU (`d3d7_copy`), and 2D calls wait for the GPU only when it
      draws into the surface concerned. Showing 3024x1890 then holds 56 frames a second in `tests/modes/run.sh`.
    - For each piece of text the whole surface was copied out and back, and each letter shaped again. GDI now draws on a
      32-bit surface itself (`w64_bitmap_over`), letters are kept (`ft_pic`), and copies that leave out a colour go
      through a plain loop.
      GDI must leave the fourth byte of such a pixel 0, as on Windows: written as 255 it made the client's see-through
      fuchsia (0x00ff00ff) a different colour, and every name at character select stood on a fuchsia block. The
      comparison now also looks at the colour bits only, and `tests/modes/pixels.sh` writes a name the way the client does.
    What is left is mostly the game's own code: 30% of its main thread's time, over 119 functions, none above 4%.

20. Trainer music missing after a long stay at character select: a fault in the client's own code, so on Windows too (not tried there). 9.5
    seconds into its tune (a marker, controller 108, in `opener4.xmi`), character select filters the notes: only channels
    0, 9 and 10 play, or those of the class being made (filter `0x6ece18` = 3, channels `0x6ece1c`, applied in 004e42d3).
    Enter World asks for it to end (event 15), but there the music manager (004e50c1) runs on every other frame
    (0040d5c2) and the screen closes on the frame of the click. Read from the code, half of the requests are never seen,
    and loading the zone clears them. In the world the filter then stays until the player enters a region with music of
    its own. The trainer's tune (`gl.xmi` piece 23, channels 0, 1, 2, 4, 5) was left with one part and 10 dB quieter,
    the merchant's (piece 21) hardly changes. `pe2_eq_music` (eqclient.c) ends it once the world runs, and says so on stderr.
    Found with the game's own music code called from the runtime, without logging in: with the request lost the tune
    measured -30 dB before and -20 dB now, the same as when the request is seen. It is started by event 20 (00493581),
    the merchant's by event 18, and event 21 ends either.
21. Text in bytes was taken as Latin-1. Windows has characters of its own for 0x80-0x9f (dashes, curly quotes, the euro
    sign), which came out as blanks. And a server of today sends UTF-8: the long dash in EQEmu's "Step forward - we have
    much to discuss" is three bytes, which Windows shows as three odd letters and the Mac build as "a" with a hat and two
    blanks. Whole UTF-8 characters are now drawn as what they are, which Windows does not do (font.m `wide8`;
    `tests/modes/pixels.sh`). The client measures words with a table of 128 widths, so a line with such a character can
    wrap a little early or late.
22. The client quit with exit code 73 now and then (12 December, a raid in Kael on 15 December, 20 December in Neriak
    on targeting): "pe2: indirect branch to 0x5261b4 ..., which has no rewritten code". eqgame.exe's memmove (0x5260b2)
    and memcpy (0x521cd2), from Visual C++'s library, copy the last 0 to 7 dwords of a backward copy with
    `cmp ecx, 8; jb; neg ecx; jmp [ecx*4 + t]`: t is the table's last entry and the index runs from -7 to 0. DAISY read
    the table upward from t, so only case 0 was decoded, and any overlapping copy of 1 to 7 dwords to a higher address
    stopped the program. An index negated after its guard is now read downward (rewrite.py `switch_tables`), which adds
    the 14 missing cases and changes nothing else. The DLLs have the same code but were never affected: their
    relocations name every case. `tests/negtab/run.sh` builds a program with such a jump and no relocations: it stops
    on one dword with the old rewrite.py and passes now.
23. Camping with a bag open went to server select instead of character select: a fault in the client's own code, so on
    Windows too (not tried there). When the camp ends (`0x6b7111` = 1, set in 00425d5a), the main loop looks for an open
    bag window (`0x6e4e5c`, `0x6e4e58`) before anything else (004d6c11). If there is one it closes it and returns without
    saying where to go next (`0x6b63f4`), so 004da043 waits for a zone (004d4c19) on the connection that has just ended,
    writes "g_world is NULL" to `dbg.txt` and goes to server select. `close_bags` (eqclient.c) closes both windows just
    before that check, the way the check itself does. It runs from the lock the client takes right before it on every
    pass (004c4ee7, 004f1600), on the game's own thread only, and says so on stderr. It does not run inside itself: closing
    a container of the world sends a packet, and if that fails 004f21d0 takes the same lock. Tested by calling 004c4ee7 from the
    runtime with either window, both or none open, without logging in; a whole camp in the game is still to be tried.
24. The client hung at 100% of a processor while entering the world, on a login after a return to server select (22
    December, Skyshrine): a fault in the client's own code, so on Windows too (not tried there). `snd1.pfs` to
    `snd9.pfs` are a list linked both ways (first pack `0x6f0394`, `snd9` first). Playing a sound moves its pack to the
    front (004f9b8a) and does not correct the links to the previous pack. Leaving for server select takes the packs out
    by those links (004f9320): with `snd1` in front of `snd9`, `snd9` ends up followed by itself. The next login mounts
    the packs on top of that, and a sound that is in none of them is looked for forever (004f9a4e). `snd1` has the sounds
    of hits, jumps, doors and deaths. `link_packs` (eqclient.c) puts the links right once the packs' lock (`0x6f0368`) is
    taken, which 004f9320 does first. Found and tested with the client's own mount, open and unmount called from the
    runtime without logging in: 120 of 200 random runs ended in the endless search before, none of the same 200 now.

25. Speed with many characters in view, part 1: drawing (`d3d7.m`). In Kael and the Temple of Veeshan with a raid's worth of
    bots, 6 to 7.5% of the main thread went to waiting for the GPU in the middle of a frame. The client keeps the triangles
    of all textures in one array of up to 40000 vertices and draws one texture at a time, so each draw copied nearly the
    whole array, and the 32 MB buffer they go to filled up. A triangle list now takes only the vertices it uses, a full
    buffer is followed by another without waiting, and pipelines, depth states and samplers are looked up in short lists.
    `tests/draw/run.sh` draws made-up crowds with the version before and this one: every pixel is the same.

26. Speed with many characters in view, part 2: the engine's busiest functions (`pe2mac/lift_a64.py`, class Whole;
    `runtime/whole/3b6211f3.txt`). Translated code is one C function for each basic block, with registers, flags and the x87
    stack in memory between them. In a crowd over 70% of the main thread is the engine's own arithmetic: light, hidden faces
    and vertices of characters, their skeletons, particles, the queue of single polygons, and collision. The 74 functions
    listed are now translated whole: the same instructions with the same rounding, but registers, flags and x87 values are C
    variables, loops are loops, and small callees are written in place. The block versions stay, so every address is still a
    valid target. Memory accesses in them are plain ones, without the ordering against other threads the rest has, so only
    functions that compute on the drawing thread's data may be listed. `DAISY_A64_WHOLE=0 scripts/build.sh` builds without.
    `tests/whole/run.sh` runs both versions on the same made-up memory and compares registers, flags, x87 and every page
    touched: none different; 80% of the places in the listed code are reached (it names the functions with gaps, 10001eee,
    1003b59c and 10004bf1 the largest). It found one fault on the way: a signalling NaN loaded and stored again stayed one,
    as the compiler drops (float)(double)f; the load now quiets it outright. On a character's mesh of 500 vertices: light 162 to 25 us, hidden
    faces 42 to 7 us, vertices 19 to 4.5 us.

27. Glass and spells that flickered in crowds (`d3d7.m`, `see_through`). See-through polygons leave no depth behind, so the
    engine keeps them until the solid ones are drawn. Its list holds 10000 polygons or 40000 vertices; when it is full the
    engine draws it at once, and solid polygons drawn later paint over it, or not, from one frame to the next. What such an
    early call draws is now held and drawn when the scene's own turn for see-through polygons comes. A scene that never fills
    the list is drawn as before. Found by reading the client and reproduced offscreen (`tests/draw/overflow.m`); the list did fill up in a raid in the
    Temple of Veeshan (23 December 2026): the log says "more see-through polygons in a scene" when a scene fills the list.

28. The interface no longer waits for the 3D picture (`d3d7.m`, `ddraw.m`). The client copies the parts of its interface over
    each finished 3D picture with DirectDraw (t3dOverlayApply 100493bf), and blacks out areas the same way (t3dClearRenderToBlack).
    The processor did that, so it waited for the GPU in every frame: 2 to 15% of the main thread, and again at the flip.
    Fills and copies of the same size are now drawn by the GPU in their turn (`d3d7_blt`), colour key and all, and a
    full-screen flip hands the frame over and goes on with the next (`d3d7_submit`), with one frame under way at most. The
    picture goes up when the GPU has drawn it, as before. Whatever reads or writes a target's pixels with the processor
    (screenshots) still waits for everything first; the login screens, which have no 3D, are drawn as they were.
    `tests/draw/blt.m`: random copies and fills on 16 and 32 bit pictures, same pixels as the processor's. In the Temple of
    Veeshan the waits went from 8 to 13% of the main thread to under 1%. `scripts/measure.py` now shows frames a second too.
29. Jumps between blocks (`runtime/arm64/glue.c`, `a64_go`). Returns, calls through pointers and calls of Windows functions
    all pass here; with the thread variables it cost 10 to 13% of the main thread in a crowd. The compiler had put the
    handling of Windows calls inside it, so every jump saved all registers and looked up three thread variables, and then
    searched a large hash table. It now tries a small table of recent targets first and leaves the rest to `go_far`. In a
    test program jumps take 0.54 s instead of 0.69 (60 million), Windows calls about 3% longer. Six threads jumping at
    once, with callbacks and longjmp: same results as before. Not yet measured in the game.
30. The stone interface at every size (`eqclient.c` `pe2_eq_page`, `d3d7.m`, `ddraw.m`). It is a page of 640x480 pixels that the client
    puts in the middle of a larger size (SCREENS SAME on), so it was a quarter of the height at 3024x1890. While `0x6b6504` says
    such a page is up, the client's 2D copies go into a picture of the page (`g_pages`, one for each buffer of the flip chain,
    since the client takes its pointer away where it was two pictures ago). The flip enlarges it once, as much as fits, straight
    to the window's own pixels (`w64_mode_pixels`), whatever size is chosen. The 3D view in it is drawn on the back buffer at the
    size's own pixels (vertices, clip rectangles and clears are enlarged about the middle) and shows where the page is empty; what
    3D is drawn over leaves the page (`page_under`). The scale is seldom whole: a 2D pixel keeps hard edges and is mixed with its
    neighbour only where a screen pixel lies over both (shader `fg`). The half pixel Direct3D 7 adds is left out for 3D there, or a
    gap opens at the view's top and left. At first each copy was enlarged by itself: the client draws text again and again over
    itself, the soft edges added up, and letters got too heavy (seen in the world at 1280x800, where the window then enlarged them
    a second time). `tests/draw/page.m` looks at the picture for the screen, at four sizes and two depths: no gap, text drawn 60
    times the same as once and of the right weight, one pointer, 3D and 2D in order; it fails with one page for both buffers, the
    see-through colour drawn, or 3D that does not empty the page. A whole page costs 0.4 ms of the processor a frame. Why this way:
    [STONE-UI.md](STONE-UI.md).
31. "You have been disconnected" when the Mac changed Wi-Fi band (24 December 2026, North Karana): the client ends the session
    on the first UDP send that fails with anything but "would block" (004f7760 returns 1, 004f4280 closes with reason
    `0x70000`; `dbg.txt` says "reason = 458752"). Going from 5 to 2.4 GHz, macOS took the Mac's address away for 2.7 seconds.
    A server on the same Mac is affected too when the client reaches it by that address and not by 127.0.0.1. A datagram
    that fails for want of a network now counts as a lost packet (win_misc.c `dgram_lost`), for up to 30 seconds after the
    last one that left for the same address; the client resends what matters and has its own limit of 120 seconds without
    an answer. With no network from the start the error is reported as before. The log says "sock: the network is away",
    with macOS' reason, and "is back". `tests/netdrop/run.sh` makes sends fail on request: six kinds of outage ended in an
    error before, none now. A real change of band in the game is still to be seen.
32. A hole in the back of the human woman's plate helm: a fault in the game's own model, so on Windows too (not tried there).
    The mesh `HUFHE03` in `global_chr.s3d` has the texture's u at -9 and -14 (in 256ths) down the middle of the back, where the
    man's helm (`HUMHE03`) has 5. Below 0 the texture goes on at its other edge, and there `helm15.bmp` has the eye slot, in the
    see-through colour, with its gold rim. The engine takes a model file a piece at a time (10022463, under a lock of its own);
    as that lock is let go the piece is in memory and not yet looked at, and the ten vertices get 5 (eqclient.c `mend_helm`).
    No game file is changed. Checked by drawing the mesh outside the game, before and after, and by having the engine's
    reader read six character files: ten numbers of this one mesh differ, nothing else in 71582 pieces. The log says
    "the hole in the back of the human woman's plate helm: closed". Confirmed in the game by the user (24 December 2026).

## Known gaps and tracing
What the client prints goes to `~/Library/Logs/DAISY/eqgame.log`, also when it is opened from the Finder. Only the
newest run is kept, so after a crash read it (or copy it) before starting the client again. A quit with exit code 73
has its reason on the last line there; macOS keeps the code itself (`/usr/bin/log show`, runningboardd, "termination
reported by launchd (0, 0, N)": the code is N / 256).

To trace a problem, add these to LSEnvironment in mkapp.sh and take them out afterwards: `PE2_TRACE=1` (files, modules),
`PE2_TRACE_SND=1` (each sound with its time and distance), `PE2_SND_DUMP=<file>` (the mixer's output, 20 MB a minute), `PE2_SND_QUIET=1` (recorded but not heard, for tests),
`DAISY_DD_TRACE=1` (surfaces and 3D), `W64_TRACE=1` (windows), `W64_MODE_TRACE=1` (where the game's picture is in its window). All are off.

Other gaps: DirectMusic and EAX (the game goes on without them), gamma.

SuspendThread only counts, unless a Mono runtime is loaded (k32_core.c `real_suspend`). Miles stops the main thread while
its music timer runs, so here the two can be in the library at once: 30 times in 2,170 quick visits to a trainer, with no
audible fault. If music ever fails for good in a session, look there first.

# How the client is made

Measured on the client built 21 August 2001.

## Studying it yourself
`scripts/analyze.sh` imports the three modules from `orig/` (put copies of them there) into Ghidra and lists every
function in `out/`. `scripts/ExportC.java` writes decompiled C there, and `scripts/fn.py <module> <address>` prints one
function. `scripts/pfs.py` lists and unpacks the game's archives. All of that output is derived from the game: keep it
to yourself.

## Code size
| Module | Role | Functions | Code bytes |
|---|---|---|---|
| eqgame.exe | game, network, UI, sound | 3,240 | 1,128,887 |
| eqgfx_dx7.dll | 3D engine | 2,169 | 452,706 |
| eqmain.dll | login and server select | 1,117 | 229,368 |
| Total | | 6,526 | 1,810,961 |

Counts include statically linked library code (VC6 C runtime, zlib inflate 1.1.2, libxml2). Ghidra only labelled 116
library functions, so the real library share is larger and not yet measured.
No debug symbols. Linker 6.0 (Visual C++ 6). The 12 largest eqgame functions hold 273,270 bytes (24%); the biggest
is `0046eba7` at 52,368 bytes.

## Renderer (eqgfx_dx7.dll)
- Interfaces: IDirectDraw7, IDirect3D7, HAL / TnL HAL / RGB devices.
- IDirect3DDevice7 pointer lives at `0x100fba6c`. Calls traced through it use 11 methods: Release, BeginScene, EndScene,
  Clear, Set/GetViewport, SetRenderState, DrawPrimitive, DrawIndexedPrimitive, SetTexture, SetTextureStageState.
  This is a lower bound: calls through pointers held elsewhere are not traced.
- Vertex format where visible is `0x1c4` (XYZRHW, diffuse, specular, 1 texture): the CPU does transform and lighting.
- 3DNow! code is confined to `0x10051xxx`. Assumed, not verified, to be skipped on CPUs without 3DNow!.
- IDirectDraw7 pointer: `0x100fba2c`.

## Other dependencies
- eqgame: winsock 1.1, DirectInput, DirectSound3D (EAX), Miles (mss32, MIDI music), MCI, GDI text, one call to
  Direct3DRMCreate (thunk `0x501480`).
- eqmain: DirectDraw 7 in 2D, DirectInput, DirectSound, Smacker video. No Direct3D.
- Some installs carry a custom `wsock32.dll` that only hooks CreateFontIndirectA for the `NoFontShadow` option. `eqw.*` is a
  windowed-mode hook. D3D8/9, D3DImm and DDraw are dgVoodoo. A Mac build needs none of these DLLs, but
  it does reproduce `NoFontShadow`.

## DAISY as a base (github.com/nullmoth/daisy), as found before the changes above
- Ahead-of-time x86 to ARM64 rewriter with its own Mac runtime. PolyForm Noncommercial. Repo created 2026-11-28.
- Has: DirectDraw 1-7 (2D), D3D9 with pre-transformed vertices, wsock32, DirectInputCreateA, DirectSound, GDI, windows.
- Lacks: every IDirect3D interface up to 7 (stated in `runtime/ddraw.m`), Direct3DRMCreate, MCI, and at most about 30
  of the 336 system functions the client imports (name match, approximate).
- 3DNow! is "named and stopped" per its release notes; may need a workaround.
- Contains MIT-licensed wine-mono files under `w64/wmpn/`, for .NET WPF programs only, compiled out for native ones.
