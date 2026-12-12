# Benchmarking

Frame-rate numbers only compare when the sessions do the same thing, and the game only renders at full
rate while the headset is worn. There are two ways to get comparable numbers.

## A series in one sitting: `scripts/bench.sh`

For comparing settings or builds. The script starts the game through Steam, loads the same save, waits for
the world and for the headset, lets the scene settle, measures, quits the game and moves on to the next
configuration. Either you sit in the headset, look straight ahead and press nothing, or, with
`--unattended`, nobody wears it: SteamVR is told not to pause while the headset is off, and the game takes
the head as level and facing forward, so the headset can lie anywhere as long as it is not moved. The
unattended view is not the one a person had, so compare unattended runs only with each other.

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
(`resolutionOverride=2064`) SteamVR gives the game. Each run takes a little over a minute. Always include
the baseline twice or more, spread through the series: the difference between its runs is the noise, and a
change smaller than that is not a result. Your `settings.cfg`, the launcher and SteamVR's settings are put
back when the series ends (`bench.sh --help` has the one limit).

The table at the end comes from four sources:

- **SteamVR's own counters for the measured part** (`reproj%`: the share of display refreshes it filled
  with a reprojected frame because the game's was not ready; `gpu_scene_ms`: the GPU time of the game's
  frames as SteamVR timed them). This is the measure of what reaches the eyes, and the column to judge a
  configuration by. `bench.sh` builds [`tools/vrstats.cpp`](../tools/vrstats.cpp) for it; without a
  compiler these two columns stay empty.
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
