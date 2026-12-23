# The stone interface at every resolution: analysis

The recommended way below is built (23 December 2026; item 30 in [TECHNICAL.md](TECHNICAL.md)), and works in the world. The
copies are now collected first and enlarged once; that part is tested offscreen only. "Now" means before it. Addresses are those of the original modules, file names those in `daisy/runtime/`. The findings
come from reading the client's code and from its old screenshots.

## Why it is small
The stone interface is a 640x480 page, a set of pictures with fixed positions. At a larger size the client can only do two
things with it, chosen by SCREENS SAME in Options (`0x6b6880`):

| SCREENS SAME | What happens | Page | The 3D view inside it |
|---|---|---|---|
| on (the default) | The size stays, the page is put in the middle, one pixel to a pixel | tiny | 400x320 pixels, tiny |
| off | The client changes to 640x480 and our window enlarges it | fills the height | 400x320 pixels, enlarged: coarse |

So "off" already gives a large stone interface today, but with a coarse 3D view and a change of mode at each F10.
Neither draws the 3D view with more than 400x320 pixels.

| Size | Page now, share of the height | Scale to fill it | Page then | 3D view then | Black at each side |
|---|---|---|---|---|---|
| 1280x800 | 60% | 1.667 | 1067x800 | 667x533 | 107 |
| 1512x945 | 51% | 1.969 | 1260x945 | 788x630 | 126 |
| 2048x1280 | 38% | 2.667 | 1707x1280 | 1067x853 | 171 |
| 3024x1890 | 25% | 3.938 | 2520x1890 | 1575x1260 | 252 |

The page is 4:3 and the screen is not, hence the black sides. Filling them would mean stretching it.

## What the client draws, and where
- `0x6b6504` is 1 to 4 exactly while a 640x480 page stands in the middle of a larger size, and 0 otherwise. 0040e58b sets it for
  views 1, 5, 6 and 7 (`0x58fc6c`) and never for the full-screen views 2 and 3. It is the only switch needed.
- 2D: the engine writes to the back buffer in two places only, t3dOverlayApply (100493bf, a copy of the same size) and
  t3dClearRenderToBlack (1004a448, a fill). In a page the client adds the page's corner first (0040b492). The calls that do
  not (004500be) are all in branches for the full-screen views. The frame rate (0040c30a) adds its own offset.
- 3D: 0040628b moves the camera's window by the same corner. The engine transforms its vertices itself, as fractions of a
  pixel, so they can be scaled afterwards without loss.
- Text is drawn by GDI into those 2D pictures, not on the screen. It is scaled with them.
- Pointer: `pe2_eq_mouse` (eqclient.c) already turns the Mac's pointer into page positions. Buttons and picking a target
  (0041125d) use page positions, so they do not notice a scale.
- Only the screenshot key locks the back buffer (t3dScreenCapture). It would save the picture as seen.

## Recommended: scale the page in our own drawing layer
Keep the client as it is with SCREENS SAME on. While `0x6b6504` is not 0, everything it draws is shown at

    screen = (page position - page corner) * k + (screen size - 640x480 * k) / 2      k = min(width / 640, height / 480)

| Where | Change |
|---|---|
| eqclient.c | One function that gives k and the two corners, or "no page". `pe2_eq_mouse` divides by k |
| d3d7.m, shader `vs` | The formula on x and y, without the half pixel Direct3D 7 adds: the view's edges are whole numbers and have to meet the frame. The 3D view gets its real pixels: up to 15 times as many |
| d3d7.m, `scissor_of` | The same for the clip rectangle and for Clear |
| d3d7.m, `d3d7_blt` | Copies go into a 640x480 picture of the page, one for each buffer of the flip chain. 3D drawn over a part of it empties that part |
| d3d7.m, `d3d7_copy` | The flip draws the 3D view and then the page over it, enlarged once, at the pixels of the window and not of the size chosen |
| ddraw.m, `Lock`, `GetDC`, `Blt` | Who reads the back buffer gets the page on it too |

No constant of the client changes, no mode changes at F10, and the saved layouts of the full-screen view are not touched. With
no page up nothing differs from before.

**Not each copy by itself.** That was built first. The client draws much of its text again over itself without clearing; each time
the half see-through edges got more solid, up to 1.5 times the weight at 1280x800. The window then enlarged it all again.

**Filter.** None of the four scales is a whole number, so plain enlarging makes letters uneven: at 1280x800 a third of the
game's pixels would be 1 wide and the rest 2. Blending everything is soft. Best is both: whole enlargement, blended only
on the line between two pixels. Pixels of the see-through colour must be left out before blending, or edges turn fuchsia.

## What it does not solve by itself
- **Text** has the right size but the pixels of 2001, four screen pixels each at 3024x1890. Sharp letters are a second step: a
  second copy of each text picture at the larger scale, with GDI drawing larger letters at the client's own positions. Lines
  would still break at the same words. More work, and it departs from the look of 2001.
- **The game's pointer** moves in steps of one page pixel, so up to 4 screen pixels. It can be drawn at the Mac's exact
  position instead.
- **The full-screen view with windows** (F10) is not a page. Its windows stay as small as they are now.

## Not recommended
- *The 640x480 mode (SCREENS SAME off) with a larger 3D target behind it.* Same picture, but the back buffer in memory would no
  longer be what is on the screen, and each F10 still changes the mode and makes the device again.
- *Enlarging the finished picture.* Easiest, but the 3D view stays at 400x320.
- *New positions and pictures for each size in the client.* Hundreds of fixed positions in its code, and there is no larger art.

## Risks and tests
- Copies and 3D drawing must agree to the pixel at the edge of the 3D view: `tests/draw`, a page at each of the four scales, with no
  gap and nothing left over from the frame before (the client only redraws a part of the interface when it changes).
- With no page up, `tests/draw/run.sh` must still give the same pixels as now.
- The 3D view in the page costs the GPU more, but less than the full-screen view does at the same size. The processor's work is
  about the same.
- To try in the game: F10 back and forth, bags, merchants and inventory with its portrait, trading from the full-screen view (the
  client goes to the page and back by itself), dragging items, picking targets at the edges of the view, screenshots.
