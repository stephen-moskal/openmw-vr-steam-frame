# Performance

Up to release 1.1.0 OpenMW-VR ran at about half the display rate on the Frame: 33–40 fps, with SteamVR
filling in the other frames. In December 2026 the cause turned out to be neither the game nor the GPU:
the graphics driver was writing a trace marker into the kernel at every draw call. With that stopped,
the same scene runs at 72 fps on a 72 Hz display and at 89 fps on a 90 Hz one. This page has the
measurements, how the cause was found, and what is planned next.

## Where it stands

Measured on 2026-12-11 with [`scripts/bench.sh`](BENCH.md) (series 04): SteamOS 0.5.11 in Performance
mode, the engine of release 1.1.0 (with patch 10, which only the bench uses), a save outdoors in
Pelagiad, 1728×1728 per eye, 30 seconds measured after 10 to settle. The runs were unattended: the headset was not worn and the game held the view level
and forward, so these numbers compare with each other, not with a session someone played.

| Configuration | Display | Frames per second | Late frames | SteamVR's CPU / GPU time per frame |
|---|---|---|---|---|
| Trace markers on, as in release 1.1.0 (2 runs) | 72 Hz | 34.2, 36.0 | 98%, 99% | 14.3 / 22.8 ms |
| Trace markers off (3 runs) | 72 Hz | 71.9, 72.0, 71.8 | 16%, 17%, 17% | 10.9 / 15.0 ms |
| Trace markers off | 90 Hz | 88.9 | 1% | 8.7 / 12.3 ms |
| Trace markers off | 120 Hz | 60.0 | 95% | 7.0 / 13.4 ms |

A late frame is one that took more than one and a half refreshes of the display.

- **Without the markers the game keeps up with the display** at 72 and at 90 Hz in this scene.
- **90 Hz gives the steadier picture.** There 81% of the frames took exactly one refresh (11 ms). At
  72 Hz the game also delivers 72 frames a second, but unevenly: stretches of 23, 8 and 11 ms repeat, so
  about one refresh in six shows no new frame. We do not know yet why 72 Hz paces worse than 90.
- **120 Hz is out of reach as things are.** The budget is 8.3 ms a frame; the game's main thread alone
  uses 8.0 ms and the engine's GPU timer reads about 10 ms, so SteamVR holds the game at half, 60 fps.
- A played session has not been measured yet, nor a heavier place (Balmora), nor SteamOS's default
  clocks. Those come next.

## What held the game at half rate

SteamOS builds Mesa with support for gpuvis tracing, keeps the kernel's trace buffer switched on and lets
every user write to it. Mesa then formats a line of text and makes a `write()` system call at the start
and at the end of every traced driver function, and one of those runs for every OpenGL draw call. OpenMW
makes a few thousand draw calls a frame.

[`shim/no_trace_marker.c`](../shim/no_trace_marker.c) is a small library, loaded by the launcher, that
makes Mesa's one attempt to open the marker file fail; Mesa then writes nothing. The story of how it was
found is in [TECHNICAL-NOTES.md](TECHNICAL-NOTES.md#the-driver-thread-that-was-writing-text).

What a frame cost each thread, in milliseconds of CPU time (waiting not counted), from the same series:

| Thread | Markers on | Markers off |
|---|---|---|
| Mesa's driver thread (`gdrv0`) | 17.1, of which 9.2 in the kernel | 4.4 |
| Mesa's OpenGL thread (`gl0`) | 7.4 | 4.3 |
| The game's main thread (update and cull) | 7.2 | 7.0 |
| The game's draw thread | 6.3 | 5.4 |
| All threads | 40 | 22 |

A frame passes through these four threads one after the other, so the slowest of them sets the pace.
At 17 ms the driver thread could not keep a 13.9 ms refresh, and SteamVR holds a game that misses the
display rate at exactly half of it. That is why release 1.0 and 1.1.0 sat at 36 fps whatever was tried.

## Setting the refresh rate

SteamVR runs a game it has no setting for at 72 Hz, although the headset's own default is 90. The rate is
a per-game setting of SteamVR; `scripts/bench.sh` sets it with SteamVR's command-line tool:

```sh
vrcmd=/opt/steamvr/bin/linuxarm64/vrcmd
$vrcmd --settings-int steam.app.<shortcut id>.preferredRefreshRate        # prints nothing if it is not set
$vrcmd --set-settings-int steam.app.<shortcut id>.preferredRefreshRate 90
```

`<shortcut id>` is the number SteamVR's log shows for the game (`appkey=steam.app.…` in
`~/.local/share/Steam/logs/vrserver.txt`). The tool can set the key but not remove it; 72 is the same as
not set. The engine cannot ask for a rate itself: the runtime offers `XR_FB_display_refresh_rate`, but
through it SteamVR lists a single rate, the one its setting has already chosen (tried on 2026-12-11 with
an engine that requested 80 and 90 Hz: "rates offered: 72 Hz").

## What made no difference

A series of settings was run before the cause was known (series 02, 2026-12-11: 16 runs, three of them
the baseline). Every run measured 35.9 to 36.2 fps except one, because the driver thread was the limit
and these settings hardly touch it:

| Setting | Effect while the markers were on |
|---|---|
| `[Shaders] lighting method = shaders` | Cull 4.5 → 3.5 ms; frame rate unchanged. An early run that showed 60 fps with it was a different view, not the setting |
| 4 lights per object (default 8), `transparent postpass = false` | None on the frame rate |
| Eye resolution 1440×1440 | The engine's GPU timer 10.4 → 8.8 ms; frame rate unchanged, so the frame was not limited by pixels |
| `mesa_glthread=false`, `MESA_NO_ERROR=1` | None, or slightly worse |
| View distance 5000 (default 7168) | 40 fps (fewer objects, so fewer draw calls and fewer markers) |

They are worth running again now that the frame rate can respond to them.

## Multiview

With multiview, both eyes are drawn in one pass, which halves the draw calls. It needs an OpenSceneGraph
that has it; upstream's Windows VR releases use a 3.6.5 with multiview merged (commit `0a40582d5`), and
the `multiview` branch of this repository builds against that (patch 11).

- The engine builds and detects it ("OSG supports multiview").
- With `[Stereo] multiview = false` that build performs exactly like the current one (71.9 fps, the same
  cost per thread), so the newer OpenSceneGraph itself costs nothing.
- With `[Stereo] multiview = true` the game crashes a few seconds after the world appears, every time
  (five runs). Not yet diagnosed.

Multiview is no longer what stands between the game and the display rate. It would lower the CPU time
of all four threads, which matters in places with more objects than Pelagiad, and for heat and battery.

## Earlier measurements

SteamVR logs a summary for each session in `~/.local/share/Steam/logs/vrcompositor.txt`;
[`scripts/measure.sh`](../scripts/measure.sh) files it with the conditions it ran under. These are played
sessions, all with the trace markers on:

| Session | Clocks | Eye resolution | CPU per frame | GPU per frame | Reprojected | Game's own rate |
|---|---|---|---|---|---|---|
| 2026-10-01, 11.6 min of play | SteamOS default | 1440×1440 | 15.3 ms | 28.6 ms | 57% | ~31 fps |
| 2026-10-01, 10.7 min, bigger UI, mirror off | SteamOS default | 1440×1440 | 16.1 ms | 28.4 ms | 55% | ~33 fps |
| 2026-10-01, 2.6 min | Performance mode | 1728×1728 | 15.4 ms | 23.1 ms | 44% | ~40 fps |
| 2026-10-01, main menu only, headset not worn | default | — | 6.7 ms | 29.1 ms | 51% | ~35 fps |
| 2026-12-11, release 1.1.0 on SteamOS 0.5.11, 2.7 min at Pelagiad | Performance mode | 1728×1728 | 17.0 ms | 22.9 ms | 46% | ~39 fps |

"Game's own rate" is presents minus reprojected frames, divided by the session length. What these
sessions showed, and how it reads now:

- **Frame time did not scale with clock speed**, and the GPU reported about 29 ms at a nearly empty main
  menu. Both fit a frame held at half rate by something other than the work it contains. SteamVR's "GPU
  time" is not time the GPU was busy: it fell from 22.8 to 15.0 ms when the markers went, with the same
  pixels drawn.
- **SteamVR picks the resolution.** With "Auto" it recommended 1728×1728, dropped to 1440×1440 after
  measuring the game at default clocks, and went back to 1728×1728 in Performance mode. The panels are
  2160×2160.
- **About 40 fps can feel worse than 36.** Between half rate and full rate SteamVR keeps switching
  between new frames and reprojected ones, so the motion is uneven.

## SteamOS clock caps

By default SteamOS limits the Frame well below what the chip can do:

| | Hardware maximum | SteamOS default | Performance mode |
|---|---|---|---|
| CPU prime core (cpu7) | 3052 MHz | 2035 MHz | 3052 MHz |
| CPU big cores (cpu2–4) | 3148 MHz | 2035 MHz | 3148 MHz |
| CPU mid cores (cpu5–6) | 2956 MHz | 2035 MHz | 2956 MHz |
| CPU little cores (cpu0–1) | 2265 MHz | 2035 MHz | 2265 MHz |
| GPU (Adreno 750) | 903 MHz | 629 MHz ("auto") | 903 MHz |

`steamosctl` reports it: in the default state `get-cpu-boost-state` is `disabled` and
`get-gpu-performance-level` is `auto` with a 629 MHz ceiling. Nothing was thermally throttled during our
tests (all cooling devices at 0, CPU around 64–71 °C). Choosing **Performance** in Steam's quick-menu
performance settings lifts both caps, at the cost of more heat, fan noise and battery drain. Every
measurement of December 2026 on this page was made in Performance mode; how the game does at the default
clocks without the markers is not measured yet.

## Current settings

The recommended [`settings.cfg`](../config/settings.cfg) changes only the font size and turns off the mirror
window. OpenMW's defaults were already light: shadows, water shader and refraction, distant terrain,
groundcover, post-processing and anti-aliasing are all off; view distance is 7168 units; up to 8 lights per
object; anisotropic filtering 4×.

## Next steps

For release 1.2.0, in this order:

1. **A played session and a heavier scene** with the markers off: the [bench route](BENCH.md), with
   Balmora, at 72 and at 90 Hz, in Performance mode and at the default clocks. That decides the refresh
   rate the release sets.
2. **Set the refresh rate for the player**: from `setup.sh` through SteamVR's setting, or from the engine
   through `XR_FB_display_refresh_rate`.
3. **Find the headroom and spend it.** At 90 Hz the busiest thread uses 7 of 11 ms of CPU time. How
   much the GPU has left is not known: the engine's GPU timer reads 10.4 ms there, but it also spans the
   time the CPU takes to hand the frame's commands over. Candidates, one per bench series: a longer view
   distance, shadows, a higher eye resolution (the panels are 2160×2160).
4. **The settings sweep again**, now that the frame rate responds.
5. **Multiview**: find the crash.

Later, and only if the numbers ask for it:

- **The draw thread's own overhead.** In a profile, about half of the game's draw thread is
  OpenSceneGraph walking its list of shader uniforms for every object drawn, most of which have not
  changed.
- **Hidden-area mask.** The driver reports 15.64% of each eye as hidden by the lenses; the runtime
  offers `XR_KHR_visibility_mask` and the engine shades those pixels anyway.
- **Cheaper VR menus.** Every visible VR menu layer is drawn into its own 1024×1024 texture every frame,
  even when nothing changed.
- **Build flags**: tuning for the Cortex-X4 and A720 cores, link-time optimisation.
- **Foveated rendering and frame synthesis** (`XR_FB_foveation`, `XR_FB_space_warp`,
  `XR_EXT_frame_synthesis` are offered by the runtime).
