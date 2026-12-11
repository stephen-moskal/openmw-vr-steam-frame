# Changelog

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
