# Changelog

## 1.3.0 (2026-12-12)

### The panels' full resolution, at the frame rate of 1.2.0

- Each eye is drawn at the panels' own 2160×2160, where 1.2.0 drew SteamVR's recommended 1728×1728: half
  as many pixels again. Textures are filtered trilinearly with 16× anisotropy, which shows on the ground
  ahead of you. These are defaults in the `settings.cfg` shipped next to the game; your own
  `settings.cfg` overrides them. The size no longer follows SteamVR's resolution setting for the game
  unless you set the four `[VR] ... eye resolution` values to `auto` (the README has the lines).
- What pays for it:
  - The graphics driver is asked to measure which of its two ways of drawing is faster for each render
    pass, and then draws the game's scene directly, not tile by tile: a quarter less GPU time. The
    launcher sets this (`TU_AUTOTUNE_ALGO=profiled`), so **run `setup.sh` again after updating**.
  - The engine no longer copies the whole depth buffer in the middle of every frame when nothing reads
    the copy (patch 11).
  - Two passes that did nothing are gone from every frame: each eye's finished picture is drawn straight
    into SteamVR's image, where it used to be drawn into a buffer and copied (patch 12), and the HUD's
    and the menus' textures are no longer drawn with multisampling they had by accident (patch 13).
- Measured unattended at 72 Hz with a build of the same engine and these settings: no frame reprojected in
  Balmora, Vivec, Ald-ruhn, Sadrith Mora, Caldera, Suran, Seyda Neen and Pelagiad, and 0–1% among the
  trees outside Pelagiad. A frame there takes the GPU 6.8 ms at 2160×2160 where it took 8.0 at 1728×1728
  the evening before.
- Played on a headset with a test package of the same engine and settings: three minutes and six
  minutes at 72 Hz (0.8% and 2.6% of the refreshes reprojected over the session, by SteamVR's count; 2
  and 7 dropped) and eight minutes at 90 Hz (below). It ran very well and looked clearly better than
  1.2.0.
- 90 Hz has become a choice, at 1920×1920 per eye: standing still, nothing reprojected on a street in
  Balmora and on the shore at Seyda Neen and 4% among trees, where release 1.2.0 had 1–7% and 14–37%;
  over a played eight minutes from the Ascadian Isles to Balmora, 6.7%. 72 Hz stays the default. For
  90 Hz run `setup.sh --refresh-rate 90` and set the four eye-resolution values to 1920 (it prints the
  lines). **If you had set 90 Hz under 1.2.0, SteamVR still has it**, and this release's 2160×2160 is
  for 72 Hz: `setup.sh` tells you so and what to do. That combination, 90 Hz at 2160×2160, was not measured.
- The game no longer crashes with anti-aliasing switched on, as long as nothing brings the depth copy
  back (soft particles, post-processing, the transparent postpass). It is still too slow to recommend.
- `setup.sh` no longer adds the Steam shortcut when no Steam client is running (it says so and stops):
  handing Steam something then starts a second Steam, which on the Frame can end with SteamOS resetting
  the first.

### For measuring

- `scripts/bench.sh` can have the graphics driver write down every render pass with the GPU's own clock
  (`gputrace=1`), and `scripts/benchtool.py gputrace` itemises a frame from it. The report has the
  frame's GPU time and SteamVR's dropped frames, and calls out a run in which no world was on screen.
- The script is safer to leave alone with a headset: it starts nothing unless the session's Steam is
  running and is the one the series began with, ends a series at the first run that does not start, ends
  an unattended one when somebody puts the headset on, cannot be interrupted while it puts your settings
  back, and leaves a launcher that is harmless if the script dies. `bench.sh --restore` puts back what a
  series saved. See [docs/BENCH.md](docs/BENCH.md).
- With `OPENMW_VR_LEVEL_HEAD` set, the game also shows no message that hides the world until somebody
  answers it (patch 10).

## 1.2.0 (2026-12-11)

### The frame rate

Releases 1.0 and 1.1.0 ran at half the display rate, 36 frames a second, with SteamVR filling in the
rest. This release keeps SteamVR's 72 Hz: in the places measured (unattended, 1728×1728 per eye) SteamVR
had to fill in between none and 5% of the frames in Performance mode, and up to 9% in the Balanced
profile. The places: among the trees outside Pelagiad (2–5%), and standing in Balmora, Vivec, Ald-ruhn,
Sadrith Mora, Caldera, Suran, Seyda Neen and Pelagiad village (0–1%). That list is from a re-measurement
made the evening of the release: two of the places first measured turned out not to be what their names
said (a hillside outside Balmora, a spot under water beside Vivec), which
[docs/PERFORMANCE.md](docs/PERFORMANCE.md#where-it-stands) sets out. The numbers came out the same or
better. Two things were in the way, and neither was the engine's
speed.

- **The graphics driver wrote trace markers.** SteamOS's Mesa, built with gpuvis tracing, wrote a line of
  text into the kernel's trace buffer at the start and end of every traced driver function, one of which
  runs for each OpenGL draw call. That kept the driver's thread busy for 17 ms a frame, and SteamVR
  holds a game that misses the display rate at half of it. The launcher now loads a small library
  (`lib/no_trace_marker.so`, source in `shim/`) that stops the markers for the game.
- **Every transparent object was drawn twice.** The engine's "transparent postpass" redraws them into a
  depth buffer that only post-processing shaders read. Among trees that is every leaf, and with it
  SteamVR still filled in a third of the frames at Pelagiad. The release ships a `settings.cfg` next to
  the game that turns the pass off; your own `settings.cfg` overrides it, and you want it back on
  (`[Post Processing] transparent postpass = true`) only if you add post-processing shaders that need
  the depth of transparent objects.

If you build from source, run `scripts/setup.sh` again after `build.sh`: the launcher it writes is what
loads the library. (A binary release is set up by its own `setup.sh` anyway.)

Nothing in the engine changed for either, and a play test on a headset found the picture as before.
SteamVR runs the game at 72 Hz, and that is the rate it keeps;
at 80 and 90 Hz it makes more frames but too many of them late. `setup.sh --refresh-rate 90` makes the
launcher ask SteamVR for another rate if you want to try. See [docs/PERFORMANCE.md](docs/PERFORMANCE.md).

### For measuring

- `scripts/bench.sh` runs a list of configurations one after another through Steam, each from the same
  save, and tabulates them: SteamVR's own count of reprojected frames over the measured part, the GPU
  time of the game's frames, frames per second, the engine's timers, and the CPU time each thread used
  per frame. It can run with nobody in the headset (`--unattended`), move the player to another place,
  set SteamVR's refresh rate and resolution per run, and compare two builds.
- `tools/vrstats.cpp` reads SteamVR's frame counters while the game runs, and can remove a SteamVR
  setting, which SteamVR's own tool cannot.
- An environment variable for benchmarks, `OPENMW_VR_LEVEL_HEAD`, makes the game take the head as level
  and facing forward (patch 10).

## 1.1.0 (2026-12-11)

Release 1.0 stopped installing when SteamOS 0.5 arrived, and it had no bindings of its own for the Frame's
controllers. This release fixes both.

### Runs on SteamOS 0.5, and keeps running across updates

- The game carries its own FFmpeg (in `lib/`) and has ICU built in. These are the two libraries whose
  versions changed in SteamOS 0.5 and left release 1.0 unable to start (`setup.sh` reported 8 missing
  libraries).
- `build.sh` works with CMake 4, which refuses the older bundled OpenSceneGraph, Bullet and OpenXR SDK
  without a compatibility setting.
- Fixes a crash on SteamOS 0.5 a few seconds after the world appears, seen at Pelagiad: a segmentation
  fault inside the graphics driver, triggered in the pass that draws transparent objects such as tree
  leaves. The engine of release 1.0 has the same crash on SteamOS 0.5; it did not happen on SteamOS 0.4.

### Native Steam Frame controls

- The controllers are bound through their own OpenXR profile, not through SteamVR's Oculus Touch
  emulation. Under emulation B, X and Y were one button, three D-pad directions were another, the bumpers
  copied the triggers and the right Menu button did nothing.
- A default layout that follows OpenMW's gamepad defaults, for right- and left-handed play:
  A activate, B inventory and back, X weapon, Y spell, Menu the game menu, View the VR menu, bumpers the
  quick-key radial and the journal, D-pad quick keys 1–4. The trigger also clicks in menus. The
  right-handed layout was played through on a headset; the left-handed one has not been yet.
  See [docs/CONTROLS.md](docs/CONTROLS.md).
- The game menu, quick keys, quick save and quick load can be bound to controller buttons.
- The stick dead zone is a setting (it was fixed at 20%).
- Bindings saved by release 1.0 are kept; the Frame profile gets its defaults the first time 1.1.0 starts.

### Behaviour and stability

- While the SteamVR dashboard is open or the headset is off, the game takes no input and pauses game time
  and sound.
- The XR session is shut down in order, which addresses the crash on quitting.
- Two sources of log noise are gone (about 60 OpenGL errors per second from the VR menu layers, and two
  "failed to open shader" messages at startup).

### Setup and tooling

- `setup.sh` finds Morrowind in any Steam library folder, takes `--morrowind-dir` for a copy outside Steam,
  lists only the expansions that are installed, and has `--uninstall`.
- New `scripts/check.sh` (checks that need no headset) and `scripts/measure.sh` (files a play session's
  frame statistics with the conditions it ran under).
- The release tarball is named by version: `openmw-vr-steam-frame-1.1.0-aarch64.tar.xz`.

### Credits

The Frame controller profile, focus handling, shutdown order and log-noise fixes are ported from
[astromaddie's fork](https://github.com/astromaddie/openmw-vr-steam-frame) ("OpenMW Frame"); each patch
names the commits it came from. The button layout, the bumper bindings, the bindable engine actions and
the saved-bindings upgrade are new here.

## 1.0 (2026-10-02)

First release: a native ARM64 build of OpenMW-VR `openmw-vr-0.51-rc1` for the Steam Frame, tested on
SteamOS 0.4.2 and 0.4.3, with three patches, a build script and a setup script.
