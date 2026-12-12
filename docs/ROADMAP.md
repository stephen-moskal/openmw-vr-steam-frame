# Roadmap

**Development has been paused since 2026-12-12, after release 1.3.0,** to see who uses the mod and what they
report. This file is for the day work resumes: where the mod stands, what to check first, what the next
release (1.3.1) is, and what could follow it. The order after 1.3.1 is a proposal; feedback decides.

## Where the mod stands

Release 1.3.0, on a Steam Frame with SteamOS 0.5.11 (build 20261201):

- **It runs at the display's rate and the panels' resolution.** 72 frames a second at SteamVR's 72 Hz,
  each eye drawn at 2160×2160. SteamVR filled in 0–1% of the frames in the ten places measured, and
  0.8% and 2.6% over two played sessions ([PERFORMANCE.md](PERFORMANCE.md)).
- **The Frame's controllers are bound natively**, right- and left-handed, and can be rebound in game
  ([CONTROLS.md](CONTROLS.md)).
- **It installs from a 33 MB tarball** with `setup.sh`, or builds on the headset in about 35 minutes
  ([BUILDING.md](BUILDING.md)).
- **The engine is the pinned OpenMW-VR tag `openmw-vr-0.51-rc1` with thirteen patches**; the scripts
  have tests (`scripts/check.sh`, `tests/`).

How each of these was checked:

| Checked by | What |
|---|---|
| Measuring, nobody wearing the headset | Ten places at 72 Hz and 2160×2160, four of them again in SteamOS's Balanced profile; three places at 90 Hz and 1920×1920 |
| Playing (the owner, 2026-12-12) | Three sessions of 3, 8 and 6 minutes on the test build before the release: outdoors, Balmora, interiors. On 1.1.0: a save loaded and the game quit from the Steam library, the pointer's click in menus, both bumpers, the intro video |
| Starting it | The released package: installed, started from the Steam library, quit, no errors in the log |
| Nobody yet | The left-handed layout in the headset. A session longer than eight minutes. The Powersave profile. 90 Hz at 2160×2160. The installed release measured without the driver's tracing (bench series 25) |

Use, as counted on 2026-12-11 (a baseline for what the pause brings): 8 stars; 70 downloads of release
1.0, one of 1.1.0; the UnflatVR listing graded A (90 of 100) and showing release 1.1.0, with its
issue #1 on this repository unanswered; [astromaddie's fork](https://github.com/astromaddie/openmw-vr-steam-frame)
at its v0.1.0 with no commits since 2026-12-02.

## Known problems

Most felt first. The README's table of known issues has the older ones.

1. **Windows that stand side by side cut into each other.** Reported by the owner after 1.3.0: the
   character window and the inventory, and in a shop the price hidden by your own inventory. Cause
   found in the source, [below](#131-windows-that-do-not-cut-into-each-other). This is release 1.3.1.
2. **Menus need the pointer.** The D-pad and the sticks do not move through a menu.
3. **Menu text is soft.** Each window is drawn into a 1024×1024 texture, placed in the world, and
   sampled a second time when the eye's picture is drawn.
4. **90 Hz among trees**: 2–4% of the frames arrive late at 1920×1920, so 72 Hz stays the default.
5. **Shadows, the water shader and distant land** are each too heavy as OpenMW ships them, and off.
6. **Steam's "Exit game"** leaves the game running for about five seconds without a session (about a
   thousand `xrLocateViews` errors in the log) until Steam ends it: the engine ignores
   `XR_SESSION_STATE_EXITING`. Quitting from the game's own menu is clean.
7. **For measuring only:** from about 12:45 on 2026-12-12 SteamVR gave no focus to games started
   with nobody wearing the headset ([BENCH.md](BENCH.md)). The cause was not found. The headset has
   been restarted since, and whether that cured it is not known. Until it is, there are no unattended
   measurements or screenshots.

## When work resumes: the first hour

1. **Read what came in**: issues on the repository, the UnflatVR listing, the fork, download counts
   against the baseline above.
2. **Look upstream.** The last commit of the pinned tag is called "Fix menu positioning": upstream was
   working on the very code 1.3.1 changes. See whether OpenMW-VR has a newer tag, and what it did to
   `files/data/scripts/omw/vr/ui/menu.lua`, before touching it.
3. **See what a SteamOS update did.** `cat /etc/os-release` on the headset, then the table below.
4. **Run the checks**: `scripts/check.sh` on any machine, and the four suites in `tests/` on the
   headset (`tests/bench.test.sh` needs bash 4).
5. **Try one unattended bench row** (`scripts/bench.sh --unattended` with a one-line matrix). If the
   game gets no focus, problem 7 above comes before anything that needs a measurement.
6. **Build from scratch once** in a new `ROOT`, so a toolchain change shows now and not mid-work.

What a SteamOS update can break, and how it shows:

| The release depends on | If it changes | How it shows | Way out |
|---|---|---|---|
| System libraries the game links (SDL2, OpenAL, LuaJIT, Mesa) | The game does not start. Release 1.0 died this way when FFmpeg and ICU moved; those two are built in since 1.1.0 | `setup.sh` refuses to install and lists what is missing | Rebuild with `scripts/build.sh` |
| `TU_AUTOTUNE_ALGO=profiled`, a switch of a development version of Mesa's Adreno driver | The scene is drawn tile by tile again: 9.2 ms a frame among trees at 2160×2160, and SteamVR fills in 13–26% | Reprojection in SteamVR's frame timing; bench series 23 | Set the eye resolution to 1920 or `auto` ([`config/game-settings.cfg`](../config/game-settings.cfg)) |
| The trace-marker library the launcher loads | If the driver stops writing markers, the library does nothing. If it writes them another way, the game is back at half rate | 36 frames a second; bench series 04 | [PERFORMANCE.md](PERFORMANCE.md#what-held-the-game-at-half-rate) |
| The OpenXR extension `XR_VALVE_frame_controller_interaction` | The game falls back to SteamVR's emulation of Oculus Touch: B, X and Y become one button | The interaction profile named in `openmw.log` | [Patch 05](../patches/05-frame-controller-profile.patch) names the extension |

To change a patch: clone the pinned tag, apply the patches in order with one commit each, edit at the
commit of the patch in question, and write the file back as its description followed by `git diff`
against the commit before. `scripts/check.sh` then proves the series still applies.

## 1.3.1: windows that do not cut into each other

### What is wrong

From the source; not yet reproduced in a screenshot.

- In VR every window takes its *maximized* size (`WindowManager::trackWindow`), as a share of a GUI
  that is fixed at 1024×1024 pixels. A window cannot be moved or resized in VR, so every player has
  OpenMW's defaults: the inventory, the merchant's, container's and companion's windows, the map and
  the dialogue window are 993×896 pixels; the character window is 438×461 and the spell window
  369×901.
- A window's size in the world is its pixels divided by the layer's pixels per meter: 1024 upstream,
  768 since our [patch 03](../patches/03-larger-vr-ui.patch) made the menus a third larger. A wide
  window is 0.97 m across upstream and **1.29 m across in our releases**, and 1.17 m tall.
- `updateLayerArrangement` in `files/data/scripts/omw/vr/ui/menu.lua` stands the visible windows on an
  arc one meter from the head, **45° apart whatever their width**. Flat panels 45° apart at one meter
  have 0.83 m each before their planes cross. Past the crossing, each panel is behind its neighbour,
  and the windows are ordinary depth-tested quads.

| Open together | Upstream (1024 pixels per meter) | Our releases (768) |
|---|---|---|
| Two wide windows: barter, a container, a companion | Each hides 7 cm of the other (72 of its 993 pixels) | Each hides **23 cm** of the other (179 pixels, 18% of its width) |
| Inventory and character window | 7° of air between them | They overlap by 9 cm |
| Spell window and a wide neighbour | Clear | They overlap by 3 cm |

The script lists the windows from left to right, your inventory before the merchant's window, so in
barter the merchant's window loses its left 179 pixels. Its price controls (the + and − buttons, the "total" label and the amount)
are in its left 196. That is the report. Upstream has the same fault, milder: there the strip is 72
pixels, which still takes the two buttons. The inventory and the character window do not touch
upstream; that overlap is of our making. By the numbers the inventory loses the strip there, not the
character window as reported; which one it is depends on where the head is compared with where it
was when the menu opened, so screenshots come first.

Two more effects of patch 03 to look at while there: the bottom edge of a wide window is 40° below
eye level (35° upstream), and the four windows of the inventory screen span 184° from edge to edge.

### What to do

1. **Reproduce it**: screenshots of the inventory screen, barter, a container, a companion, and
   dialogue, before any change. Opening a menu with nobody in the headset needs a small test script
   (a player script that calls `I.UI.setMode`, loaded for the test only, never shipped), the level
   head of [patch 10](../patches/10-bench-level-head.patch) and the mirror-window screenshots
   described in [TECHNICAL-NOTES.md](TECHNICAL-NOTES.md). Without unattended focus, the owner takes
   them worn.
2. **Space the windows by their width** (the fix every variant needs, since upstream's own sizes
   overlap): the angle between two neighbours becomes half the angle one covers, plus half the angle
   the other covers, plus a gap of two or three degrees. The script can set a layer's size and pose
   and ask whether it is being drawn, but cannot ask how large it is, so this needs one small binding
   in `apps/openmw/mwlua/vrbindings.cpp`; the engine already computes the size in
   `VRGUILayer::update`. The arithmetic goes into a function of its own with a test that
   needs no game: for any widths, no two neighbours overlap.
3. **Decide the sizes in the headset.** Spacing alone puts the two barter windows 68° apart and widens
   the inventory screen further. Two ways to pull it in, to be compared worn:
   - Narrower windows: `[Windows]` sizes for the wide windows in
     [`config/game-settings.cfg`](../config/game-settings.cfg), which needs no engine change; sizes
     a player has written into their own `settings.cfg` still win. 0.62 of the GUI's width is what a
     45° slot holds. The cost is fewer item columns.
   - Patch 03 again: 768 pixels per meter was chosen when each eye had 1440 pixels. At 2160 the
     upstream 1024 may read well enough, for the windows on the arc or for all of them.
4. **Not proposed**: standing the windows farther away (the text shrinks with them), and curved panels
   (new geometry and pointer mapping in the engine).

Done when: every window is whole in the screenshots of each screen; the owner has bartered (price,
+ and −, Offer), emptied a container, traded with a companion and used the four-window inventory
screen; the spacing test and `scripts/check.sh` pass; a menu frame costs what it did. The size of the
work is one Lua function, one binding of about ten lines, perhaps one block of settings, and most of
the time spent looking at it in the headset. The scripts and settings are read when the game starts,
so only the binding needs a rebuild.

## After 1.3.1

Three directions, in the order proposed. None of the first has been built; it is what the plan for
this round called VR playability, and 1.3.0 went to the picture when the headset was free for
measuring.

### Play

- **Menus without the pointer.** OpenMW has gamepad menu navigation of its own (`[GUI] controller
  menus`, off by default). Whether it can drive the VR windows is the first thing to find out.
- **Sharper menu text.** The engine has the parts for handing each window to SteamVR as a layer of
  its own, sampled once at the panel's resolution (`VRGUILayer` can carry a quad layer with its own
  swapchain), but nothing creates such a layer, and the setting `[VR] use xr layer for huds` is
  declared and read nowhere. Finishing that is the real fix. Such layers are not depth-tested
  against each other, so 1.3.1 comes first. The fallback is larger textures for the windows with
  much text; a layer costs 0.06 ms a frame at 1024×1024.
- **Comfort settings from the fork**, read before they are taken: seated play, height offset, world
  scale and a VR settings panel (its patches 10 and 11), pointer reach and menus drawn in front of
  nearby walls (15 and 26).
- **Small things**: `XR_SESSION_STATE_EXITING` (problem 6); at the title screen one press of View does
  both Back and Recenter; the trigger is both Use and the pointer's click, with two timing cases; the
  left-handed layout played once in the headset; artwork for the Steam shortcut.

### Picture and speed

Among the trees a frame takes 6.8 ms of the 9 or so there are at 72 Hz.
[PERFORMANCE.md](PERFORMANCE.md#next-steps) has the list with its reasons; in short:

- Spend what is left: view distance, cheaper variants of shadows and the water shader.
- 90 Hz among trees needs half a millisecond.
- The last full-screen pass (0.5 to 0.6 ms), the hidden-area mask, `lighting method = shaders`.
- **Multiview** runs and frees a quarter of the CPU time. It is on a local branch, `multiview`, cut
  before 1.3.0: it needs rebasing, its two patches renumbered 14 and 15, and a look in the headset.
- Two leads from the review of 1.3.0, neither measured: `VRGUILayer::blitLayer` copies every visible
  menu layer each frame, and the first-person `DepthClearCallback` may send the driver on another
  detour in the middle of a frame.

### Reach

- Answer issue #1 with what changed since 1.1.0; the listing's only missing points are for a review
  video.
- Offer the patches upstream to OpenMW-VR, if the owner wants that: the Frame profile (05), the
  shutdown order (07), the depth-stencil copy (09), and 11 to 13, which are not specific to the Frame.
- Report the trace marker to Valve; the launcher's library only works around it.

### What feedback would change

| If people report | Then |
|---|---|
| It does not start, or a library is missing, after a SteamOS update | That first, before 1.3.1: it is how release 1.0 ended |
| Reprojection or stutter in places not measured | Add the place to `config/bench/places` and measure before changing anything |
| They play seated, or the floor is at the wrong height | The fork's comfort settings move ahead of pointerless menus |
| They want 90 Hz | The half millisecond among trees, and 90 Hz at 2160×2160 measured |
| Mods fail to load | `.dae` models cannot load on the Frame ([patch 01](../patches/01-skip-osgdb-dae-without-collada.patch)); anything else is new |

## Measurements still owed

- Bench series 25: the installed release, without tracing (`config/bench/25-release-1.3.0-installed.matrix`).
- The Powersave profile, and 90 Hz at 2160×2160.
- A played session on the [bench route](BENCH.md), recorded with `scripts/measure.sh`.

## Small things put off

Found in the reviews of 1.1.0 to 1.3.0 and judged not worth holding a release for.

- **`scripts/bench.sh`**: putting things back ends any `openmw_vr`, also one it did not start; a game
  that starts after the 60-second limit runs on unwatched; no check for free space before a traced
  run (330 MB each); `settings.cfg` is written in place and not through a temporary file; a label with
  quotes or spaces breaks the launcher it writes; the profile line in `bench.txt` can lag; no test for
  a second signal during restore. Matrices 11 and 15 to 20 assume 1920×1920 without saying so.
- **`scripts/benchtool.py`** (`gputrace`): parser state is kept per file and not per driver context;
  a frame the driver splits into two submissions counts as two; a non-numeric `drawCount` raises; the
  whole trace is held in memory; warnings are collected and never printed; the 0.3 ms "no world on
  screen" threshold is untested on small interiors; the tests have no real trace as a fixture.
- **`scripts/setup.sh`**: one very long help line; an empty `TU_AUTOTUNE_ALGO=` is untested; the
  launcher has an empty line where the optional refresh-rate block would be; the tests stand in for
  Steam and `vrcmd`.
- **`scripts/build.sh`**: a truncated FFmpeg download is never fetched again; a failed patch leaves
  its worktree behind; the FFmpeg guard looks at one file and no version.
- **`scripts/measure.sh`**, **`scripts/check.sh`**, **`scripts/diag.sh`**: `BUILDINFO.txt` is not
  found for either kind of install; `check.sh` does not check the type of the values in
  `config/game-settings.cfg`; `diag.sh` starts the game without the launcher's environment.
- **Patches and the library**: in patch 12, `OPENMW_VR_COPY_TO_SWAPCHAIN=0` also switches the copy on
  (the test is for presence); the library's `open` does not chain to a later preload's.

## Kept outside the repository

Nothing below is on GitHub.

- **On the development Mac**: the branch `multiview`; `dist/` with the 1.3.0 tarball, its checksum and
  the release notes; the work log of this round under `.superpowers/` (ignored by git), which has
  every bench series and review ruling in order.
- **On the headset**: the development tree `~/openmw-vr-next` with the saved game the bench loads
  (`fixtures/pelagiad-2026-12-11.omwsave`), the screenshot helper `shots.sh` and the script that
  lists where NPCs stand; the installed releases under `~/openmw-vr`.
