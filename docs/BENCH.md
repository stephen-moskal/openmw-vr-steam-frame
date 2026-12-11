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
build for that run, `console=FILE` runs console commands once the save is loaded
(`coc "Balmora"` to measure another place), and `LD_PRELOAD=` starts it without the
[trace-marker library](PERFORMANCE.md#what-held-the-game-at-half-rate) the launcher normally loads; the
fourth column sets the refresh rate (`preferredRefreshRate=90`) or the resolution
(`resolutionOverride=2064`) SteamVR gives the game. Each run takes a little over a minute. Always include
the baseline twice or more, spread through the series: the difference between its runs is the noise, and a
change smaller than that is not a result. Your `settings.cfg`, the launcher and SteamVR's settings are put
back when the series ends (`bench.sh --help` has the one limit).

The table at the end comes from three sources:

- **The engine's own per-frame statistics** over the measured window: frames per second, the share of
  late frames (`late%`: those that took more than one and a half refreshes of the display), the usual
  frame time, and the engine's timers for update, cull, draw and GPU. The update and draw timers include
  the time the engine waits for SteamVR to let the next frame start, so they follow the frame rate, not
  the work.
- **CPU time per thread** (`thr_main`, `thr_1` to `thr_3`, `thr_all`, in milliseconds per frame, and
  `busiest%`, the share of one core the busiest thread used). Waiting is not counted. This is the column
  to rank configurations by: SteamVR holds a game that misses the display rate at exactly half of it, so
  very different configurations all read 36 fps at 72 Hz, while the work per frame still differs.
  `benchtool.py threads <run directory>` names the threads.
- **SteamVR's summary of the whole session**, loading included: its CPU and GPU time per frame and the
  share of frames it reprojected.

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
