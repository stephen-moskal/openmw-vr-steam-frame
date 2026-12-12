# OpenMW-VR on the Steam Frame

Play **The Elder Scrolls III: Morrowind in VR, standalone on Valve's Steam Frame**: a native ARM64 build of
[OpenMW-VR](https://gitlab.com/madsbuvi/openmw) that runs on the headset itself under SteamOS and renders
through SteamVR's native OpenXR runtime. There is no PC, no streaming and no x86 emulation involved.

![Seyda Neen's docks in OpenMW-VR on the Steam Frame: an Imperial guard stands on the wooden boardwalk in front of the Census and Excise building](docs/images/openmw-opening.jpg)
*Seyda Neen, moments after stepping off the prison ship, rendered on the headset itself.*

This repository has everything needed to reproduce it: the build script, the source patches the Frame
needs, the one-time setup script, recommended settings, diagnostics, and the notes from getting it working.
A prebuilt binary release can be produced from it (`scripts/package.sh`) so others can skip the build.

We haven't found any earlier report of OpenMW-VR running natively on the Steam Frame; as of 2026-10-01 this
is the first install we know of.

## Status (2026-12-12)

**Playable, at the display's own rate since release 1.2.0 and at the panels' full resolution since
release 1.3.0.** You can start a new game or load a save, walk around, fight, use the VR menus with the
laser pointer, and quit back to SteamVR.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/chart-frames-delivered-dark.svg">
  <img alt="Release 1.1.0 delivered 36 new frames a second out of the display's 72 in the Pelagiad test scene; release 1.2.0 delivers 68; release 1.3.0 delivers 71 while drawing 2160×2160 per eye, where the others drew 1728×1728." src="docs/images/chart-frames-delivered-light.svg" width="760">
</picture>

Releases 1.0 and 1.1.0 ran at half the display rate, and SteamVR filled in every other frame. Two things
were in the way, and neither was the engine's speed: SteamOS's graphics driver wrote a trace marker into
the kernel at every draw call, and the engine drew every transparent object (every leaf) twice for a
feature that is off by default. Release 1.2.0 stops both without changing the engine; how they were found
and what was measured is in the [performance notes](docs/PERFORMANCE.md). Release 1.1.0 made the game run
on SteamOS 0.5 (release 1.0 does not) and bound the Frame's controllers natively. What changed in each
release is in the [changelog](CHANGELOG.md).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/chart-gpu-frame-time-dark.svg">
  <img alt="Among the trees outside Pelagiad a frame took the GPU 8.7 ms at 1920×1920 per eye; 8.0 ms with two idle passes removed; 5.9 ms with the driver drawing the scene directly; and 6.8 ms at the panels' own 2160×2160, as release 1.3.0 ships. Beyond about 9 ms SteamVR has to fill in frames." src="docs/images/chart-gpu-frame-time-light.svg" width="760">
</picture>

Release 1.3.0 spends what 1.2.0 freed, and frees more. Each eye is drawn at the panels' own 2160×2160,
where 1.2.0 drew 1728×1728: half as many pixels again, with sharper texture filtering. Three things pay
for it. The graphics driver is asked to measure which of its two ways of drawing is faster and then
draws the game's scene directly, not tile by tile, which takes a quarter less GPU time. The engine no
longer copies the whole depth buffer in the middle of every frame for effects that are off. And two
passes that did nothing are gone from every frame.

| | Release 1.2.0 | Release 1.3.0 |
|---|---|---|
| Each eye | 1728×1728, SteamVR's recommendation | 2160×2160, the panels' own |
| Frames SteamVR had to fill in at 72 Hz, among the trees outside Pelagiad | 2–5% | 0–1% |
| The same, standing in eight towns | 0–1% | 0% |
| At 90 Hz, standing | 1–7% in two towns, 14–37% outdoors | at 1920×1920: none on a street in Balmora and on the shore at Seyda Neen, 4% among trees |
| Over a played session | 2.9% at 72 Hz (one session) | at 72 Hz: 0.8% and 2.6% (two sessions); at 90 Hz and 1920×1920: 6.7% (one) |

| Works | Needs work |
|---|---|
| Native aarch64 build on the headset, about 35 minutes | 90 Hz among trees: a few frames in a hundred still arrive late, so 72 Hz stays the default ([performance notes](docs/PERFORMANCE.md)) |
| OpenXR through SteamVR's ARM64 runtime, OpenGL via Zink | Shadows, the water shader and distant land: each is still too heavy as OpenMW ships it |
| Frame rate: 72 frames a second at SteamVR's 72 Hz, with next to none of them reprojected in the places measured (the releases before 1.2.0 ran at 36) | Menu windows that stand side by side cut into each other; in a shop your inventory hides the price ([roadmap](docs/ROADMAP.md#131-windows-that-do-not-cut-into-each-other)) |
| Resolution: the panels' own 2160×2160 per eye from release 1.3.0 (1.2.0: 1728×1728) | |
| Head and hand tracking; every button of the Frame controllers through their own OpenXR profile ([controls](docs/CONTROLS.md)) | Menus are driven with the laser pointer only; the D-pad and sticks don't move through them |
| VR main menu, HUD, inventory, dialogue; launching from the Steam library | To open a door or pick something up you hold the grip for the pointer first; A alone does nothing |
| Morrowind from any Steam library folder, with whichever expansions are installed | Soft menu text ([known issues](#known-issues)) |
| Survives SteamOS updates that change FFmpeg or ICU (it carries its own) | |

Checked for 1.3.0 on SteamOS 0.5.11 (build 20261201.6121205):

- Over SSH, headset not worn: the packaged release unpacked next to 1.2.0 and set up with its own
  `setup.sh`; a start through Steam with the launcher that `setup.sh` wrote (the driver's tuner set and
  the trace-marker library loaded in the game, the release's `settings.cfg` read, 2160×2160 per eye, a
  clean exit). The tests, among them one that runs the bench's safety checks against stand-ins.
- Measured with [`scripts/bench.sh`](docs/BENCH.md) and the graphics driver's own record of every frame,
  from a build of the same engine with the release's settings: ten places at 72 Hz. Nothing reprojected
  in Balmora, Vivec, Ald-ruhn, Sadrith Mora, Caldera, Suran, Seyda Neen and Pelagiad or on the shore,
  0–1% among the trees outside Pelagiad, no frame dropped; the same in the four of them tried in SteamOS's
  Balanced profile.
- In the headset, with a test package of the same engine and settings, from the Steam library: three
  sessions. Three minutes at 72 Hz (0.8% of the refreshes reprojected by SteamVR's count, 2 dropped);
  eight minutes at 90 Hz and 1920×1920 from the Ascadian Isles to Balmora (6.7%, none dropped); six
  minutes at 72 Hz in and around Balmora, indoors and out (2.6%, 7 dropped). It ran very well and looked
  clearly better than 1.2.0; of the two, the full resolution at 72 Hz was preferred to 90 Hz.
- Not yet done: a session with the 1.3.0 package itself, a longer one on the
  [bench route](docs/BENCH.md), the left-handed layout. SteamOS's Powersave profile was not measured.

Checked for 1.2.0 on the same SteamOS build:

- Over SSH, headset not worn: the packaged release unpacked next to 1.1.0 and set up with its own
  `setup.sh`; a start through Steam with the launcher that `setup.sh` wrote (the trace-marker library loaded, no
  trace file open, the release's `settings.cfg` read, the Frame controller profile active, a clean exit);
  the launcher's optional refresh-rate request. Measured from the installed package with
  [`scripts/bench.sh`](docs/BENCH.md): 72 frames a second, with 2–5% of them reprojected by SteamVR among
  the trees outside Pelagiad and 0–1% standing in eight towns, where the same binaries run the way 1.1.0
  ran give 36 frames a second and 50%.
- In the headset: a short play test of this configuration (the library, the postpass default, 72 Hz) on
  the installed 1.1.0, whose engine is the one of 1.2.0 but for a patch only the bench uses. It looked as
  before and ran much smoother.
- Not yet done in the headset: a session with the 1.2.0 package itself, and a longer one on the
  [bench route](docs/BENCH.md).

Checked for 1.1.0 on the same SteamOS build:

- Over SSH, headset not worn: a build from scratch; the packaged release unpacked into a fresh directory;
  startup with the Frame controller profile accepted and no OpenXR errors; the upgrade of bindings saved by
  1.0; loading a save outdoors, which crashed on SteamOS 0.5 until
  [patch 09](patches/09-depth-stencil-copy.patch); a clean exit when asked to quit (by signal) at the main
  menu and from inside the game.
- In the headset, from the Steam library: loading a save and walking around Pelagiad; a new game with its
  intro video; every input of the right-handed layout (opening a door with grip and A, B as back, jumping,
  attacking and swinging a weapon, both bumpers, the D-pad quick keys, the Menu and View buttons, the
  trigger clicking in menus); the Steam button menu pausing the game; a quicksave; quitting.
- Not yet tried in the headset: the left-handed layout, and lifting the headset during a loading screen
  (the game should still be paused when it comes back on).

Release 1.0 was tested on SteamOS 0.4.2 and 0.4.3 with SteamVR 2.18.

## Screenshots

From release 1.2.0, taken on the headset itself: the left eye's image as the game renders it, cropped
(1728×1728 per eye, Performance mode). Release 1.3.0 draws half as many pixels again; a picture this
size does not show the difference.

| Balmora | Vivec |
|---|---|
| ![A Hlaalu guard in bonemold armour stands on the riverside in Balmora; behind him the river's stone bridges and the town's flat-roofed houses under a blue sky](docs/images/openmw-1.2.0-balmora.jpg) | ![An Ordinator in golden Indoril armour stands on the stone walkway on top of a Vivec canton; another canton rises from the haze behind him](docs/images/openmw-1.2.0-vivec.jpg) |
| A Hlaalu guard on the riverside in Balmora. | An Ordinator on patrol on top of one of Vivec's cantons. |
| **Ald-ruhn** | **Sadrith Mora** |
| ![Ald-ruhn's rounded shell houses around an open square, a guard in the distance, hills beyond](docs/images/openmw-1.2.0-ald-ruhn.jpg) | ![A Telvanni guard with a cephalopod helm stands at the market in Sadrith Mora, under a giant mushroom, with barrels and a thatched stall behind him](docs/images/openmw-1.2.0-sadrith-mora.jpg) |
| Ald-ruhn's shell houses. | A Telvanni guard at the market in Sadrith Mora. |
| **Caldera** | **Seyda Neen** |
| ![A cobbled square in Caldera with thatched and half-timbered Imperial houses under a cloudy sky](docs/images/openmw-1.2.0-caldera.jpg) | ![The shore at Seyda Neen: a large swamp tree and two huts on a spit of land, grey water in front, misty trees behind](docs/images/openmw-1.2.0-seyda-neen.jpg) |
| The square in Caldera. | The shore at Seyda Neen. |

From release 1.0, out of Steam's game recording, which captures the headset view (1440×1440 per eye):

| Character creation | The Bitter Coast |
|---|---|
| ![The class selection menu, with Knight highlighted, floating as a VR panel beside Sellus Gravius in the Census and Excise Office; a red laser pointer rests on the Next button](docs/images/openmw-class-creation.jpg) | ![A dirt trail winding between mossy boulders and misty trees on the Bitter Coast under a cloudy sky](docs/images/openmw-landscape.jpg) |
| Menus float as VR panels; the red laser pointer picks **Next**. | Out on the trail beyond Seyda Neen. |

## What you need

- A **Steam Frame** on SteamOS (release 1.3.0: 0.5.11, VR variant). The VR image already ships GCC, CMake,
  Ninja and Git, so nothing has to be installed into the read-only OS.
- **Morrowind from Steam** (app 22320) installed on the headset. OpenMW uses its `Data Files`; the Windows
  executable is never run.
- **A shell on the headset**: SSH from another computer (what we used), or Konsole in Desktop Mode.
  For SSH, enable `sshd` on the headset and use the `steamos` user; see
  [docs/BUILDING.md](docs/BUILDING.md#getting-a-shell-on-the-headset).
- About 6 GB free in `/home` for a source build, under 200 MB for the binary release.

## Install from the binary release (quick)

Download `openmw-vr-steam-frame-1.3.0-aarch64.tar.xz` (33 MB) and its `.sha256` file from this repository's
[Releases page](https://github.com/stephen-moskal/openmw-vr-steam-frame/releases), or make your own with
`scripts/package.sh` (see [Sharing a binary release](#sharing-a-binary-release)).

```sh
# on the headset, in the directory you downloaded to
sha256sum -c openmw-vr-steam-frame-1.3.0-aarch64.tar.xz.sha256
mkdir -p ~/openmw-vr
tar -C ~/openmw-vr -xJf openmw-vr-steam-frame-1.3.0-aarch64.tar.xz
~/openmw-vr/openmw-vr-steam-frame-1.3.0-aarch64/setup.sh
```

**Coming from an earlier release:** do the same. `setup.sh` points the existing **OpenMW-VR** library
entry at the new release and leaves your saves and settings alone, and it has to be run: the launcher it
writes is part of what makes the larger picture of 1.3.0 affordable. If you had set a display rate above
72 Hz with an earlier release, SteamVR still has it, and `setup.sh` says what to do about it (see
[Playing](#playing)). Bindings saved by release 1.0 gain the Frame's defaults the first time the game
starts. You can delete the older release's directory under `~/openmw-vr` afterwards.

`setup.sh` refuses to continue if a library the game needs is missing on your SteamOS. The release carries
its own FFmpeg and has ICU built in, the two libraries SteamOS updates have changed so far, so this should
be rare; if it happens, build from source instead.

## Install from source (about 35 minutes)

Before building, pause Steam downloads and close games: on SteamOS 0.4.3 heavy memory pressure during a
build once crashed the headset's kernel ([details](docs/BUILDING.md#memory-pressure-can-crash-the-headset)).

```sh
# on the headset
git clone https://github.com/stephen-moskal/openmw-vr-steam-frame.git ~/openmw-vr-steam-frame

# Build at low priority in the background; it keeps going if your SSH session drops.
systemd-run --user --collect --unit=openmw-vr-build -p Nice=19 -p MemoryHigh=6G -p MemoryMax=8G \
    ~/openmw-vr-steam-frame/scripts/build.sh
tail -f ~/openmw-vr/logs/build.log      # Ctrl-C stops watching, not the build
cat ~/openmw-vr/logs/status             # RUNNING, OK, or FAILED <code>

# once the status is OK (Steam must be running):
~/openmw-vr-steam-frame/scripts/setup.sh
```

`build.sh` builds Boost's two needed libraries and a small private FFmpeg, clones the `openmw-vr-0.51-rc1`
release tag, applies the patches in [`patches/`](patches), and lets OpenMW's CMake download and statically
link OpenSceneGraph, Bullet, MyGUI, recastnavigation, yaml-cpp, ICU and the OpenXR loader. Everything stays
under `~/openmw-vr`.
Details, timings and memory use: [docs/BUILDING.md](docs/BUILDING.md).

## What setup.sh does

1. Finds Morrowind in your Steam library folders (any drive; `--morrowind-dir` for a copy outside Steam).
2. Checks that every shared library `openmw_vr` needs is present.
3. Writes `~/.config/openmw/openmw.cfg` pointing at Morrowind's `Data Files`, with the load order
   Morrowind → Tribunal → Bloodmoon written explicitly for the expansions you have, then imports the
   `fallback=` values, BSA list and text encoding from `morrowind.ini` with `openmw-iniimporter`. (Letting
   the importer order the content files would put Bloodmoon first, because Steam's install timestamps make
   it the oldest file.)
4. Writes the recommended `~/.config/openmw/settings.cfg` ([config/settings.cfg](config/settings.cfg)):
   font size 18 and no desktop mirror window.
5. Writes the launcher `~/openmw-vr/OpenMW-VR` and adds it to Steam as a non-Steam game named **OpenMW-VR**.
   The launcher loads the library that stops the graphics driver's trace markers and, from release
   1.3.0, asks the driver to measure which way of drawing is faster (`TU_AUTOTUNE_ALGO=profiled`), which
   is why `setup.sh` has to be run again after an update. With `--refresh-rate HZ` the launcher also
   keeps SteamVR's display rate for the game at that value (the default, 72 Hz, is the one the game
   keeps at full resolution).

Existing `openmw.cfg` and `settings.cfg` files are left alone, so it's safe to re-run. `setup.sh --uninstall`
removes the launcher and lists what else is on the headset; it never deletes saves or settings.

## Playing

- Launch **OpenMW-VR** from the Steam library in the headset (it is listed with non-Steam games).
- Left stick moves, right stick turns, the right trigger attacks or casts. Hold the right grip for the
  laser pointer and press A or the trigger to open doors, pick things up and talk. B is the inventory, X and
  Y ready your weapon and spell, Menu opens the game menu. The full layout, left-handed play and rebinding
  are in [docs/CONTROLS.md](docs/CONTROLS.md).
- The VR menu, HUD and windows float in front of you; point with the controller laser and pull the trigger.
- Quit from the game menu (**Exit**) or with the Steam button → **Exit game**.
- For the smoothest result, open the Steam quick menu's performance settings and pick **Performance** mode
  before launching: it lifts SteamOS's clock caps. From release 1.2.0 the game loses little in the
  Balanced profile, and release 1.3.0 measured the same in both in the four places tried. See
  [docs/PERFORMANCE.md](docs/PERFORMANCE.md).
- From release 1.3.0 each eye is drawn at 2160×2160, whatever resolution SteamVR is set to for the
  game. For the size SteamVR recommends (1728×1728 by default; SteamVR's own setting then decides
  again), put this under `[VR]` in `~/.config/openmw/settings.cfg`:

  ```
  left eye resolution x = auto
  left eye resolution y = auto
  right eye resolution x = auto
  right eye resolution y = auto
  ```

- To play at 90 Hz, run `setup.sh --refresh-rate 90` and put 1920 in place of `auto` in those four
  lines (`setup.sh` prints them). Standing still that holds in towns and on open ground and misses a few
  frames in a hundred among trees; over a played eight minutes SteamVR filled in 6.7%.
- Steam's background recording captures the headset view; [docs/TECHNICAL-NOTES.md](docs/TECHNICAL-NOTES.md#recordings)
  shows how to turn a recording into an MP4.

## Known issues

| Issue | Effect | Status |
|---|---|---|
| Releases 1.0 and 1.1.0 render at 33–40 fps | SteamOS's graphics driver writes a trace marker into the kernel at every draw call, which held the game at half the display rate; and the engine drew every transparent object twice | Fixed in release 1.2.0 by a small library the launcher loads ([`shim/no_trace_marker.c`](shim/no_trace_marker.c)) and a default setting ([`config/game-settings.cfg`](config/game-settings.cfg)); measurements and what is still open in [PERFORMANCE.md](docs/PERFORMANCE.md) |
| Windows cut into each other | With two wide windows open (barter, a container, a companion) each hides a strip of the other, 23 cm wide; in the merchant's window that strip holds the price controls. The inventory and the character window overlap too | The windows stand 45° apart whatever their width, and [patch 03](patches/03-larger-vr-ui.patch) made them wider. Found after 1.3.0; the cause and the plan for 1.3.1 are in the [roadmap](docs/ROADMAP.md#131-windows-that-do-not-cut-into-each-other) |
| Menus are pointer-only; activating needs the pointer | The D-pad and sticks don't navigate menus, and A does nothing unless the grip is held | OpenMW-VR's design; planned for a later release ([CONTROLS.md](docs/CONTROLS.md)) |
| Soft image | Releases up to 1.2.0 draw 1440 or 1728 pixels per eye on a 2160-pixel panel | Release 1.3.0 draws the panels' own 2160×2160 with sharper texture filtering ([PERFORMANCE.md](docs/PERFORMANCE.md#tiled-or-direct)) |
| Small, soft UI text | Morrowind's UI is small in VR | Font size 18 (OpenMW's maximum) and VR panels a third larger ([patch 03](patches/03-larger-vr-ui.patch)) |
| Shutdown crash | Release 1.0 could crash while quitting (`xrDestroySpace` on an invalid handle, then heap corruption) | Addressed by [patch 07](patches/07-xr-shutdown.patch) in 1.1.0. The launcher still sets `OPENMW_DISABLE_CRASH_CATCHER=1`, so that if it does crash the game exits instead of hanging |
| `.dae` (COLLADA) models | Some mods use them; the Frame build can't load them | SteamOS has no COLLADA DOM ([patch 01](patches/01-skip-osgdb-dae-without-collada.patch)) |
| Kernel crash while building | On SteamOS 0.4.3 the kernel crashed in memory reclaim (`kswapd0`) during a build while Steam was installing a game; the headset rebooted | Build with the default 4 jobs, downloads paused ([BUILDING.md](docs/BUILDING.md#memory-pressure-can-crash-the-headset)) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| The game is stuck in the headset and won't close | From a shell: `pkill -KILL -x openmw_vr` (a hung OpenMW-VR ignores the normal stop signal). Launch through `~/openmw-vr/OpenMW-VR`, which avoids the hang. |
| "No ShadowManager exists yet" error box | Patch 02 is missing; rebuild with `scripts/build.sh` |
| Menus upside down, buttons in the wrong place, pointer misses | You built the `openmw-vr` branch instead of the `openmw-vr-0.51-rc1` tag; `build.sh` builds the tag by default |
| `setup.sh` reports missing libraries | Release 1.0 on SteamOS 0.5: install the current release. Otherwise the binary release doesn't match your SteamOS; build from source |
| The game runs, but no smoother than release 1.1.0 did (about half the frame rate) | The trace-marker library is not being loaded. Run the release's `setup.sh` again and check that `grep no_trace_marker ~/openmw-vr/OpenMW-VR` prints a line. The release must sit under a path without spaces or colons (`setup.sh` warns otherwise). If you set a display rate with `--refresh-rate`, go back to 72 Hz: `setup.sh --refresh-rate 72`, then start the game once |
| The game stutters since release 1.3.0 | 1.3.0 draws half as many pixels again and relies on three things. Check, in this order: that `grep TU_AUTOTUNE ~/openmw-vr/OpenMW-VR` prints a line (if not, the launcher is an older release's: run `setup.sh` again; after a SteamOS update, the driver may have renamed the setting); that SteamVR runs the game at 72 Hz (`setup.sh --refresh-rate 72`, then start the game once); that SteamOS is not in a power-saving profile. Then set the eye resolution to `auto` ([Playing](#playing)) |
| A button does the wrong thing, or nothing | Check it against [docs/CONTROLS.md](docs/CONTROLS.md), then rebind it under Options → Scripts → OpenMW VR Input settings |
| Build fails with `Killed` or runs out of memory | Rebuild with fewer jobs: `JOBS=4 scripts/build.sh` (it resumes where it stopped) |
| Need logs | Game: `~/.config/openmw/openmw.log`. SteamVR's per-session frame timing: `scripts/measure.sh` after quitting (it reads `~/.local/share/Steam/logs/vrcompositor.txt`) |

## Sharing a binary release

After a successful build, `scripts/package.sh` creates
`~/openmw-vr/dist/openmw-vr-steam-frame-<version>-aarch64.tar.xz` and its `.sha256` (the version comes from
the [`VERSION`](VERSION) file). Inside are stripped binaries, the private FFmpeg libraries, the
trace-marker library with its source, the engine resources, the `settings.cfg` with this build's defaults,
`setup.sh`, the controls page, the patches, license texts and `BUILDINFO.txt`. Morrowind's data is never
included. Publish it as a GitHub release asset rather than committing it (`dist/` is ignored).
OpenMW-VR is GPL-3.0: the release names the exact upstream tag and ships the patches, which together are
its complete source. Run `scripts/check.sh` first.

## Repository layout

| Path | Contents |
|---|---|
| [`scripts/build.sh`](scripts/build.sh) | Builds OpenMW-VR on the headset (idempotent, resumable) |
| [`scripts/setup.sh`](scripts/setup.sh) | One-time setup: game data, settings, launcher, Steam shortcut |
| [`scripts/package.sh`](scripts/package.sh) | Turns a finished build into a binary release tarball |
| [`scripts/diag.sh`](scripts/diag.sh) | Diagnostic run: Mesa GL error log and screenshots of the eye images |
| [`scripts/check.sh`](scripts/check.sh) | Checks that need no headset: scripts parse, tests pass, patches apply to the pinned tag |
| [`scripts/measure.sh`](scripts/measure.sh) | Files a play session's frame statistics with the conditions it ran under |
| [`scripts/bench.sh`](scripts/bench.sh) | Runs a series of configurations one after another and tabulates them, worn or unattended |
| [`scripts/charts.py`](scripts/charts.py) | Draws the charts in this README and the performance notes |
| [`tests/`](tests) | Tests for the scripts |
| [`patches/`](patches) | The source changes the Frame needs, each with a description |
| [`shim/`](shim) | The library that keeps the graphics drivers from writing trace markers for the game |
| [`tools/`](tools) | A small program that reads SteamVR's frame counters, for the bench |
| [`config/settings.cfg`](config/settings.cfg) | Recommended OpenMW settings |
| [`config/game-settings.cfg`](config/game-settings.cfg) | Defaults this build adds for the Frame, shipped next to the game |
| [`docs/BUILDING.md`](docs/BUILDING.md) | Building from source in detail |
| [`docs/TECHNICAL-NOTES.md`](docs/TECHNICAL-NOTES.md) | How the Frame's VR and graphics stack fit together, every problem we hit and its fix |
| [`docs/CONTROLS.md`](docs/CONTROLS.md) | The controller layout, left-handed play, rebinding |
| [`docs/PERFORMANCE.md`](docs/PERFORMANCE.md) | Measurements, what held the frame rate at half, what a frame costs the GPU and how it got cheaper, and what is next |
| [`docs/BENCH.md`](docs/BENCH.md) | How to measure: a series of configurations in one sitting, and the route to play |
| [`CHANGELOG.md`](CHANGELOG.md) | What each release changed |
| [`docs/ROADMAP.md`](docs/ROADMAP.md) | Where the mod stands, what is known to be wrong, and what comes next |
| [`docs/JOURNAL.md`](docs/JOURNAL.md) | Chronological log of how this install came together |
| [`docs/RELEASE-README.md`](docs/RELEASE-README.md) | README shipped inside the binary release |
| [`docs/attic/`](docs/attic) | Superseded patches from earlier attempts, kept for reference |
| [`docs/images/`](docs/images) | Screenshots and charts used in this README and the performance notes |

## Credits

- [OpenMW](https://openmw.org) and **Mads Buvik Sandvei**'s [OpenMW-VR](https://gitlab.com/madsbuvi/openmw) did
  the heavy lifting; this repository only adapts the build for the Steam Frame.
- [astromaddie's fork](https://github.com/astromaddie/openmw-vr-steam-frame) ("OpenMW Frame") first bound the
  Frame controllers natively and worked out the clean shutdown and focus handling; release 1.1.0 ports that
  work (patches 05 to 08 say which commits).
- [SteamFrameRaylibQuickstart](https://github.com/Dinsmoor/SteamFrameRaylibQuickstart) showed that an OpenGL
  OpenXR app (`XR_KHR_opengl_enable` with the Xlib binding) renders correctly on the Frame.
- Valve's SteamOS for the Frame ships the compilers, SteamVR's ARM64 OpenXR runtime and Mesa's Zink/Turnip
  drivers that made a native build possible.

## License

The patches modify OpenMW-VR and, like it, are GPL-3.0 ([LICENSE](LICENSE)). The scripts and documentation
are released under the same license.
