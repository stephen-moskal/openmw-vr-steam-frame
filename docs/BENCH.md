# Bench route

Frame-rate numbers only compare when the sessions do the same thing. This is the route to play before
running [`scripts/measure.sh`](../scripts/measure.sh). It takes about six minutes and covers a town, open
country, a large city and an interior.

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
