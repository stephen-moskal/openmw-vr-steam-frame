# OpenMW-VR for the Steam Frame — prebuilt aarch64 release

A native ARM64 build of [OpenMW-VR](https://gitlab.com/madsbuvi/openmw) (OpenMW with OpenXR VR support,
by Mads Buvik Sandvei) that runs standalone on Valve's Steam Frame under SteamOS. It talks to SteamVR's
native ARM64 OpenXR runtime directly: no PC, no streaming, no x86 emulation.

You need:

- a Steam Frame on SteamOS (`BUILDINFO.txt` names the exact build this was made on)
- The Elder Scrolls III: Morrowind from Steam (app 22320) installed on the headset
- a terminal on the headset (SSH, or Konsole in Desktop Mode)

## Install

1. Copy the tarball to the headset and unpack it into `~/openmw-vr`:

   ```sh
   mkdir -p ~/openmw-vr
   tar -C ~/openmw-vr -xJf openmw-vr-steam-frame-*-aarch64.tar.xz
   ```

2. With Steam running on the headset, run the setup script of the release you unpacked:

   ```sh
   ~/openmw-vr/openmw-vr-steam-frame-*-aarch64/setup.sh
   ```

   It finds Morrowind in your Steam libraries, checks that every library resolves, points OpenMW at
   Morrowind (`~/.config/openmw/openmw.cfg`), writes recommended settings
   (`~/.config/openmw/settings.cfg`), creates the launcher `~/openmw-vr/OpenMW-VR` and adds it to your
   Steam library. Files that already exist are left alone. If your Morrowind is not in a Steam library,
   add `--morrowind-dir "<folder that contains Data Files>"`.

3. In the headset, launch **OpenMW-VR** from the Steam library (it is listed with non-Steam games).

**Updating from an earlier release:** unpack the new one next to the old one and run its `setup.sh`. The
launcher then starts the new release; your saves, settings and the Steam library entry stay as they are.
Delete the old release's directory when you are happy with the new one. If you had set a display rate
above 72 Hz with an earlier release, SteamVR still has it, and `setup.sh` says what to do: this release's
larger picture is for 72 Hz ([below](#frame-rate-and-picture)).

## Frame rate and picture

The game runs at SteamVR's 72 Hz and draws each eye at the panels' own 2160×2160; in the places we
measured it keeps that rate. Four things make it so, and each can be undone:

- The launcher loads `lib/no_trace_marker.so`, which keeps SteamOS's graphics driver from writing a
  trace marker at every draw call (take that line out of `~/openmw-vr/OpenMW-VR` to trace the game with
  gpuvis).
- The launcher asks the graphics driver to measure which of its two ways of drawing is faster
  (`TU_AUTOTUNE_ALGO=profiled`; take the line out to leave the driver to itself).
- The `settings.cfg` in this directory turns off OpenMW's transparent postpass (set
  `[Post Processing] transparent postpass = true` in your own `settings.cfg` if you add post-processing
  shaders that need the depth of transparent objects).
- The same file sets the size of each eye's picture and the texture filtering. Your own
  `~/.config/openmw/settings.cfg` overrides it. For the size SteamVR recommends (1728×1728 by default;
  with these lines SteamVR's own resolution setting for the game decides again), put this under `[VR]`:

  ```
  left eye resolution x = auto
  left eye resolution y = auto
  right eye resolution x = auto
  right eye resolution y = auto
  ```

  A number of pixels in place of `auto` sets the size itself.

The size was measured in SteamOS's Performance and Balanced profiles. **If the game stutters**, check in
this order: that `grep TU_AUTOTUNE ~/openmw-vr/OpenMW-VR` prints a line (if not, run `setup.sh` again);
that SteamVR runs the game at 72 Hz; that SteamOS is not in a power-saving profile; and then set the
four values above to `auto`.

`setup.sh --refresh-rate 90` makes the launcher keep SteamVR's display rate for the game at 90 Hz, and
names the four lines to set for it (1920 in place of `auto`): at 90 Hz the game keeps the rate with a
picture of 1920×1920 in towns and on open ground, and misses a few frames in a hundred among trees. To
go back, run `setup.sh --refresh-rate 72` and start the game once (72 Hz is what SteamVR uses by
itself).

## Controls

`CONTROLS.md` in this directory has the full layout. In short: left stick to move, right stick to turn,
right trigger to attack or cast, hold the right grip for the laser pointer and press A or the trigger to
activate what it points at, B for the inventory, X and Y to ready weapon and spell, Menu for the game
menu.

## If setup.sh reports missing libraries

This release carries its own FFmpeg (`lib/`) and has ICU built in, the two libraries SteamOS updates have
changed so far. It still uses SteamOS's SDL2, OpenAL, LuaJIT and system libraries. If a future SteamOS
replaces one of those with an incompatible version, build from source with the
[openmw-vr-steam-frame](https://github.com/stephen-moskal/openmw-vr-steam-frame) scripts (about 35 minutes
on the headset) or look there for a newer release.

## Removing it

`setup.sh --uninstall` removes the launcher and lists what else is on the headset (the release directory,
the Steam library entry, settings and saves) so you can remove what you want gone. It never deletes saves
or settings itself.

## Contents

| Path | What it is |
|---|---|
| `openmw_vr` | OpenMW-VR, the VR game |
| `openmw` | the same engine without VR (flat screen) |
| `openmw-iniimporter` | imports Morrowind.ini settings; setup.sh uses it |
| `lib/` | the FFmpeg libraries this build uses (LGPL; see `BUILDINFO.txt`), and `no_trace_marker.so`, which the launcher loads so that SteamOS's graphics driver writes no trace markers for the game (source in `shim/`) |
| `settings.cfg` | defaults this build adds for the Frame; anything in your own `~/.config/openmw/settings.cfg` overrides it |
| `openmw.cfg`, `defaults.bin`, `resources/`, ... | engine data; the release runs in place |
| `setup.sh` | the one-time setup described above |
| `CONTROLS.md` | the controller layout |
| `patches/` | the changes made to the upstream source for the Frame |
| `licenses/` | OpenMW (GPL-3.0) and the libraries shipped with it or linked in |
| `BUILDINFO.txt` | exact source revision and build environment |

## Source

OpenMW-VR is licensed under the GPL-3.0. This build is the upstream tag named in `BUILDINFO.txt` with the
patches in `patches/` applied. The build scripts and full documentation are at
https://github.com/stephen-moskal/openmw-vr-steam-frame. Morrowind's game data is not included; you need
your own copy.
