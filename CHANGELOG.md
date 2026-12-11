# Changelog

## 1.2.0 (in preparation)

### The frame rate

- The game keeps up with the display. In the test scene (outdoors in Pelagiad, Performance mode,
  1728×1728 per eye, measured unattended) it runs at 72 fps on a 72 Hz display and at 89 fps on a 90 Hz
  one. Releases 1.0 and 1.1.0 ran the same scene at 36 fps.
- The cause was outside the game. SteamOS's graphics driver (Mesa, built with gpuvis tracing) wrote a line
  of text into the kernel's trace buffer at the start and end of every traced driver function, one of
  which runs for each OpenGL draw call. That kept the driver's thread busy for 17 ms a frame, and SteamVR
  holds a game that misses the display rate at half of it. The launcher now loads a small library
  (`lib/no_trace_marker.so`, source in `shim/`) that stops the markers for the game. Nothing in the engine
  changed for this.
- At 72 Hz the frames arrive unevenly (about one refresh in six shows no new frame); at 90 Hz they do
  not. SteamVR runs the game at 72 Hz unless told otherwise; see
  [docs/PERFORMANCE.md](docs/PERFORMANCE.md#setting-the-refresh-rate).

### For measuring

- `scripts/bench.sh` runs a list of configurations one after another through Steam, each from the same
  save, and tabulates them: frames per second, late frames, the engine's timers, SteamVR's summary, and
  the CPU time each thread used per frame. It can run with nobody in the headset (`--unattended`), set
  SteamVR's refresh rate and resolution per run, and compare two builds.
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
