# EverQuest Trilogy, native on Apple silicon

The 2001 EverQuest client (`eqgame.exe`, built 21 August 2001) running as a native Mac app: no Wine, no CrossOver, no
virtual machine, no Rosetta. It is for playing on your own or a private EQEmu-type server with your own copy of the game.

**No game files are in this repository, and none may be added.** The setup script builds the app on your Mac from your
own game folder.

## What it is

The client's source code was never released, and this is not a remake. Three parts make the app:

| Part | Where it comes from |
|---|---|
| The game: `eqgame.exe` and its login, 3D engine, sound, music and video modules | Your copy. The original Intel machine code, translated once, ahead of time, into Apple silicon code |
| The translator and most of "Windows on the Mac" | [DAISY](https://github.com/nullmoth/daisy) by NullMoth Systems |
| What DAISY lacked or got wrong for this game | This repository: our changes to DAISY's source, in `daisy/` |

They add, inside `daisy/`, a Direct3D 7 layer drawn by Metal (`runtime/d3d7.m`), text sized and shaped as Windows does it, a set of
older Windows functions (`runtime/oldapi.c`), a pointer that follows the Mac's and the Mac's resolutions (`runtime/eqclient.c`), and fixes to
memory, files, windows, 2D graphics and sound. Each is explained in [docs/TECHNICAL.md](docs/TECHNICAL.md).

## What it needs

**To play**, once built: an Apple silicon Mac with the macOS version it was built on or later, and this folder where it was built. The app uses
only frameworks that come with macOS (Metal, Cocoa, Core Text, Core Audio and others). FreeType and libpng are inside it.
It plays the copy of the game in `client/`.

**To build:**

| Needed | For | Get it |
|---|---|---|
| Your EverQuest Trilogy folder | the game itself | your own copy |
| Apple's command line tools | compiler | `xcode-select --install` |
| Python 3.12 or later | the translator | `brew install python@3.13` |
| Capstone 5.0.9 | reading Intel code | fetched by `setup.sh` |
| FreeType, libpng | Windows-style text | `brew install freetype libpng` |

Only for the tests: `brew install mingw-w64`. Only for studying the client: `brew install ghidra`.

Homebrew's FreeType is made for the macOS it is installed on, which is why the app needs that version or later. Built
without it (`DAISY_FREETYPE= ./setup.sh ...`) the app targets macOS 13, with less exact text. Only macOS 15.5 on an
M2 Pro has been tried.

## Build and play

```sh
./setup.sh "/path/to/EverQuest Trilogy"
open "EverQuest Trilogy.app"
```

The first build takes a few minutes. Your game folder is only read. The server is the one in your `eqhost.txt`, and the
app starts the client with `patchme` by itself. Its icon is the game's own, read from your `eqgame.exe`. Settings changed in the game are kept in `client/`.

## Resolutions and full screen

**RESOLUTION** in the game's Options goes through 640x480 and four sizes made for your screen. On a 14-inch MacBook Pro:
1280x800, 1512x945, 2048x1280 and 3024x1890. They have the screen's shape without the strip beside the camera. 1512x945
and 3024x1890 are the sharpest, as each game pixel is a whole number of screen pixels; text at 3024x1890 is very small.
In 2001 the two largest sizes were for game staff only; here every character has them.

The stone frame and the pages outside the world are 640x480 pictures, shown as large as the height allows at every size, with
black at the sides. They are equally sharp at every size; the size chosen sets how sharp the 3D view inside the stone frame is. Leave SCREENS SAME on in
Options: off, the client changes to 640x480 for the stone frame and the 3D view is coarse. Press **F10** in the world for the
view without the stone frame, which uses the whole size.

**Full screen:** the green button, Control-Command-F or View > Enter Full Screen. It is remembered. The window can also be
dragged to any size.

Each size keeps its own window positions in `client/eqclient.ini`. There, under `[Defaults]`, `MacResolutions=FALSE` brings
back the sizes of 2001 and `MacResolutions=1280x800,1440x900,1680x1050,1920x1200` sets your own four, smallest first.

## State

| Works | Not tried yet | Missing |
|---|---|---|
| Login, server and character select, zoning | Combat, long sessions | EAX, DirectMusic, gamma |
| The world in 3D, chat, name plates | Other versions of the client | |
| Sound effects and music | Other Macs and macOS versions | |
| The Mac's resolutions, window and full screen | Screens other than a MacBook's own | |
| Processor use: about 40% of one core in the world | | |

## Folders

- `setup.sh`: everything above, from nothing
- `daisy/`: the source that is worked on: the translator (`pe2mac/`), Windows for 32-bit programs (`runtime/`) and the window
  layer (`w64/`). The commit "DAISY as published" is the author's version `ad7f83d`; every commit after it is ours, and
  `git log -p -- daisy` reads as the list of changes. After an edit: `scripts/build.sh && scripts/mkapp.sh`
- `scripts/`: `build.sh`, `mkapp.sh`, `launch.sh` (both, then open), `measure.py` (processor use in the world), and tools for studying the client
- `tests/av/run.sh`: text, colours, sound, music and file handles, with no login. `tests/fonts/run.sh <screenshot.bmp>`:
  chat text against a Windows screenshot, pixel by pixel
- `tests/modes/run.sh`: every resolution in a window; `full`: in full screen; `press`: the green button and the shortcut
- `tests/modes/pixels.sh`: 2D drawing, pixel by pixel, with no window
- `tests/draw/run.sh`: 3D drawing against an earlier version, pixel by pixel, with no window; `times`: how long each takes
- `tests/whole/run.sh`: the engine's busiest functions, translated whole, against their block versions on made-up memory, with no window
- `docs/TECHNICAL.md`: how the client works, every fix and why, known gaps, how to trace a problem

`client/`, `build/`, `venv/` and the app are made on your Mac and ignored by git, which takes only the files
named in `.gitignore`.

## Licences

- `daisy/` is DAISY with our changes, all of it under DAISY's licence, the PolyForm Noncommercial License 1.0.0
  ([LICENSE-DAISY.md](LICENSE-DAISY.md), `daisy/LICENSE`). Parts of it by others keep their own licences beside them. **An app built with it is for noncommercial use only.**
  Required Notice: Copyright (c) 2026 NullMoth Systems (https://nullmothsystems.com)
- EverQuest and its files belong to their owners. This project is not connected with or endorsed by them. The converted
  app contains the game: do not share it.
