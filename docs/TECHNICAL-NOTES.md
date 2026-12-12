# Technical notes

What we learned about the Steam Frame while getting OpenMW-VR to run on it, why the build looks the way it
does, and every problem we hit with its cause and fix. Facts are from our headset unless marked otherwise.

## The platform

| | |
|---|---|
| SoC | Qualcomm Snapdragon 8 Gen 3 (SM8650): 8 cores (1 Cortex-X4, 5 Cortex-A720, 2 Cortex-A520), Adreno 750 GPU |
| Memory | 16 GB (15 GiB usable) plus 7.6 GiB zram swap |
| OS | SteamOS, `VARIANT_ID=vr`. October 2026: 0.4.2 (build 20260928.6175029) and 0.4.3 (build 20260930.6234839), Linux 6.18, glibc 2.39. December 2026: 0.5.11 (build 20261201.6121205), Linux 7.2 |
| Storage | Read-only btrfs root (10 GB, replaced by updates); `/home` is its own ext4 partition (~929 GB), which survives updates |
| User | `steamos` (Steam library under `~/.local/share/Steam`) |
| Preinstalled tools | GCC, CMake, Ninja, Git, Python 3, autotools, rsync, podman, flatpak, `steamos-add-to-steam`, `steamosctl`. Versions move with SteamOS: GCC 15.1.1, CMake 3.29.2 and Ninja 1.12.0 on 0.4; GCC 15.2.1, CMake 4.2.3 and Ninja 1.13.2 on 0.5.11 |
| Session | `gamescope` runs with `--backend openvr`: Steam's UI and flat games appear as SteamVR overlays. Steam launches games on Xwayland display `:0`; Desktop Mode adds a nested Plasma session on `:2`. |

## The VR stack

SteamVR runs **natively on ARM64** from `/opt/steamvr`: `bin/linuxarm64/` has `vrserver`, `vrcompositor`
and `vrclient.so`. `bin/linux64/` (x86-64) and `bin/androidarm64/` client libraries and the Windows
manifests (for Proton) ship alongside.

The OpenXR runtime is SteamVR's ARM64 client:

```
~/.config/openxr/1/active_runtime.json -> /opt/steamvr/steamxr_linuxarm64.json
  "library_path" : "bin/linuxarm64/vrclient.so"
```

The runtime offers, among others: `XR_KHR_opengl_enable`, `XR_KHR_opengl_es_enable`, `XR_MNDX_egl_enable`,
`XR_KHR_vulkan_enable(2)`, `XR_KHR_composition_layer_depth`, `XR_KHR_visibility_mask`,
`XR_VALVE_frame_controller_interaction`, `XR_EXT_eye_gaze_interaction`, `XR_EXT_hand_tracking`,
`XR_FB_display_refresh_rate`, `XR_FB_foveation`, `XR_META_performance_metrics`. Its system name is
"SteamVR/OpenXR : cv". It recommends 1728×1728 per eye (maximum 8192) and offers five OpenGL swapchain
formats and the VIEW, LOCAL and STAGE reference spaces. OpenMW-VR sessions ran at 72 Hz in October.

Seen on SteamOS 0.5.11 (December 2026): the compositor lists display modes at 72, 80, 90, 96, 108, 120 and
144 Hz (`journalctl --user | grep "Trying to match desired rate" -A8`), the headset's default is 90 Hz,
and the driver reports the area the lenses hide as 15.64% of each eye. The runtime also names
`XR_FB_space_warp`, `XR_EXT_frame_synthesis`, `XR_KHR_composition_layer_cylinder`, `XR_EXT_dpad_binding`
and `XR_KHR_generic_controller`. None of these is used by OpenMW-VR yet; see [PERFORMANCE.md](PERFORMANCE.md).

SteamVR identifies an app by an *app key*. Launched from the Steam library, OpenMW-VR is
`steam.app.<shortcut id>` (ours: `steam.app.3741769447`). Launched from a shell it's
`system.generated.openxr.openmw_vr.openmw_vr`. Per-app SteamVR settings live under that key in
`~/.config/openvr/config/steamvr.vrsettings`; an entry there looks like
`"steam.app.<id>": {"preferredRefreshRate": 120, "resolutionOverride": 2064}`.

## Controllers

The Frame's controllers are a gamepad split in two. SteamVR's own description of them is
`/opt/steamvr/drivers/frame_controller/resources/input/frame_controller_profile.json`:

| Hand | Inputs |
|---|---|
| Both | thumbstick (with click), trigger, grip, bumper, system button, haptics |
| Left | D-pad (four buttons), View |
| Right | A, B, X, Y, Menu |

OpenXR presents them natively as `/interaction_profiles/valve/frame_controller_valve` when the app
enables `XR_VALVE_frame_controller_interaction`. An app that doesn't suggest bindings for that profile
gets an emulated controller instead; for OpenMW-VR as upstream ships it, that is Oculus Touch. The
emulation is defined in `frame_controller_remapping.json` in the same directory, and it merges buttons:

| What the app sees (Touch) | Frame buttons that produce it |
|---|---|
| Right A | A |
| Right B | B, X and Y |
| Left X | D-pad down |
| Left Y | D-pad left, right and up |
| Left Menu | View |
| Either trigger | that hand's trigger and its bumper |
| (nothing) | right Menu |

That is why release 1.0 had seven of the Frame's buttons duplicated or dead. Since 1.1.0 the profile
database (`files/openxrinteractionprofiles.xml`) and the default bindings
(`files/data/scripts/omw/vr/inputs/defaultBindings*Handed.lua`) have the Frame profile
([patch 05](../patches/05-frame-controller-profile.patch), [CONTROLS.md](CONTROLS.md)).

How OpenMW-VR's bindings work, for anyone changing them:

- The XML lists, per profile, which inputs exist. The engine creates one OpenXR action per input and
  suggests it for that profile. One path the runtime doesn't know fails the whole profile.
- The Lua tables map game actions to those inputs per profile and per hand; a binding holds one input
  per controller. Buttons fire on release, so that a long press can mean something else.
- Three action sets decide what is live: *Gameplay*, *Interaction* (the pointer is out) and *Menu*. The
  trigger attacks only in Gameplay, which is what lets it click in the other two.
- Bindings are saved per player (`player_storage.bin`), seeded from the defaults the first time. Patch 05
  adds the defaults of a profile that a saved binding has no entry for, so a new controller doesn't come
  up unbound.
- The game menu, quick keys and quick save/load are engine actions with no script handler. Patch 05
  exposes them to the binding scripts through `vr._executeAction`.
- The profile, both hands' poses, the trigger, grip, stick, A/B/X/Y, D-pad, View and Menu paths were
  validated on a headset by astromaddie's fork; the bumper paths (`/input/bumper/click`) are added here.

## Graphics

- OpenGL is **Mesa's Zink** (OpenGL on Vulkan) over **Turnip**, the Adreno 750 Vulkan driver, from Valve's
  `deckard-mesa` (26.3.0-devel on SteamOS 0.4.3, 27.0.0-devel on 0.5.11). GLX on gamescope's Xwayland reports OpenGL 4.6 in both core and
  compatibility profiles. EGL and OpenGL ES 3.2 work too.
- `zink_dri.so` is the only OpenGL driver installed; there is no freedreno GL driver to try instead.
- Zink exposes `GL_OVR_multiview` and `GL_OVR_multiview2`, which matters for [performance](PERFORMANCE.md).
- On Linux, OpenMW-VR compiles with `XR_USE_GRAPHICS_API_OPENGL`, `XR_USE_PLATFORM_XLIB` and
  `XR_USE_PLATFORM_EGL`. Because it renders through SDL2 with GLX, it hands SteamVR an
  `XrGraphicsBindingOpenGLXlibKHR`. That's the same path [SteamFrameRaylibQuickstart](https://github.com/Dinsmoor/SteamFrameRaylibQuickstart)
  uses successfully, which is what made us confident it would work.
- **SteamVR on the Frame handles OpenGL image orientation correctly.** Don't flip OpenGL swapchain images;
  see [the upside-down menus](#upside-down-menus-and-a-misleading-fix) below.
- **Turnip can tell what it did, and be told how to draw.** `MESA_GPU_TRACES=print_csv` with
  `MESA_GPU_TRACEFILE=<file>` writes every render pass with the GPU's own timestamps (`scripts/bench.sh`
  uses it, [BENCH.md](BENCH.md#what-the-gpu-did-gputrace1)). `TU_AUTOTUNE_ALGO` chooses how the driver
  decides between drawing a pass in tiles and drawing it directly (`bandwidth`, the default, `profiled`,
  `profiled_imm`, `prefer_sysmem`, `prefer_gmem`), `TU_AUTOTUNE_FLAGS` has `big_gmem`, `tune_small` and
  `preempt_optimize`, and `TU_DEBUG` has `sysmem`, `gmem`, `nolrz` and more. The names are read out of
  SteamOS 0.5.11's driver; an unknown value is answered with a warning and the default. The launcher
  sets `TU_AUTOTUNE_ALGO=profiled`, [for a quarter of the GPU time](PERFORMANCE.md#tiled-or-direct).

## Why a native ARM64 build, and what about FEX

The Frame runs x86 software through FEX: Steam ships it as a compatibility tool (`steamapps/common/FEX-Emu`,
plus `FEXBash`), along with x86-64 Mesa drivers for emulated programs. FEX isn't registered with
`binfmt_misc`, so x86 binaries don't run transparently from a shell. None of that is needed here:

- OpenMW-VR publishes only Windows binaries. On Linux it has to be built from source anyway, and building
  for aarch64 is no harder than for x86-64.
- A native build talks to SteamVR's native OpenXR runtime in-process, with no emulation cost on a
  CPU-heavy engine.

The Windows release under Proton is a possible alternative we didn't test. Proton ARM64's OpenXR bridge
(`wineopenxr.so`) references `XR_KHR_opengl_enable`, so it might work, but the whole engine would run under
x86 emulation.

## Which OpenMW-VR source to build

OpenMW-VR's install docs say to build the `openmw-vr` branch of `gitlab.com/madsbuvi/openmw` on Linux.
**Build the `openmw-vr-0.51-rc1` tag instead.**

| | `openmw-vr` branch | `openmw-vr-0.51-rc1` tag |
|---|---|---|
| Commit | `c87d820`, 2026-05-01, "Merge tag 'openmw-51-rc2' into openmw-vr" | `56a8e01`, 2026-05-23, "Fix menu positioning" |
| Compiles on Linux | No, five merge leftovers (below) | Yes |
| VR menus | Drawn upside down and misplaced; the laser pointer misses | Correct |

The branch is the upstream OpenMW 0.51 RC2 merge before it was finished. The tag is 71 files
(+2076/−1244 lines) further along: a reworked VR menu and settings UI in Lua, OpenXR session and input
fixes, and fixes for every compile break below. Notably, it also removes a texture-matrix flip from MyGUI's
render manager. On the branch that flip draws every VR GUI panel upside down.

Compile breaks on the branch, all fixed in the tag:

1. `components/xr/interactionprofiles.cpp` and `apps/openmw/mwvr/openxrinput.cpp` include
   `<extern/oics/tinyxml.h>`, but the bundled tinyxml lives in `extern/oics/tinyxml/`.
2. `apps/openmw/mwvr/vrinputmanager.cpp` includes `<extern/oics/ICSInputControlSystem.h>` instead of
   `<oics/ICSInputControlSystem.h>`.
3. `apps/openmw/mwworld/worldimp.cpp` still uses `mDistanceToFacedObject` / `getFacedObject()`, which upstream
   renamed to `...FocusObject`.
4. `vrpointer.cpp` passes a `bool` "force shaders" argument that `SceneManager::recreateShaders()` no longer
   takes.
5. `MWWorld::World` is abstract: `getActivationDistancePlusTelekinesis()` is declared in `MWBase::World` but
   was dropped from the implementation (the source marks it `MERGETODO`).

Our fixes for the branch are kept in [`attic/`](attic) for reference only.

## Building

See [BUILDING.md](BUILDING.md). In short: build on the headset against SteamOS's libraries; let OpenMW's
CMake fetch and statically link the libraries SteamOS lacks; build Boost's two libraries ourselves; apply
three patches.

## Runtime configuration

- `~/.config/openmw/openmw.cfg` points at `~/.local/share/Steam/steamapps/common/Morrowind/Data Files` and
  lists the content files explicitly. `openmw-iniimporter -g` would sort them by modification time, and
  Steam's install timestamps make `Bloodmoon.esm` the oldest. The importer is still used without `-g` for
  the 560 `fallback=` values, the BSA list (Morrowind, Tribunal, Bloodmoon) and `encoding=win1252`.
- The build directory's own `openmw.cfg` (relative paths: `resources=./resources`,
  `data=./resources/vfs-mw`) is read first, so the engine runs in place. User settings and saves go to
  `~/.config/openmw` and `~/.local/share/openmw`.
- **Settings come in three layers.** OpenMW reads `defaults.bin` next to the binary, then a
  `settings.cfg` next to the binary if there is one, then `~/.config/openmw/settings.cfg`; the log lists
  them as "Loading settings file". The middle one is how this build changes a default for everyone
  without touching the player's file ([`config/game-settings.cfg`](../config/game-settings.cfg), copied
  there by `build.sh`): whatever the player sets still wins. Keep it to settings the engine has and to
  well-formed lines (`scripts/check.sh` checks both): it is read by every player's game.
- Morrowind's Proton prefix (`steamapps/compatdata/22320`) isn't used.
- The Steam shortcut targets `~/openmw-vr/OpenMW-VR`, a shell script that sets
  `OPENMW_DISABLE_CRASH_CATCHER=1` (see below), loads the
  [trace-marker library](#the-driver-thread-that-was-writing-text) and `exec`s `openmw_vr`.
  `steamos-add-to-steam` adds it, the same way Desktop Mode's "Add to Steam" does. Steam then runs it
  natively, not in a Steam Linux Runtime container, which matters because the binary links against
  SteamOS's own libraries. Steam passes the launcher the shortcut's id as `SteamAppId`; SteamVR knows the
  game as `steam.app.<that id>`.

## Problems we hit, in order

| Symptom | Cause | Fix |
|---|---|---|
| CMake: `Target "osgdb_dae" not found` | No COLLADA DOM on SteamOS, so no `.dae` plugin | [Patch 01](../patches/01-skip-osgdb-dae-without-collada.patch) |
| Compile errors in VR sources | Building the unfinished `openmw-vr` branch | Build the `openmw-vr-0.51-rc1` tag |
| Error box "No ShadowManager exists yet" right after the session starts | The VR GUI and pointer call `ShadowManager::instance()` before the RenderingManager creates it | [Patch 02](../patches/02-shadowmanager-guard.patch) |
| Main menu upside down and mirrored; buttons in the wrong place; pointer misses | Branch only: an extra texture-matrix flip in the MyGUI render manager flips every GUI panel inside the eye images | Build the tag. *Not* a swapchain flip; see below |
| Game won't close from the headset; `openmw_vr` ignores SIGTERM | A crash during shutdown (`xrDestroySpace` on an invalid handle, then glibc's "corrupted size vs. prev_size") after which OpenMW's crash catcher hangs | `OPENMW_DISABLE_CRASH_CATCHER=1` in the launcher; `pkill -KILL -x openmw_vr` if one is stuck |
| UI text small and soft | Each VR panel samples the 1280×720 GUI from a 1024×1024 render texture, and auto-sized panels use 1024 px per meter | Font size 18 and [patch 03](../patches/03-larger-vr-ui.patch); see [PERFORMANCE.md](PERFORMANCE.md) for why the render texture wasn't enlarged |
| Soft image, 33–40 fps | GPU and CPU time per frame are over the 13.9 ms budget at 72 Hz | [PERFORMANCE.md](PERFORMANCE.md) |
| Release 1.0 refuses to install on SteamOS 0.5: `setup.sh` lists 8 missing libraries | SteamOS 0.5 replaced FFmpeg 7 with 8 and ICU 74 with 78; the binary was linked against the old names | Since 1.1.0 the build makes its own FFmpeg and links ICU statically ([BUILDING.md](BUILDING.md#why-ffmpeg-and-icu-are-not-steamoss)) |
| Configure fails on SteamOS 0.5: "Compatibility with CMake < 3.5 has been removed" | CMake 4 refuses the minimum versions the bundled OpenSceneGraph, Bullet and OpenXR SDK declare | `-DCMAKE_POLICY_VERSION_MINIMUM=3.5` in `build.sh` |
| Build stops at once: "libicui18n.a, needed by 'openmw', missing and no known rule to make it" | OpenMW's bundled-ICU step doesn't declare its outputs, which Ninja requires | [Patch 04](../patches/04-bundled-icu-with-ninja.patch) |
| B, X and Y do the same thing; so do three D-pad directions; the right Menu button does nothing | No Frame bindings in OpenMW-VR, so SteamVR emulated Oculus Touch | [Patch 05](../patches/05-frame-controller-profile.patch); see [Controllers](#controllers) |
| On SteamOS 0.5 the game vanishes a few seconds after a save loads or you walk outdoors (segmentation fault in `libgallium`) | A depth-only `glBlitFramebuffer` of a packed depth-stencil buffer in OpenMW's transparent pass makes Mesa 27's Zink crash in the next draw call | [Patch 09](../patches/09-depth-stencil-copy.patch); see [below](#the-transparent-pass-crash-on-steamos-05) |
| Headset rebooted during a build | Kernel bug on SteamOS 0.4.3 (`6.18.0-ge66bc2ca6f8c`): NULL-pointer dereference in `kswapd0` under memory pressure (build with 6 jobs, SteamVR, and a Steam game install at once) | Build with 4 jobs and downloads paused ([BUILDING.md](BUILDING.md#memory-pressure-can-crash-the-headset)); `journalctl -b -1` shows the oops |

### Upside-down menus and a misleading fix

On the branch build, the main menu showed up upside down and mirrored in the headset. Our first theory was
that SteamVR reads OpenGL swapchain images top row first. We added an opt-in vertical flip when copying the
eye images into the swapchain ([`attic/03-gl-swapchain-flip.patch`](attic/03-gl-swapchain-flip.patch)).
That turned the menu upright but turned the 3D world upside down. Meanwhile Steam's 2D preview, which shows
the unflipped eye images, showed the world upright. A screenshot of the desktop mirror window (which shows
the eye images) settled it: the menu text was vertically flipped *inside* the eye image, while the world was
correct. So the GUI pipeline was at fault, not SteamVR. The release tag fixes it.

### The transparent-pass crash on SteamOS 0.5

Found on 2026-12-11 with SteamOS 0.5.11 (Mesa 27.0.0-devel; OpenGL through Zink on Turnip). Loading a save
made in Pelagiad crashed the game about two seconds after the world appeared, every time, with the headset
worn or not, and with the unmodified 1.0 engine as much as with the 1.1.0 patches. The same save had
played on SteamOS 0.4 (Mesa 26.3). A new game in the prison ship did not crash.

How it was narrowed down, for the next driver problem:

- **Get the crash out of the driver's worker threads.** By default the fault shows up in a Mesa thread
  (`openmw_v:gdrv0`) with no game code on its stack. With `GALLIUM_THREAD=0 mesa_glthread=false` the same
  crash happens in the game's draw thread, and the stack names the place:
  `MWRender::TransparentDepthBinCallback::drawImplementation` → `osgUtil::RenderLeaf::render` → Mesa.
- **Name the object.** The build has function symbols but no debug information. Under `gdb`, the
  callee-saved registers of the `RenderLeaf::render` frame hold the render leaf; its drawable's name (a
  `std::string` at offset 24 of an `osg::Object`) was `Tri Object15 0`, a shape in 21 of Morrowind's
  models, nearly all trees and plants with transparent leaves.
- **Rule things out one at a time.** Still crashing with: the depth-mipmap change of patch 08 reverted;
  the focus pause of patch 06 disabled; only patches 01–04 applied; vertex buffers instead of display
  lists (`OSG_VERTEX_BUFFER_HINT=VERTEX_BUFFER_OBJECT`); `ZINK_DEBUG=noreorder` and `norp`; `adjust
  coverage for alpha test`, `reverse z` and `transparent postpass` each turned off.
- **Change the engine where the stack points.** Before drawing the transparent bin, the callback copies
  the scene's depth into a second framebuffer with `glBlitFramebuffer(..., GL_DEPTH_BUFFER_BIT, ...)`.
  Skipping the callback's framebuffer work: no crash. Binding the framebuffers but not copying: no crash.
  Copying depth and stencil together: no crash. So the depth-only copy of a packed depth-stencil buffer is
  the trigger, and the object was only the first thing drawn after it.

What inside Mesa goes wrong is not known (the driver has no symbols on the headset); it faults reading
offset 16 of a null pointer. It would be worth a report to Mesa or Valve with this reproduction.

The same copy crashes in a second way: with `[Video] antialiasing` above 0 the buffer is multisampled, the
copy becomes a resolve, and the game dies a few seconds after the world appears whichever bits are copied.
[Patch 11](../patches/11-skip-unused-opaque-depth-copy.patch) stops making the copy when nothing reads it
(for its cost, see [PERFORMANCE.md](PERFORMANCE.md#after-120-a-sharper-picture)), which is why the game runs
with anti-aliasing from 1.3.0 on. With soft particles or post-processing switched on as well, the copy is
back and so is the crash.

A practical note from the same day: a game started from an SSH shell while someone puts the headset on
coincided with `gamescope` hitting an assertion and SteamOS restarting the whole session. Start the game
from the Steam library when the headset is going to be worn.

### The driver thread that was writing text

Found on 2026-12-11 (SteamOS 0.5.11), and the reason the game ran at half the display rate since release
1.0. What it was:

- SteamOS builds Mesa with support for [gpuvis](https://github.com/mikesart/gpuvis) tracing,
  keeps the kernel's trace buffer switched on (`/sys/kernel/tracing/tracing_on` is 1) and lets every
  user write to it (`trace_marker` has mode `--w--w--w-`).
- With that, Mesa writes a marker at the start and at the end of each traced driver function: it formats
  a line of text (`vsnprintf`) and hands it to the kernel (`write`). One traced function,
  `st_draw_gallium`, runs for every OpenGL draw call; `zink_buffer_map` and others add to it.
- A native Vulkan game makes few such calls. OpenMW through Zink makes a few thousand draw calls a frame,
  so the driver's thread (`gdrv0`) spent 13 of its 17 ms per frame writing markers into a small ring
  buffer (it held 458 lines when we looked). That thread was the slowest stage of the frame.

This Mesa has no setting to turn the markers off (we found none), but it gives up quietly when it cannot
open the marker file. [`shim/no_trace_marker.c`](../shim/no_trace_marker.c) is a small library that makes
exactly that one `open` fail for the game; `build.sh` builds it into `lib/` and the launcher loads it with
`LD_PRELOAD`. The numbers are in [PERFORMANCE.md](PERFORMANCE.md). Anything else that draws with OpenGL on
SteamOS 0.5 pays the same cost and can use the same library:
`LD_PRELOAD=/path/to/no_trace_marker.so %command%`.

How it was found, for the next time a frame is slow for no visible reason:

- **The frame rate said nothing.** SteamVR holds a game that misses the display rate at exactly half of
  it, so sixteen different configurations all measured 36.0 fps
  ([series 02](PERFORMANCE.md#what-made-no-difference-while-the-markers-were-on)).
- **CPU time per thread did.** `scripts/bench.sh` now records how much CPU time each thread used per
  frame (`benchtool.py threads <run>`). The busiest thread was not the game's: it was Mesa's
  `openmw_v:gdrv0`, and more than half of its time was spent inside the kernel.
- **`perf` named the place.** `perf record -g -p <pid>` works on the headset without root. The driver has
  no symbols, but the call chain of the kernel samples ended at one address in `libgallium`, and
  `objdump -d` around that address showed a call to `vsnprintf` followed by a call to `write`.
- **The trace buffer confirmed it.** `/sys/kernel/tracing/trace` is readable by the `perf` group, which
  the `steamos` user is in. It was full of `mesa:st_draw_gallium (begin_ctx=…)` lines from `openmw_vr`,
  and `/proc/<pid>/fd` showed the game holding `trace_marker` open four times.

### Two things that stop the game before it starts

Both met on 2026-12-11 while trying a patch, both silent in the game's log, which ends with "Quitting
peacefully" a few milliseconds after the settings are read.

- **A default setting the engine does not know.** Every key in `files/settings-default.cfg` must also be
  declared in the engine's typed settings (`components/settings/categories/*.hpp`), or the game stops
  with "Default setting [...] is not initialized". Those headers are included by nearly every file, so a
  patch that adds a setting costs a full rebuild.
- **The error dialog.** A fatal error is shown in a `zenity` dialog and the game waits for it. Nobody
  answers it in a headset, and while it is open Steam takes the game as running: starting it again does
  nothing. `pgrep -x zenity` finds it and its command line holds the message
  (`tr '\0' ' ' < /proc/<pid>/cmdline`); `scripts/bench.sh` now closes such a dialog after each run.

### A second Steam, and SteamOS resetting the first

On 2026-12-12 an unattended bench series ended with the headset asking to be restarted. Three things in
a row, from the journal:

1. **gamescope crashed** as the eighth run's game window closed (09:48:47,
   `wlr_seat_keyboard_notify_enter: Assertion 'surface' failed`). Nobody was near the headset: SteamVR
   leaves standby for five seconds at every game start and exit of an unattended series, and the log
   shows nothing else. It was the first time in well over a hundred such starts and exits. The day
   before, gamescope had aborted once while the owner was putting the headset on during test runs,
   which looked like the cause then and may not have been.
2. **The script went on.** Its next run started the game the usual way, `steam steam://rungameid/<id>`,
   seven seconds later, while the session was coming back up and no Steam was running. With no client
   to hand the link to, that command *is* a Steam client: it started one, outside the session.
3. **The session's own Steam** (`steam.service`) then started, found a Steam already there and exited at
   once, five times in seven seconds. SteamOS's `steam-health-check` read a session of zero seconds as
   an installation that cannot start, reset the unpacked Steam client (keeping what it calls the
   precious files), and systemd gave up on the service.

After the restart everything was in place: the library, the login, the shortcut, the game and its saves.

What follows from it: never hand Steam anything (`steam <link>`, `steamos-add-to-steam`) unless a Steam
client is already running, and seconds after such a crash a Steam that is running is not enough: it has
to be the one that was there before. `scripts/bench.sh` checks that before every launch, as its last
step, and ends the series at the first run that does not start; it also ends an unattended series when
the headset stays out of standby, which is somebody wearing it. `scripts/setup.sh` adds its shortcut
only while Steam runs.

## Log messages you can ignore

| Message | Meaning |
|---|---|
| `Mesa: error: GL_INVALID_OPERATION in glGenerateMipmap(invalid internal format GL_DEPTH32F_STENCIL8)` (with `MESA_DEBUG=1`), or OSG's `detected OpenGL error 'invalid operation' at after RenderBin::draw(..)`, about 60 per second | Release 1.0 only. A mipmap generation request on a depth/stencil texture each frame; Mesa rejects it. Nothing is drawn wrong. Removed by [patch 08](../patches/08-render-cleanups.patch). |
| `Failed to open shader .../gui_vertex.glsl` / `gui_fragment.glsl` | Release 1.0 only. Unused leftovers in an OpenMW-VR change to the MyGUI render manager; the GUI uses `gui.vert` / `gui.frag`. Removed by patch 08. |
| `xrSuggestInteractionProfileBindings ... XR_ERROR_PATH_UNSUPPORTED`; SteamVR log: `Invalid Interaction Profile suggested: /interaction_profiles/htc/cosmos_controller` | Release 1.0 only. Upstream's profile database misnames the HTC Vive Cosmos profile (it is `htc/vive_cosmos_controller`), so SteamVR rejects it. Corrected by patch 08. |
| `Layer HUD_3D unable to track space: -3`, `Layer Tooltip ...` | A few warnings while the VR spaces initialise |
| `Failed to create message #{OMWEngine:...} (%s) ... U_PATTERN_SYNTAX_ERROR` | Localisation formatting of a few settings labels |
| `XR_ERROR_TIME_INVALID ... xrLocateViews`, about a thousand times at the very end of the log, after one `XR_ERROR_SESSION_NOT_RUNNING ... xrEndFrame` | The game was closed with the Steam button's **Exit game**. The runtime ends the session; the engine ignores that state ("Ignoring new state XR_SESSION_STATE_EXITING") and runs on without a session for the five seconds until Steam ends the process. Harmless; quitting from the game menu avoids it |
| `Disabling Multiview (OSG does not support multiview)` | The OpenSceneGraph 3.6.5 fork lacks `OSG_HAS_MULTIVIEW`; see [PERFORMANCE.md](PERFORMANCE.md) |

## Diagnostics toolbox

| What | How |
|---|---|
| Game log | `~/.config/openmw/openmw.log` (recreated on every launch) |
| SteamVR's per-session frame stats | SteamVR logs to journald. After quitting: `journalctl --user \| grep -A6 "Process openmw_vr"` shows presents, dropped and reprojected frames, and the average CPU and GPU time per frame |
| SteamVR client log for the app | `journalctl --user \| grep xrclient_openmw_vr`: chosen resolution, app key, rejected bindings |
| Exact GL errors | Run with `MESA_DEBUG=1`; Mesa prints the failing call and the reason ([`scripts/diag.sh`](../scripts/diag.sh)) |
| What the game renders, with nobody in the headset | Start the game from a shell on `DISPLAY=:0` (a game started by Steam is on another display and grabs black) with `[VR] mirror texture = true`, `mirror texture eye = left`, SteamVR's `power.pauseCompositorOnStandby` at 0 and `OPENMW_VR_LEVEL_HEAD=1`; `--script-run <file>` runs console commands after `--load-savegame`, `player->position x y z angle` among them. Grab the window as in the next row. It is 1920×1080 whatever the eye's shape, so a square eye image comes out stretched: scale it back to a square. The pictures in the README were made this way |
| What the game renders | With `[VR] mirror texture = true`, the desktop window shows the eye images; `xwininfo -display :0 -root -tree` finds it, `xwd -display :0 -id <id>` grabs it, and `ffmpeg` turns the `.xwd` into PNG ([`scripts/diag.sh`](../scripts/diag.sh)). SteamVR only requests frames while the headset is worn. |
| SteamVR tool | `/opt/steamvr/bin/linuxarm64/vrcmd` reads and sets SteamVR's settings (`--settings-int steam.app.<shortcut id>.preferredRefreshRate`, `--set-settings-int …`; booleans take `1` or `0`) and hides the dashboard (`--hidedashboard`). It can set a key but not remove one |
| SteamVR's frame counters while the game runs | [`tools/vrstats.cpp`](../tools/vrstats.cpp) (its first lines say how to build it): frames presented and reprojected so far, and the GPU time of recent frames. `vrstats --remove-setting <section> <key>` removes a SteamVR setting. The engine's own frame rate is not a substitute: it read 72 fps while SteamVR reprojected 40% of the refreshes |
| CPU time per thread | `scripts/benchtool.py snapshot <pid>` twice, or a bench run and `benchtool.py threads <run directory>`: milliseconds of CPU per frame for each thread, and how much of it in the kernel |
| Where a thread spends its time | `perf record -F 799 -g -p <pid> -- sleep 20`, then `perf report --stdio --no-children --sort dso,symbol` (add `--tid <thread id>`); works without root. Kernel symbols are hidden, user-space call chains are not |
| What is written to the kernel's trace buffer | `cat /sys/kernel/tracing/trace` (readable by the `perf` group) |
| Clocks | `/sys/class/devfreq/3d00000.gpu/{cur_freq,max_freq,trans_stat}`; `/sys/devices/system/cpu/cpufreq/policy*/scaling_{cur,max}_freq` |
| Power settings | `steamosctl get-performance-profile`, `get-cpu-boost-state`, `get-gpu-performance-level`, … |
| Thermal throttling | `/sys/class/thermal/cooling_device*/{type,cur_state}` (non-zero means throttling) |

### Recordings

Steam's background recording captures the **headset view** (1920×1080, 60 fps, H.264 plus AAC audio). Each
session is a DASH stream under
`~/.local/share/Steam/userdata/<account id>/gamerecordings/video/bg_<game id>_<UTC date>_<UTC time>/`.
For non-Steam shortcuts the game id is `(shortcut app id << 32) | 0x02000000`; for ours that is
`16070777404070559744`. To get one MP4 without re-encoding:

```sh
cd ~/.local/share/Steam/userdata/*/gamerecordings/video/bg_<game id>_<date>_<time>/
ffmpeg -i session.mpd -c copy ~/openmw-vr-session.mp4
```

(ffmpeg warns "Error when loading first fragment of playlist"; the result is complete.)
