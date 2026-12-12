# Benchmarking

Frame-rate numbers only compare when the sessions do the same thing, and the game only renders at full
rate while the headset is worn. There are two ways to get comparable numbers.

## A series in one sitting: `scripts/bench.sh`

For comparing settings or builds. The script starts the game through Steam, loads the same save, waits for
the world and for the headset, lets the scene settle, measures, quits the game and moves on to the next
configuration. Either you sit in the headset, look straight ahead and press nothing, or, with
`--unattended`, nobody wears it: SteamVR is told not to pause while the headset is off, and the game takes
the head as level and facing forward, so the headset can lie anywhere as long as it is not moved. The
unattended view is not the one a person had, so compare unattended runs only with each other. An
unattended game also shows none of the messages that hide the world until somebody answers them: with
its controllers asleep, a headset looks to the game like one played with keyboard and mouse, and the
tutorial for that once filled a whole series ([patch 10](../patches/10-bench-level-head.patch)). The
report calls out a run in which the engine had nothing to cull.

```sh
# on the headset (SSH or Konsole)
~/openmw-vr-steam-frame/scripts/bench.sh --unattended --save <a save> ~/openmw-vr-steam-frame/config/bench/01-settings.matrix
```

A matrix file has one run per line: `label | settings.cfg overrides | environment | SteamVR's settings`
([example](../config/bench/04-trace-markers.matrix)). `game=DIR` in the environment column runs another
build for that run, `console=FILE` runs console commands once the save is loaded, to measure
another place ([`config/bench/places`](../config/bench/places/README.md) has files for a dozen, and a
warning: look at a screenshot of the view before trusting the name), and `LD_PRELOAD=` starts it without the
[trace-marker library](PERFORMANCE.md#what-held-the-game-at-half-rate) the launcher normally loads; the
fourth column sets the refresh rate (`preferredRefreshRate=90`) or the resolution
(`resolutionOverride=2064`) SteamVR gives the game; the game follows that resolution only when its own
eye resolution is `auto`, which since 1.3.0 a run has to ask for (`VR/left eye resolution x=auto` and
its three siblings, or a number there). The launcher the script writes for a run sets the
graphics driver's tuner as the real launcher does since 1.3.0 (`TU_AUTOTUNE_ALGO=profiled`);
`TU_AUTOTUNE_ALGO=bandwidth` in a run's environment column gives the driver's own default back. Each run
takes a little over a minute. Always include
the baseline twice or more, spread through the series: the difference between its runs is the noise, and a
change smaller than that is not a result. Your `settings.cfg`, the launcher and SteamVR's settings are put
back when the series ends (`bench.sh --help` has the one limit).

**A series can take the session down.** Rarely, the session's compositor (gamescope) crashes as a game's
window closes: once in well over a hundred unattended starts and exits. When it did, on 2026-12-12, the
script went on to its next run with Steam down, and its launch command started a second Steam; SteamOS
took the first one's failure to start for a broken installation and reset it, and the headset asked to
be restarted ([the whole story](TECHNICAL-NOTES.md#a-second-steam-and-steamos-resetting-the-first)).
Since then the script starts nothing unless the session's Steam is running and is the one the series
began with (the same Steam, SteamVR and compositor processes), and ends the series at the first run that
does not start. An unattended series also ends when the headset stays out of standby, which is somebody
wearing it: say when a series runs and when it ends, and leave the headset alone until then. The script
cannot be interrupted while it puts things back; if it is killed outright, the launcher it left starts
the game with yours, the next series refuses to start, and `bench.sh --restore <that series' folder>`
puts your settings, the launcher and SteamVR's settings back. [`tests/bench.test.sh`](../tests/bench.test.sh)
runs these paths against stand-ins.

A series can also measure nothing without anything being wrong with the game: the runs end as "headset
not worn" because SteamVR never gave them focus. It happened on 2026-12-12 after three played sessions,
to every unattended start from then on, and to a build that had been measured that morning. What is
known: a start that works gets its focus at the instant the headset goes back into standby, a few
seconds after the game appears; the ones that fail stay visible and unfocused through the same moment.
Closing Steam's menu in the headset, hiding and showing the dashboard from the command line and waking
both controllers did not help. Restarting the headset has not been tried; unattended starts worked
after the restart that morning.

The table at the end comes from five sources:

- **SteamVR's own counters for the measured part** (`reproj%`: the share of display refreshes it filled
  with a reprojected frame because the game's was not ready; `dropped`: the refreshes for which it had
  no picture at all; `gpu_scene_ms`: a GPU time SteamVR reports for the game's frames, which is not the
  whole frame). `reproj%` is the measure of what reaches the eyes, and the column to judge a
  configuration by. `bench.sh` builds [`tools/vrstats.cpp`](../tools/vrstats.cpp) for it; without a
  compiler these columns stay empty.
- **The driver's record of the GPU's work** (`gpu_frame_ms`), for runs that ask for it: see
  [below](#what-the-gpu-did-gputrace1).
- **The engine's own per-frame statistics** over the measured window: frames per second, the usual frame
  time, the share of long frames (`late%`), and the engine's timers for update, cull, draw and GPU. Read
  them for where the engine's time goes, not for smoothness: the engine reported 72 frames a second in
  runs where SteamVR reprojected 40% of the refreshes, and `late%` was the same at 0% and at 54%. The
  update and draw timers include the time the engine waits for SteamVR to let the next frame start, and
  the GPU timer spans the time the CPU takes to hand over the frame's commands.
- **CPU time per thread** (`thr_main`, `thr_1` to `thr_3`, `thr_all`, in milliseconds per frame, and
  `busiest%`, the share of one core the busiest thread used). Waiting is not counted, so these compare
  configurations whatever rate SteamVR holds the game at. `benchtool.py threads <run directory>` names
  the threads.
- **SteamVR's summary of the whole session**, loading included: its CPU and "GPU" time per frame (the
  second is close to the frame interval whatever the GPU did) and `reproj_session%`.

### What the GPU did: `gputrace=1`

With `gputrace=1` in a run's environment column, Mesa's Vulkan driver (Turnip) writes every render pass
and what it did inside it to `gpu-trace.csv` in the run's directory, timed with the GPU's own clock
(`MESA_GPU_TRACES=print_csv`; some 300 MB a run). The report then has `gpu_frame_ms`, the usual time
from a frame's first render pass to its last, and

```sh
scripts/benchtool.py gputrace <run directory> --window 30
```

breaks the frame down by kind of render pass: how many, how long, how many draw calls, tiled or drawn
directly, what was cleared, loaded and stored, what the driver did between passes, and where it gave up
tiling or its coarse depth test and why. The names are the driver's. Tracing is not free: among the
trees the same configuration reprojected 2% untraced and 3–5% traced, so compare traced runs with traced
runs. This is how
[the frame's cost was itemised](PERFORMANCE.md#what-the-gpu-does-in-a-frame); the driver's other
switches (`TU_DEBUG=...`, `TU_AUTOTUNE_ALGO=...`) go in the same column.

## A played route: `scripts/measure.sh`

For a record of real play. This is the route to play before running
[`scripts/measure.sh`](../scripts/measure.sh). It takes about six minutes and covers a town, open country, a
large city and an interior.

Use the same save each time: a new character saved on the Seyda Neen dock, straight after the Census and
Excise office. The weather is not fixed by the save, and rain or fog changes the numbers; note it in the
label, and compare like with like.

1. **Seyda Neen, 60 seconds.** Load the save. Walk from the dock up the main street to the silt strider
   and back to Arrille's Tradehouse.
2. **Interior, 45 seconds.** Enter Arrille's, walk to the counter, go upstairs, come back down, leave.
3. **Open country, 2 minutes.** Take the road out of Seyda Neen toward Pelagiad (follow the signposts),
   at a run, staying on the road. Stop at the two-minute mark.
4. **Balmora, 2 minutes.** Open the console (View → VR menu → Console), enter `coc Balmora`, close it.
   From where you appear, walk to the river, cross a bridge, walk the length of the far bank and come back.
5. **Quit** from the game menu, then run `scripts/measure.sh <label>` over SSH or in Konsole.

Say in the label what was different, for example `bench-default`, `bench-80hz-half`, `bench-multiview`.
One change per session. Run each configuration at SteamOS's default clocks and again in Performance
mode (Steam quick menu → performance), because the two give different resolutions and frame times.

What to read from the record:

- **Reprojected / presented**: the share of displayed frames SteamVR had to make up. With the game locked
  to half the refresh rate, 50% is the plan; anything above it is frames the game missed.
- **CPU and GPU ms per frame** against the budget for the cadence: 13.9 ms at 72 fps, 25.0 ms at 40 fps
  (80 Hz halved), 22.2 ms at 45 fps (90 Hz halved), 27.8 ms at 36 fps (72 Hz halved).
- **Resolution and refresh rate**, so that two records are known to be the same test.
