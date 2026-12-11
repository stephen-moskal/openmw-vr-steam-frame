# Performance

OpenMW-VR is playable on the Frame, but it doesn't reach the headset's refresh rate. These are the
measurements so far, what they mean, and the plan for improving them.

## Measurements

SteamVR logs a summary for each app session, in `~/.local/share/Steam/logs/vrcompositor.txt` (and, on some
sessions, in the journal). After quitting, [`scripts/measure.sh`](../scripts/measure.sh) files it with the
conditions it ran under. It shows how many frames the compositor *presented* (72 per second), how many of
those were *reprojected* because the game didn't deliver a new frame in time, and the game's average CPU
and GPU time per frame.

| Session (2026-10-01) | Clocks | Eye resolution | CPU per frame | GPU per frame | Reprojected | Game's own rate |
|---|---|---|---|---|---|---|
| 11.6 min of play | SteamOS default | 1440×1440 | 15.3 ms | 28.6 ms | 57% | ~31 fps |
| 10.7 min of play, bigger UI, mirror off | SteamOS default | 1440×1440 | 16.1 ms | 28.4 ms | 55% | ~33 fps |
| 2.6 min of play | **Performance mode** | **1728×1728** | 15.4 ms | **23.1 ms** | 44% | ~40 fps |
| Main menu only, headset not worn | default | — | 6.7 ms | 29.1 ms | 51% | ~35 fps |
| **2026-12-11**, release 1.1.0 on SteamOS 0.5.11: 2.7 min at Pelagiad, outdoors | Performance mode | 1728×1728 | 17.0 ms | 22.9 ms | 46% | ~39 fps |

The December row is the first record on SteamOS 0.5 (Mesa 27.0-devel): the same picture as October's
Performance-mode session, so neither the new OS nor release 1.1.0 changed the frame rate. SteamVR ran the
game at 72 Hz although the headset's default is now 90 Hz.

The budget at 72 Hz is **13.9 ms** of CPU and of GPU time per frame. "Game's own rate" is presents minus
reprojected frames, divided by the session length.

## What the numbers say

- **The game runs at about a third to half of 72 fps, and SteamVR fills the gaps.** Reprojection re-presents
  the last frame warped to the newest head pose. That's why it feels smooth enough to play.
- **SteamVR picks the resolution.** With "Auto" render resolution it recommended 1728×1728 at first, dropped
  to 1440×1440 after measuring the game at default clocks, and went back to 1728×1728 in Performance mode.
  The panels are 2160×2160, so 1440 shows less than half the pixels the display has.
- **Frame time doesn't scale with clock speed.** CPU time stayed at 15–16 ms whether the CPU was capped at
  2.0 GHz or running at up to 3.1 GHz, and the GPU reported about 29 ms at the nearly empty main menu while
  its clock sat at 310–500 MHz. So a large part of each frame is waiting and per-frame overhead, not raw
  computation. That makes [profiling](#next-steps) the next step rather than more tweaking.
- **About 40 fps can feel worse than 36.** Between half rate (36) and full rate (72), SteamVR keeps switching
  between presenting new frames and reprojecting, so the motion cadence is uneven. That matches how
  Performance mode felt: sharper, but not smoother, maybe more stuttery.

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
performance settings lifted both caps. It's worth using for OpenMW-VR, at the cost of more heat, fan noise
and battery drain.

## Current settings

The recommended [`settings.cfg`](../config/settings.cfg) changes only the font size and turns off the mirror
window. OpenMW's defaults were already light: shadows, water shader and refraction, distant terrain,
groundcover, post-processing and anti-aliasing are all off; view distance is 7168 units; up to 8 lights per
object; anisotropic filtering 4×. Turning the mirror window off made no measurable difference.

## Next steps

The frame rate has not changed since these measurements; release 1.1.0 is about running on SteamOS 0.5
and the controls. Performance is the subject of release 1.2.0. What a survey of the headset on SteamOS
0.5.11 (December 2026) added to the picture:

- **Refresh rates.** The compositor offers 72, 80, 90, 96, 108, 120 and 144 Hz, and the headset now
  defaults to 90 Hz. The engine never asks for a rate. That gives an exact half rate for whatever the
  game can hold:

  | Display | Half rate | Time per game frame |
  |---|---|---|
  | 72 Hz | 36 fps | 27.8 ms |
  | 80 Hz | 40 fps | 25.0 ms |
  | 90 Hz | 45 fps | 22.2 ms |
  | 96 Hz | 48 fps | 20.8 ms |

- **Hidden area.** The driver reports 15.64% of each eye as hidden by the lenses. The runtime offers
  `XR_KHR_visibility_mask`; the engine doesn't use it and shades those pixels.
- **Multiview** needs an OpenSceneGraph that has it, but not 3.7: upstream's own Windows VR releases use a
  3.6.5 with multiview merged (commit `0a40582d5`, "Merge branch 'MultiView' into 3.6").
- **Frame synthesis.** The runtime names `XR_FB_space_warp` and `XR_EXT_frame_synthesis`. The engine
  mentions space warp only in a commented-out line and has no motion-vector pass.

Each step below is one change and one record of the [bench route](BENCH.md) made with
[`scripts/measure.sh`](../scripts/measure.sh); a step that doesn't move the numbers is taken out again.

1. **Profile a session.** OpenMW writes per-frame timings when started with
   `OPENMW_OSG_STATS_FILE=<file>` (and optionally `OPENMW_OSG_STATS_LIST=<stats>`): event, update, physics,
   Lua, cull, draw and GPU time. That shows where the 15 ms of CPU time goes, and how much of the GPU
   time is fixed overhead.
2. **A steady cadence.** Pick the refresh rate whose half the game can hold, set SteamVR's per-app
   `preferredRefreshRate` and `resolutionOverride` for the shortcut (app key `steam.app.<shortcut id>`; see
   [TECHNICAL-NOTES.md](TECHNICAL-NOTES.md#the-vr-stack)), and lock the game to that half rate. This trades
   the uneven cadence for a steady one before anything gets faster.
3. **Settings sweep**, no code: `lighting method`, `async num threads` (physics off the main thread),
   view distance, object paging, lights per object. The winners become the recommended `settings.cfg`.
4. **Hidden-area mask**: stencil out the 15.64% the lenses hide.
5. **Cheaper VR GUI.** Every visible VR GUI layer renders the GUI into its own 1024×1024 texture every
   frame, even when nothing changed. Render a layer only when it changes.
6. **Build flags**: tune for the Cortex-X4 and A720 cores, link-time optimisation for the engine.
7. **Multiview.** Each eye is currently culled and drawn separately ("Disabling Multiview (OSG does not
   support multiview)"). Zink supports `GL_OVR_multiview2`. With the multiview OpenSceneGraph and
   `[Stereo] multiview = true`, both eyes go through one cull and one draw pass, which matters doubly
   because Zink adds CPU cost to every GL call. A full rebuild, on its own branch until the bench route
   shows no visual regressions.
8. **Later, on the numbers:** foveated rendering and application space warp.

The target for 1.2.0 is a steady half rate with under 5% unplanned reprojection at 1728×1728 or better in
Performance mode after steps 2 to 6. Multiview is judged against reaching the full refresh rate.
