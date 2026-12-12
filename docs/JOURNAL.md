# Journal

How this install came together on 2026-10-01, in order, including the dead ends. Times are the headset's
local time.

## Access

- **~15:07** Set up key-based SSH from a Mac to the headset (`steamos@<ip>`, alias `frame`) after SSH had been
  enabled on the Frame. Confirmed key-only login with `BatchMode=yes`; `sshd` is enabled, and `/home` is a
  separate partition, so both survive reboots and updates.

## Feasibility

- **~15:15** Surveyed the headset. Found SteamOS 0.4.2 "vr" variant (Snapdragon 8 Gen 3, 16 GB); SteamVR running
  natively on ARM64; the active OpenXR runtime is SteamVR's ARM64 `vrclient.so`, which lists
  `XR_KHR_opengl_enable`; OpenGL 4.6 through Zink on all of gamescope's displays; GCC, CMake and Ninja
  preinstalled. Morrowind (Steam app 22320) had been installed the evening before.
- OpenMW-VR's documentation: Windows binaries only; on Linux, build the `openmw-vr` branch from source.
  OpenMW-VR on Linux uses the OpenGL Xlib binding, the same one
  [SteamFrameRaylibQuickstart](https://github.com/Dinsmoor/SteamFrameRaylibQuickstart) uses successfully on a
  real Frame. FEX can run x86 code, but there are no x86 Linux builds to run anyway, so we chose a native
  aarch64 build on the headset. The Windows build under Proton ARM64 might also work (its OpenXR bridge
  references OpenGL support); untested.

## First build: the `openmw-vr` branch

- **15:35** Started `build.sh` as a `systemd-run --user` service (nice 19, memory capped at 6–8 GB, 6 jobs).
  Boost built in a minute.
- **15:37** Configure failed: `Target "osgdb_dae" not found`. SteamOS has no COLLADA DOM, so OpenSceneGraph
  skips its `.dae` plugin while OpenMW still asks for it. Dropped the plugin when COLLADA is missing
  (now [patch 01](../patches/01-skip-osgdb-dae-without-collada.patch)).
- **15:38–16:16** Compiled 1779 steps, stopping five times for merge leftovers in the branch: tinyxml and OICS
  include paths, the `FacedObject` → `FocusObject` rename, an obsolete `recreateShaders()` argument, and a
  missing `getActivationDistancePlusTelekinesis()` (marked `MERGETODO` in the source). Switched Ninja to
  `-k 0` so later failures would all show up in one pass. The fixes are in [`attic/`](attic).
- **16:17** First launch over SSH: SteamVR's OpenXR instance and an OpenGL session came up at 1728×1728 per
  eye and the game data loaded. Then an error box: "No ShadowManager exists yet". The VR GUI and pointer
  touch the ShadowManager before the renderer creates it. Fixed with a guard (now
  [patch 02](../patches/02-shadowmanager-guard.patch)).
- **16:24** Second launch: the main menu appeared in the headset with music playing, but upside down and
  mirrored. Quitting hung: a crash during shutdown left OpenMW's crash catcher stuck, and the process
  ignored SIGTERM. Killed it with SIGKILL.
- **16:29** Assumed SteamVR was reading OpenGL images top row first, and added an opt-in vertical flip for
  the swapchain copy. Also made the launcher disable the crash catcher, and added **OpenMW-VR** to Steam with
  `steamos-add-to-steam`.

## The wrong fix, and the right source

- **~19:00** Tested from the Steam library. The title screen was now upright, but the 3D world was upside down,
  the menu buttons sat at the top and the laser pointer missed them. Steam's 2D preview showed the world
  upright. So the flip was wrong: SteamVR handles OpenGL orientation correctly.
- **19:07** Diagnostic run with `MESA_DEBUG=1` and a screenshot of the desktop mirror window. The only GL error
  was a `glGenerateMipmap` on a depth texture (harmless). The screenshot showed the copyright text
  vertically flipped *inside* the eye image, so the GUI pipeline itself was flipping.
- **19:10** Found the release tag `openmw-vr-0.51-rc1` (2026-05-23, "Fix menu positioning"), three weeks newer
  than the branch tip the docs point to. It fixes all five compile breaks, and among 71 changed files it
  removes a texture-matrix flip from MyGUI's render manager: the GUI bug. Switched the build to the tag and
  dropped the swapchain flip, the telekinesis fix (the tag solves it differently) and the include fixes.
  The COLLADA patch and the ShadowManager guard are still needed.
- **19:13–19:29** Incremental rebuild on the tag (323 steps, 16 minutes).

## Playable

- **19:35–19:47** First real session: into the game and playing. Remarks: low rendering resolution, small and
  hard-to-read text. SteamVR's summary: 1440×1440 per eye, CPU 15.3 ms and GPU 28.6 ms per frame, 57% of
  frames reprojected (the game ran at about 31 fps).
- **19:58** Readability: VR panels a third larger (now [patch 03](../patches/03-larger-vr-ui.patch)), font size 18
  (OpenMW's maximum), desktop mirror window off.
- **19:59–20:10** Second session: frame numbers essentially unchanged. Pulled Steam's background recording
  (it captures the headset view) and converted it to MP4; the stills show the world upright and the VR quick
  menu readable.
- **~20:15** Found SteamOS's default clock caps: CPU boost off (every core at most 2.0 GHz; the prime core can
  reach 3.05) and GPU "auto" at most 629 MHz (the chip can reach 903). There was no thermal throttling.
- **20:23–20:26** Session in Performance mode: caps lifted, SteamVR raised the resolution to 1728×1728, GPU time
  fell to 23.1 ms and the game reached about 40 fps. It looked sharper but felt no smoother, maybe more
  stuttery, which fits a frame rate stuck between SteamVR's 36 and 72 fps cadences.
  Also noticed SteamOS had updated itself to 0.4.3 (build 20260930.6234839) during the day; the build kept
  working.

## Documentation

- **21:00** Wrote this repository: the scripts and patches in their final form plus these docs.
- **21:03** Started a from-scratch build with the final scripts in a separate directory
  (`ROOT=~/openmw-vr-cleantest`) to confirm the instructions reproduce the build. A fresh clone of the release
  tag took all three patches and configured cleanly.
- **21:08** The headset's kernel crashed and the headset rebooted: a NULL-pointer dereference in `kswapd0`
  (memory reclaim) on SteamOS 0.4.3's new kernel. At the time the clean build was at step 258 of 1777
  (OpenSceneGraph, 6 jobs), SteamVR was running and Steam was installing a large game. Nothing was lost.
  Lowered `build.sh`'s default to 4 jobs and documented the risk.
- **21:11–21:13** Packaged the binary release (24 MB) from the working build, which has the same tag and
  patches. Verified it by unpacking it into a fresh directory, running its `setup.sh` (library check, launcher)
  and launching it: it loaded its own config and resources, created the OpenXR session at 1728×1728 and loaded
  Morrowind, Tribunal and Bloodmoon. The from-scratch build test still needs a complete run.

Next: a steady 36 fps per-app frame-rate lock with a pinned resolution, then profiling and multiview
([PERFORMANCE.md](PERFORMANCE.md#next-steps)).

# 2026-12-11: back after ten weeks, release 1.1.0

Why now: the mod was listed on unflatvr.com with a C, someone had forked it, and nothing had been done
since October. Times are the headset's.

## What we found

- **The C is arithmetic.** UnflatVR computes the grade from a listing's fields. Ours scored 65 of 100 with
  0 of 25 for controls because the control type was unset ("Unknown"), not because anyone had judged them.
- **Release 1.0 no longer installed.** The headset had moved from SteamOS 0.4.3 to 0.5.11. FFmpeg (61 → 62)
  and ICU (74 → 78) had changed, and `openmw_vr` could not find 8 libraries.
- **The game never knew it was on Frame controllers.** With no Frame bindings in OpenMW-VR, SteamVR
  emulates Oculus Touch, and its remapping file shows the cost: B, X and Y arrive as one button, three
  D-pad directions as another, the bumpers copy the triggers, the right Menu button is dead.
- **The fork** (astromaddie's "OpenMW Frame", GPL-3.0, credits us) had bound the Frame natively, fixed the
  shutdown crash and bundled its libraries, and had done no performance work. Decision: adopt its engine
  work selectively, with credit, and keep our own layout, scripts and name.

## The build on SteamOS 0.5.11

- **11:56** First build with the new `build.sh` in a separate root: Boost, then a private FFmpeg 7.1.6
  (shared, only the formats Morrowind and common mods play, 90 seconds to build).
- **12:00** Configure passed under CMake 4 with `CMAKE_POLICY_VERSION_MINIMUM=3.5`. The build stopped at
  once: Ninja had no rule for `libicui18n.a`, because OpenMW's bundled-ICU step doesn't declare what it
  produces. Patch 04 declares it.
- **12:07** Restarted with all eight patches. One compile error 23 minutes in: the debug-messenger cleanup
  ported from the fork's patch 04 passed an extra argument (the fork corrects it in its own patch 13).
- **12:32** Build finished. `build.sh` had meanwhile learned to re-sync the source by content when a patch
  changes, so the fix rebuilt 12 steps in 10 seconds, not everything the patches touch.

## What the headset said, not worn, over SSH

- **Startup:** `XR_VALVE_frame_controller_interaction: enabled`, no OpenXR errors (the profile with the
  bumper paths was accepted; the HTC Cosmos error that 1.0 logged on every start was a misnamed profile in
  upstream's database, now corrected), no script errors.
- **A wrong first attempt at upgrading saved bindings.** The first version merged missing controller
  profiles inside the settings renderer. The startup log showed no binding upgraded: OpenMW stores a
  setting's default the first time it is registered, so the renderer is handed the October default for
  ever. Reworked as a version conversion (saved-bindings version 4 → 5) that reads the code's defaults; the
  next start upgraded all 21 saved bindings, and the one after that upgraded none.
- **Quitting.** SIGTERM reaches the game as a normal quit request. It quit "peacefully" with exit code 0
  five times, three of them with the crash catcher on. That is at the main menu of a session that never got
  focus; a quit from inside the headset is still to be seen.
- **The release tarball** (33 MB), unpacked into a fresh directory: checksum, `setup.sh`, FFmpeg resolved
  from its own `lib/`, start, quit.
- SteamVR switches the display to 72 Hz for the game and back to 90 Hz afterwards, and reports a 72 fps
  target for it. Something for the performance release.

## The crash nobody had seen

- **12:46** A last check before handing over: load the October save from the command line. The game died
  two seconds after Pelagiad appeared, every time. The crash was inside Mesa, in a draw call of OpenMW's
  transparent pass.
- **12:50–13:05** Three wrong guesses, each tested alone and each cleared: patch 08's depth-mipmap change,
  patch 06's focus pause, display lists. Then the control that should have come first: a build with none
  of the new engine patches crashed the same way. Not ours, then, but the engine on SteamOS 0.5.
- **13:13** The owner put the headset on to look while a test run started from SSH was on screen.
  `gamescope` hit an assertion and the whole session restarted. Tests stopped; from here on, runs were
  announced and the headset stayed off during them.
- **13:18** The owner loaded the save from the Steam library with the headset on: same crash. The same run
  showed the Frame controllers on their native profile for the first time.
- **13:21–13:30** Three settings cleared (alpha coverage, reverse-Z, the transparent post-pass). Then the
  engine itself, where the stack pointed: skip the transparent pass's framebuffer work, and the scene ran
  for a minute. Bind without copying: ran. Copy depth and stencil together: ran, with the owner walking
  around Pelagiad in it. The depth-only copy of a packed depth-stencil buffer is what Mesa 27's Zink
  cannot take. That is patch 09.
- **13:32–13:43** Full build with nine patches: the save loaded three times, 80 seconds in the world each,
  no GL errors, and a clean quit from inside the game each time, once with the crash catcher on and once
  with reverse-Z off. Re-packaged and installed as the candidate.
- **13:44–13:47** The owner's play test from the Steam library: the save loaded, 2 minutes 40 seconds in
  and around Pelagiad on the Frame's native controller profile, a quicksave, a quit from inside the
  headset that ended "peacefully". No errors in the log, no core dump. SteamVR's summary, the first record
  on SteamOS 0.5: 1728×1728 at 72 Hz, CPU 17.0 ms and GPU 22.9 ms per frame, 46% of frames reprojected,
  about 39 fps from the game. The same as October in Performance mode.
- SteamVR's session summaries stopped reaching the journal after the session restart at 13:13; they are
  always in `~/.local/share/Steam/logs/vrcompositor.txt`, which `measure.sh` now reads.

## The rest of the play test, and a review

- **13:51–14:19** More sessions by the owner, all ending cleanly. Confirmed in the headset: the whole
  right-handed layout (door with grip and A, B as back, jump, attack, swinging a weapon, both bumpers, the
  D-pad quick keys, Menu, View, the trigger clicking in menus), a new game with its intro video, and the
  Steam button menu pausing the game. An early report that the menu did not pause turned out to be a
  session in which SteamVR never took focus from the game; the log lines patch 06 now writes at each pause
  and resume are there to settle that kind of question.
- **A fresh review of the whole branch** found no critical defect and three things worth fixing before a
  tag. The Menu button opened the VR menu, the one View opens, because that is what the engine's own
  game-menu action does in VR; the binding now opens the game menu itself. In left-handed play the
  pointer was asked for as the right hand's, so the ray would have come out of the wrong controller.
  And `build.sh`, run over a build tree left by release 1.0, would have kept SteamOS's FFmpeg, because
  CMake does not look again for what it has cached; reproduced on the headset by planting the old
  entries, then fixed by clearing them before configuring. A fourth, which the review rated lower: a new
  game or a loaded save clears the engine's pause tags, so a save that finishes loading with the headset
  off would have run unattended; the pause is now put back.
- **14:20–14:25** Final package: nine patches, 33 MB, built and installed on the headset, the fixture save
  loaded and quit through the launcher with no errors.

Not exercised: the left-handed layout in the headset, and the pause being put back after a load that
happens while the headset is off (a load started from the command line finishes before the first frame,
so the ordinary pause covers it).

## Half the frame rate, found

The same day, after release 1.1.0 was published.

- **~14:30–15:15** `scripts/bench.sh`: a list of configurations, each started through Steam from the same
  save, measured and quit. The first series (14:58) was run with the owner in the headset and lost most
  of its runs when the headset came off. One of the three that counted showed 60 fps with
  `lighting method = shaders`, and that was reported as a likely win too early.
- **~15:20** Unattended runs. SteamVR renders a game at full rate with the headset off once
  `power.pauseCompositorOnStandby` is 0 (the tool takes `1` and `0`, and reads `true` as 0). Patch 10
  lets the game hold the head level, so the view does not depend on how the headset lies. The dashboard
  that SteamVR shows ten seconds after a game exits keeps the next game from getting focus;
  `vrcmd --hidedashboard` removes it.
- **15:36–15:55** Series 02, sixteen runs with the baseline three times among them: every configuration
  at 36.0 fps but one. The 60 fps had been a different view. A frame rate that SteamVR pins at half the
  display rate cannot rank anything.
- **15:57** `perf record` on the running game: the game's draw thread spends half its time in
  OpenSceneGraph's uniform handling, and the driver library is a small part of it. The conclusion drawn
  then, that the cost lay in the engine per drawn object, was wrong about which thread mattered.
- **16:23** The bench learns to record CPU time per thread and frame. The busiest thread is not the
  game's but Mesa's `gdrv0`: 16.7 ms a frame, 8.9 of it in the kernel. The call chain of its kernel
  samples ends at one address in `libgallium`; disassembled, a `vsnprintf` followed by a `write`.
  `/sys/kernel/tracing/trace` is full of `mesa:st_draw_gallium` lines from `openmw_vr`.
- **16:29–16:35** A small library that refuses to open `trace_marker`, loaded with `LD_PRELOAD`. Two
  interleaved pairs: 36 fps with the markers, 72 without, while a build was compiling on the headset.
- **16:17–16:51** In parallel, the multiview build (patch 11, on its own branch): 35 minutes.
- **16:52–17:04** Series 04 on a quiet machine: 34–36 fps with the markers; 72 without, unevenly paced;
  88.9 at 90 Hz with 1% late frames; 60 at 120 Hz. Multiview crashed in all five of its runs.
- **~17:08** The library and the 90 Hz setting put on the installed 1.1.0 for a play test.
- **17:18–17:24** The owner's play test at 90 Hz, a cave and the Ascadian Isles: SteamVR reprojected 26%
  of the frames, against 46% at 72 Hz earlier that day. Better, and not the clean 90 the bench had shown.
- **17:28–17:42** Could the engine ask for its refresh rate? A patch that requests one through
  `XR_FB_display_refresh_rate` first stopped the game at start-up (a default setting that the engine's
  typed settings did not declare; its error dialog then kept Steam from starting the game again), and,
  rewritten to take the rate from the environment, showed that SteamVR offers exactly one rate there, the
  one its own setting chose. Dropped.
- **17:44–18:08** Other places. `coc "Balmora"` after loading the save; at 72 Hz every place but Pelagiad
  kept SteamVR's count of reprojected frames at 2–6% for the session, Vivec included. Pelagiad: 29%,
  with the engine reporting 71.9 frames a second.
- **17:57–18:13** An attempt to measure that from inside the engine (how many refreshes each frame
  spans, from the predicted display times) read zero missed refreshes everywhere, and was dropped for a
  small program that reads SteamVR's own counters before and after the measured part. Pelagiad: 40%
  reprojected; Vivec: 1%. The GPU time of a Pelagiad frame is 8 ms, of a Vivec frame 2.
- **18:13–18:26** Series 07, Pelagiad with one thing changed at a time. A lower resolution helps, as
  expected. So does `transparent postpass = false`, from 30–35% to 5%: the pass redraws every transparent
  object, every leaf, for post-processing shaders that are not there. At 90 Hz SteamVR held the game at
  45; the 88.9 frames a second of the afternoon had been the lucky side of a threshold.
- **18:26–18:49** A `settings.cfg` next to the binary is read as defaults under the player's own, so the
  postpass can be off for everyone without an engine change. Series 08 and 09 with it: 72 Hz keeps
  reprojection at 0–4% in four places (0–9% in the Balanced profile), 80 Hz does badly at Pelagiad, 90 Hz
  gives 5–37%. The recommendation of the afternoon, 90 Hz, was wrong, and came from judging by the
  engine's frame times.
- **19:16** The owner's second play test, on the installed 1.1.0 with the library, the postpass default
  and SteamVR's 72 Hz: "looked great", much smoother; SteamVR counted 2.9% of the frames reprojected
  over the minute it lasted. Its log ends with a thousand `xrLocateViews` errors: closed with Steam's
  Exit game, the engine runs on for five seconds without a session. Noted for a later release.
- **19:21–19:45** Release 1.2.0. The build; an independent review of everything since 1.1.0, which found
  nothing that breaks install, start or play, and a handful of things that were then fixed (the optional
  refresh rate could not be changed once set, and a SteamVR tool that hangs would have kept the game from
  starting); the package, 33 MB; the package installed over 1.1.0 as a player would, started through
  Steam, and measured: 72 frames a second with 5% reprojected at Pelagiad and none in Vivec, against 36
  and 50% for the same binaries run the way 1.1.0 ran.
- **20:30–21:20** Pictures for the README, taken with nobody in the headset: the game started from a
  shell with its mirror window on, a console command to pick the place, the window grabbed. The same view
  with the transparent postpass on and off: no difference to see. The pictures also showed what the
  measured "places" had been. `coc "Balmora"` is a bare hillside outside the town; the spot used for Vivec
  is under water beside the Arena canton; the one for Ald-ruhn, an ash storm in the Ashlands. Positions
  inside the towns were then read from the game's own data (where its townspeople stand), photographed,
  and measured with the installed package (series 10): 0–1% of the frames reprojected at 72 Hz in eight
  towns, 2% among the trees outside Pelagiad; at 90 Hz 7% on Balmora's riverside and 1% on a Vivec
  canton. The claim of the release stood, on better evidence than it was first made on.

## What the freed time buys

Still 2026-12-11, for release 1.3.0; all of it with nobody in the headset.

- **21:35–21:50** Series 11, what things cost: 1920 per eye is nearly free, the panels' 2160 is not
  among trees, sharper texture filtering costs nothing, shadows, the water shader and distant land are
  each too much as they come, and anti-aliasing crashes the game.
- **21:50–22:30** Reading the transparent pass for the anti-aliasing crash turned up a copy of the whole
  depth buffer in the middle of every frame, for effects that are off. An environment switch to skip it:
  a third of the GPU time among the trees gone, and no crash with anti-aliasing. Two wrong turns on the
  way: a second detour of the same kind (the distortion pass) that turned out to cost nothing, and a
  theory about a 4096-pixel framebuffer that the next series refuted.
- **22:30–23:05** The switch became patch 11, which asks the post-processor each frame whether the copy
  has a reader. Verified by switching each reader on, by screenshots with and without, and with the new
  defaults (1920 per eye, trilinear, 16× anisotropy) in four places and two performance profiles: 0–3%
  reprojected.

## Where the GPU's time goes, and a headset that asked for a restart

2026-12-11, late, and 2026-12-12.

- **12-11 23:05–23:25** Multiview: with the depth copy out of the default path the crash is gone. Series
  18 with a build from the `multiview` branch: a quarter of the CPU time freed, little for the GPU.
- **12-11 23:30** The driver turns out to carry its own tracing (`MESA_GPU_TRACES`). Series 19 traced
  five runs; the headset was put to sleep in the middle and finished the series in the morning.
- **12-12 09:35–09:50** The traces read: a frame among the trees costs the GPU 8.0 to 9.5 ms, not the 3
  to 7 SteamVR's figure had suggested, and the whole of the "cliff" between 1920 and 2048 pixels is
  under a millisecond. `benchtool.py gputrace` itemises a frame. Series 20 tried driver and engine
  settings against that measure and found one that matters: drawn directly, not in tiles, the frame
  costs 6.6 ms where it cost 8.7.
- **12-12 09:48** gamescope crashed as run 8 of that series ended, with nobody near the headset. The
  script went on, its launch command started a second Steam, and SteamOS reset the first
  ([TECHNICAL-NOTES](TECHNICAL-NOTES.md#a-second-steam-and-steamos-resetting-the-first)). The owner saw
  an error and restarted the headset; nothing was lost. The script now refuses to launch without the
  session's Steam and stops a series at the first run that does not start.
- **12-12 10:40–11:00** With the owner's word, the driver series again, and nine runs of nothing: after
  the restart the controllers were asleep, the game took itself for one played with keyboard and mouse,
  and its tutorial for that hid the world. A screenshot showed it; the unattended switch now drops such
  messages and the report calls out a run that culled nothing.
- **12-12 11:00–11:15** Series 21 on the real scene, with two new patches in the build: the copy of each
  eye into SteamVR's image is gone (0.45 ms), the HUD's accidental multisampling too (0.25 ms), and the
  driver's tuner, told to measure, draws the scene directly: 5.9 ms a frame where the morning had 8.7.
- **12-12 11:15–12:00** What that buys (series 22 to 24): the panels' own 2160×2160 at 72 Hz in ten
  places with nothing reprojected but a percent among the trees, and 90 Hz at 1920×1920 in towns. The
  defaults follow. All of it measured, none of it seen.
- **12-12 12:00** Seen. The test package installed next to 1.2.0 and a session from the Steam library:
  it ran very well and looked clearly better than 1.2.0. SteamVR's count for it: 109 reprojected
  refreshes in 14,253, 2 dropped.
- **12-12 12:10–12:40** Two more sessions: 90 Hz at 1920×1920 from the Ascadian Isles to Balmora, and
  72 Hz at full resolution in and around Balmora. Both ran well; the full resolution at 72 Hz was
  preferred. A fresh review of everything since 1.2.0 meanwhile: nothing critical in the engine patches
  or the defaults, and a list for the rest. The bench's Steam check could not tell the session it
  started in from one that had just come back; putting things back could be interrupted; a 1.2.0 user
  with 90 Hz set would land on 90 Hz at 2160×2160 unwarned; and "a third of the frame's GPU time" for
  the depth copy was SteamVR's figure, not the frame.
- **12-12 12:40–13:10** The fixes, each with a test first; the bench's guards got a test of their own
  that runs against stand-ins. Release 1.3.0 built, packaged, installed and started through Steam.
- **12-12, afternoon** From the owner's play: menu windows side by side cut into each other, and in
  a shop the price sits behind your own inventory. The source says why. Windows stand
  45° apart on an arc whatever their width, a slot of 0.83 m, and the wide ones are 1.29 m since
  patch 03 made the menus larger (0.97 m upstream, so the fault is older than the patch and milder
  there). Development pauses here to hear from people who use the mod; the fix is release 1.3.1 in
  the [roadmap](ROADMAP.md).
