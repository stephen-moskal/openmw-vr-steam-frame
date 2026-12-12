# Building OpenMW-VR on the Steam Frame

Everything here runs **on the headset**. The Frame's SteamOS VR image already includes a full native
toolchain (on SteamOS 0.5.11: GCC 15.2, CMake 4.2, Ninja 1.13, Git, Python 3, autotools), so the build needs
nothing installed into the read-only OS and no cross-compiler. Building on the headset also guarantees the
result links against exactly the system libraries it will run with.

## Getting a shell on the headset

Use either:

- **Konsole in Desktop Mode** on the headset, or
- **SSH** from another computer (what we used). The Frame's user is `steamos`. On SteamOS that generally
  means giving the user a password in Desktop Mode (`passwd`) and enabling the SSH server
  (`sudo systemctl enable --now sshd`); then from your computer:

  ```sh
  ssh steamos@<headset-ip>
  # optional: key-based login and a short alias
  ssh-keygen -t ed25519 -f ~/.ssh/frame_ed25519 -N ""
  ssh-copy-id -i ~/.ssh/frame_ed25519.pub steamos@<headset-ip>
  printf 'Host frame\n  HostName <headset-ip>\n  User steamos\n  IdentityFile ~/.ssh/frame_ed25519\n  IdentitiesOnly yes\n' >> ~/.ssh/config
  ```

Then put this repository on the headset, for example `git clone https://github.com/stephen-moskal/openmw-vr-steam-frame.git ~/openmw-vr-steam-frame`,
or `scp -r openmw-vr-steam-frame frame:` from your computer.

## Running the build

```sh
systemd-run --user --collect --unit=openmw-vr-build -p Nice=19 -p MemoryHigh=6G -p MemoryMax=8G \
    ~/openmw-vr-steam-frame/scripts/build.sh
```

- `systemd-run --user` runs the build as a background service, so it survives an SSH disconnect.
  Running `scripts/build.sh` directly in a terminal works too.
- `Nice=19` keeps the build from competing with SteamVR, and the memory limits keep the compiler from
  pushing the rest of the system into swap. With 6 parallel jobs the build peaked at about 6 GB; the
  default is 4. Read [Memory pressure can crash the headset](#memory-pressure-can-crash-the-headset) first.
- Watch it with `tail -f ~/openmw-vr/logs/build.log`. `~/openmw-vr/logs/status` reads `RUNNING`, then `OK`
  or `FAILED <exit code>`.
- The script is resumable: run it again after a failure or an interruption and it skips finished steps,
  brings the source in line with the patches if they changed and lets Ninja continue where it stopped.
- A source build made by release 1.0 can be rebuilt in place: run the new `build.sh` in the same `ROOT`.
  It builds the private FFmpeg, re-points the build at it and recompiles what depends on it.
- Overrides: `JOBS=<n>` sets the number of parallel compile jobs (default 4; 6 is faster when nothing else
  is running, fewer if a compiler gets `Killed`), `ROOT=<dir>` builds somewhere other than `~/openmw-vr`,
  and `REF=<tag>` builds a different OpenMW-VR tag.

Pass overrides to `systemd-run` with `-E`, for example `-E JOBS=4`.

## What build.sh does

| Step | Details |
|---|---|
| Boost 1.83.0 | SteamOS ships Boost's runtime libraries but no headers or CMake files. OpenMW needs `program_options` and `iostreams`, so they're built as static libraries into `~/openmw-vr/deps`. Only `stream.hpp` is used from iostreams, so it's built without compression filters. |
| FFmpeg 7.1.6 | A small private FFmpeg, as shared libraries in `~/openmw-vr/deps/lib`: the formats Morrowind and common mods play (Bink, MP3, WAV, Ogg Vorbis, Opus, FLAC and a few video codecs), no external codec libraries, LGPL. The download is checked against a pinned SHA-256. See [Why FFmpeg and ICU are not SteamOS's](#why-ffmpeg-and-icu-are-not-steamoss). |
| Source | Shallow clone of the **`openmw-vr-0.51-rc1`** tag from `https://gitlab.com/madsbuvi/openmw` into `~/openmw-vr/src`. Not the `openmw-vr` branch: see [TECHNICAL-NOTES.md](TECHNICAL-NOTES.md#which-openmw-vr-source-to-build). |
| Patches | Applies the files in [`patches/`](../patches), in order, to a pristine copy of the tag and makes the checkout match it. This happens only when the tag or the patches differ from last time, and only files whose content changed are rewritten, so a changed patch costs a short rebuild. |
| Configure | CMake with Ninja, `Release`. OpenMW's options are set to download and statically link the libraries SteamOS doesn't have (table below). The launcher, editor and wizard (Qt tools) aren't built. |
| Build | `cmake --build -- -k 0`: Ninja keeps compiling past a failure so one run shows every broken file. |

### Where each dependency comes from

| From SteamOS (dynamically linked) | Downloaded and linked statically by OpenMW's CMake | Built by build.sh |
|---|---|---|
| SDL2, OpenAL Soft, LuaJIT, SQLite, LZ4, zlib, FreeType, libpng, libjpeg, X11, OpenGL (libglvnd → Mesa Zink) | OpenSceneGraph 3.6.5 (OpenMW's fork, commit `01cc2b58`), Bullet 3.17 (double precision), MyGUI 3.4.3, recastnavigation (OpenMW's fork, `03259f32`), yaml-cpp (`c2680200`), ICU 70.1 (with OpenMW's data filter), OpenXR SDK `release-1.0.24` (static loader with bundled jsoncpp) | Boost 1.83.0 (`program_options`, `iostreams`, static); FFmpeg 7.1.6 (shared, shipped in the release's `lib/`) |

The OpenXR loader is built into the binary, so nothing needs installing for OpenXR either. At runtime it
reads `~/.config/openxr/1/active_runtime.json`, which on the Frame points at SteamVR's ARM64 runtime.

### CMake options and why

| Option | Why |
|---|---|
| `OPENMW_USE_SYSTEM_OSG/BULLET/MYGUI/YAML_CPP=OFF` | Not packaged on SteamOS; OpenMW fetches pinned versions |
| `OPENMW_USE_SYSTEM_RECASTNAVIGATION=OFF` | Same (this is OpenMW's default) |
| `CMAKE_PREFIX_PATH=~/openmw-vr/deps`, `Boost_USE_STATIC_LIBS=ON` | Use the Boost built above |
| `CMAKE_POLICY_VERSION_MINIMUM=3.5` | CMake 4 refuses projects that declare a minimum version below 3.5, which the bundled OpenSceneGraph (2.8), Bullet (2.4.3) and OpenXR SDK (3.0) do |
| `OPENMW_USE_SYSTEM_ICU=OFF` | OpenMW's own static ICU, so a SteamOS ICU update can't break the binary ([patch 04](../patches/04-bundled-icu-with-ninja.patch) makes that build work under Ninja) |
| `CMAKE_BUILD_RPATH=$ORIGIN/lib` | A packaged release finds its FFmpeg in `lib/` next to the binaries. In the build tree that directory doesn't exist and the loader goes on to `~/openmw-vr/deps/lib`, which CMake adds by itself |
| `CMAKE_CXX_FLAGS="-include cstdint"` | Some pinned dependencies predate GCC 13, which stopped including `<cstdint>` transitively; a precaution for GCC 15 |
| `BUILD_OPENMW_VR=ON`, `BUILD_OPENMW=ON`, `BUILD_MWINIIMPORTER=ON` | The VR game, the same engine without VR, and the Morrowind.ini importer `setup.sh` uses |
| `BUILD_LAUNCHER/OPENCS/WIZARD=OFF` | Qt tools aren't needed and would pull in more of Qt |
| Other `BUILD_*` tools `OFF` | Not needed to play; saves build time |

## Patches

| Patch | Why the Frame needs it |
|---|---|
| [`01-skip-osgdb-dae-without-collada.patch`](../patches/01-skip-osgdb-dae-without-collada.patch) | SteamOS has no COLLADA DOM, so the fetched OpenSceneGraph never builds its `.dae` plugin, and OpenMW's configure step fails on the missing `osgdb_dae` target. The patch drops the plugin when COLLADA is missing. Vanilla Morrowind models are NIF, so only some mods notice. |
| [`02-shadowmanager-guard.patch`](../patches/02-shadowmanager-guard.patch) | OpenMW-VR's VR GUI and laser pointer set up their render state before OpenMW has created its ShadowManager, which aborts startup with "No ShadowManager exists yet". The patch only disables shadows on them once a ShadowManager exists. The upstream source already comments out a third such call for the same reason. |
| [`03-larger-vr-ui.patch`](../patches/03-larger-vr-ui.patch) | Makes every auto-sized VR menu and HUD panel about a third larger (768 instead of 1024 pixels per meter), so Morrowind's small text is easier to read. The panels' render textures keep their size, so it costs no GPU time. Optional. |
| [`04-bundled-icu-with-ninja.patch`](../patches/04-bundled-icu-with-ninja.patch) | OpenMW's bundled-ICU build doesn't tell Ninja which libraries it produces, so the build stops at once with "no known rule to make libicui18n.a". The patch declares them. |
| [`05-frame-controller-profile.patch`](../patches/05-frame-controller-profile.patch) | Native bindings for the Frame controllers and their default layout ([CONTROLS.md](CONTROLS.md)); without it SteamVR presents them as emulated Oculus Touch with several buttons merged. Also makes the game menu and quick keys bindable, the stick dead zone a setting, and carries bindings saved by an earlier release forward. |
| [`06-xr-focus.patch`](../patches/06-xr-focus.patch) | While the SteamVR dashboard is open or the headset is off: no input reaches the game, and game time and sound pause. |
| [`07-xr-shutdown.patch`](../patches/07-xr-shutdown.patch) | Shuts the XR session down in order (spaces, session, instance; render threads before the GUI), the cause of the crash on quitting. |
| [`08-render-cleanups.patch`](../patches/08-render-cleanups.patch) | Removes two sources of log noise: mipmap requests on depth-stencil textures (about 60 OpenGL errors a second) and lookups of two GUI shaders that don't exist. |
| [`09-depth-stencil-copy.patch`](../patches/09-depth-stencil-copy.patch) | On SteamOS 0.5 the game crashed inside the graphics driver wherever transparent objects were in view. The trigger is a depth-only copy of a packed depth-stencil buffer before the transparent pass; the patch copies depth and stencil together. See [TECHNICAL-NOTES.md](TECHNICAL-NOTES.md#the-transparent-pass-crash-on-steamos-05). |
| [`10-bench-level-head.patch`](../patches/10-bench-level-head.patch) | A measuring aid, off unless `OPENMW_VR_LEVEL_HEAD` is set: the head is taken as level and no message that hides the world is shown, so that [`scripts/bench.sh`](BENCH.md) can measure with nobody in the headset. |
| [`11-skip-unused-opaque-depth-copy.patch`](../patches/11-skip-unused-opaque-depth-copy.patch) | The engine copied the whole depth buffer in the middle of every frame for effects that are off by default; on the Frame's tile-based GPU that ends the render pass half-way, and among trees it accounted for most of the frames that arrived late at the larger sizes. It is copied only when something reads it. See [PERFORMANCE.md](PERFORMANCE.md#after-120-a-sharper-picture). |
| [`12-draw-into-the-runtime-image.patch`](../patches/12-draw-into-the-runtime-image.patch) | Each eye's finished picture is drawn straight into the image SteamVR hands out, where it was drawn into a buffer and copied: one full-size pass per eye less in every frame. |
| [`13-vr-menu-textures-without-multisampling.patch`](../patches/13-vr-menu-textures-without-multisampling.patch) | The VR menu layers asked for "1 sample", which made the driver draw the HUD's texture multisampled and resolve it in every frame. See [PERFORMANCE.md](PERFORMANCE.md#what-the-gpu-does-in-a-frame). |

Patches 05 to 08 include work ported from [astromaddie's fork](https://github.com/astromaddie/openmw-vr-steam-frame);
each patch file says which of its commits it came from.

`scripts/check.sh` checks, without a headset, that every patch applies in order to a clean checkout of
the pinned tag and that the patched VR scripts still parse. Run it after changing a patch.

## Build output

`~/openmw-vr/build` is also the install: the engine runs in place, with its local `openmw.cfg` pointing at
`./resources`. The files that matter are `openmw_vr`, `openmw`, `openmw-iniimporter`, `openmw.cfg`,
`defaults.bin`, `overrides.bin`, `gamecontrollerdb.txt`, `openxrinteractionprofiles.xml` and `resources/`,
plus the FFmpeg libraries in `~/openmw-vr/deps/lib`. `scripts/package.sh` copies exactly those into the
binary release (the FFmpeg libraries into its `lib/`).

## Why FFmpeg and ICU are not SteamOS's

Release 1.0 linked against SteamOS's FFmpeg and ICU. SteamOS 0.5 replaced both (FFmpeg 7 → 8, ICU 74 → 78),
the library names changed with them, and the 1.0 binary could no longer start: `setup.sh` listed eight
missing libraries. Whether this OpenMW builds against FFmpeg 8 at all is untested. Since 1.1.0 the build makes its own FFmpeg 7.1 and links
OpenMW's bundled ICU statically, so neither depends on the SteamOS of the day. The remaining SteamOS
libraries (SDL2, OpenAL, LuaJIT and the system ones) have kept their names for years.

## Timing and resources

Measured on the Frame (Snapdragon 8 Gen 3, 8 cores; SteamVR running), 6 parallel jobs, nice 19:

| Phase | Time |
|---|---|
| Boost download and build | about 1 minute |
| Clone, patch, configure (includes downloading the dependencies) | under 1 minute |
| Compile and link (from scratch, 1777 steps) | about 35 minutes with 6 jobs; expect longer with the default 4 |
| Rebuild after switching from the branch to the release tag | 16 minutes (323 steps) |

On SteamOS 0.5.11 (December 2026, release 1.1.0), with the default 4 jobs, SteamVR running and the
Performance profile: Boost 1 minute, FFmpeg 1.5 minutes, compile and link 31 minutes for 1787 steps
(including the bundled ICU). The hottest sensor read 94 °C during the compile, with no cooling device
active. After a patch changes, `build.sh` rewrites only the source files that differ, so a rebuild takes
seconds to a few minutes.

Disk: 3.4 GB under `~/openmw-vr` for release 1.1.0 (build 1.8 GB, downloads 1.3 GB). Memory: the Lua-binding sources need about 1.2 GB per compiler, and
with 6 jobs the build peaked just under the 6 GB `MemoryHigh` limit without any compiler being killed.

## Memory pressure can crash the headset

On SteamOS 0.4.3 (kernel `6.18.0-ge66bc2ca6f8c`) the headset **crashed and rebooted** during a build: a
kernel NULL-pointer dereference in `kswapd0`, the kernel thread that reclaims memory when it runs low. At
the time the build was compiling OpenSceneGraph with 6 jobs while SteamVR was running and Steam was
installing a large game. Three earlier builds with the same settings on SteamOS 0.4.2 were fine. To make it
less likely:

- pause Steam downloads and installs, and close games, before building
- keep the default `JOBS=4` (or lower) and the `MemoryHigh`/`MemoryMax` limits
- don't wear the headset during the build. A crash only costs a reboot: `/home` is journaled ext4 and
  `build.sh` resumes where it stopped.

## Updating

- **A new release of these scripts:** update the checkout, run `scripts/build.sh`, then
  **`scripts/setup.sh` again**. `setup.sh` rewrites the launcher, and from release 1.2.0 the launcher is
  what loads the library that stops the graphics driver's trace markers: with a launcher written by an
  earlier release the game still runs at half the frame rate. From release 1.3.0 it also sets the
  graphics driver's tuner, without which the larger picture of that release misses frames outdoors.
  Your settings and saves are left alone.
- **A new OpenMW-VR release:** `REF=<new tag> scripts/build.sh`. The script switches the checkout,
  re-applies the patches and rebuilds what changed. A patch that no longer applies stops the build;
  check whether upstream fixed that issue and drop or refresh the patch.
- **A SteamOS update:** the build keeps working as long as SteamOS keeps the names of the libraries it
  still takes from it (SDL2, OpenAL, LuaJIT and system libraries). If
  `ldd ~/openmw-vr/build/openmw_vr | grep "not found"` prints anything, delete `~/openmw-vr/build` and run
  `build.sh` again.

## Uninstalling

`scripts/setup.sh --uninstall` removes the launcher and lists what else is on the headset. To remove
everything by hand:

```sh
rm -rf ~/openmw-vr ~/openmw-vr-steam-frame      # build, binaries, launcher, scripts
rm -rf ~/.config/openmw ~/.local/share/openmw   # OpenMW settings, logs and saved games
```

Then remove **OpenMW-VR** from the Steam library (Manage → Remove non-Steam game from your library).
Your Morrowind installation isn't touched by any of this.
