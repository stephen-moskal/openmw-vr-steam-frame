# Performance

Up to release 1.1.0 OpenMW-VR ran at about half the display rate on the Frame: 33–40 fps, with SteamVR
filling in the other frames. In December 2026 two causes were found, neither of them the engine's speed:
the graphics driver wrote a trace marker into the kernel at every draw call, and the engine drew every
transparent object twice for a feature nobody uses by default. With both stopped, the game keeps
SteamVR's 72 Hz in every place we measured, with between none and a tenth of the frames reprojected. A
day later the GPU's time was itemised, and release 1.3.0 draws each eye at the panels' own 2160×2160
with next to nothing reprojected. This page has the measurements, how they were made, and
what is planned next.

## Where it stands

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/chart-frames-delivered-dark.svg">
  <img alt="Release 1.1.0 delivered 36 new frames a second out of the display's 72 in the Pelagiad test scene; release 1.2.0 delivers 68; release 1.3.0 delivers 71 while drawing 2160×2160 per eye, where the others drew 1728×1728." src="images/chart-frames-delivered-light.svg" width="760">
</picture>

Measured on 2026-12-11 with [`scripts/bench.sh`](BENCH.md): SteamOS 0.5.11, the engine of release 1.1.0
(with patch 10, which only the bench uses), 1728×1728 per eye, 20 to 30 seconds measured after the scene
has settled. The runs were unattended: the headset was not worn and the game held the view level and
forward, so these numbers compare with each other, not with a session someone played.

The figure that counts is the share of display refreshes SteamVR had to fill with a reprojected frame
because the game's frame was not ready, counted by SteamVR itself over the measured part of a run.

| Pelagiad, outdoors among trees, 72 Hz | Frames per second | Reprojected |
|---|---|---|
| As in release 1.1.0: trace markers on | 34–36 | 50% (SteamVR holds the game at half rate) |
| Trace markers off | 72 | 30–40% |
| Trace markers off, transparent postpass off | 72 | 3–5% |

With both off, by place and display rate:

| Place | 72 Hz | 80 Hz | 90 Hz |
|---|---|---|---|
| **In towns** (series 10, the installed 1.2.0 package) | | | |
| Balmora, on the riverside street | 1% | – | 7% |
| Vivec, on top of a canton | 0% | – | 1% |
| Suran | 1% | – | – |
| Ald-ruhn, Sadrith Mora, Caldera, Pelagiad village, the middle of Seyda Neen | 0% each | – | – |
| **In open country** (series 08, and the package checks) | | | |
| Among the trees outside Pelagiad (the most GPU time) | 2–5% (six runs) | 46% | 14%, 28% |
| The shore at Seyda Neen | 0% | – | 17% |
| A bare hillside outside Balmora | 0% | – | 37% |
| Under water beside Vivec's Arena canton | 0% | 0% | 5% |
| **Balanced profile** (series 09) | | | |
| Among the trees outside Pelagiad | 9%, 6% | – | 12% |
| Under water beside Vivec's Arena canton | 0% | – | 9% |

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/chart-reprojection-by-rate-dark.svg">
  <img alt="At 72 Hz SteamVR filled in between 0% and 4% of the frames in five places; at 90 Hz it filled in 21% among the trees outside Pelagiad, 17% on the shore at Seyda Neen, 37% on a hillside outside Balmora, 7% on Balmora's riverside street and 1% on a Vivec canton." src="images/chart-reprojection-by-rate-light.svg" width="760">
</picture>

**What the places were.** The first series took their places from the console's "centre on cell" commands
and named them after the cell. Screenshots taken afterwards showed where those commands really lead:
`coc "Balmora"` to a bare hillside outside the town, and the one used for Vivec to a spot under water
beside the Arena canton. The rows above call those two what they were. Series 10 then measured standing
in the towns, at positions where the towns' own people stand, with a screenshot of each view; the result
was the same or better. [`config/bench/places`](../config/bench/places/README.md) has both kinds.

- **72 Hz is the rate the game keeps.** It is also what SteamVR gives a game it has no setting for, so
  the release sets nothing. At 90 Hz the game makes 89 frames a second; in towns nearly all of them
  arrive in time, in open country a good part do not, and at 80 Hz the trees outside Pelagiad were worse
  than at either.
- **The Balanced profile costs little** (CPU capped at 2.5 GHz, against 3.1 in Performance mode).
- **The frame rate the engine reports is not the measure.** It read 72 fps in runs where SteamVR
  reprojected 40% of the refreshes, and the share of long frames was the same at 0% and at 54%. An earlier
  version of this page concluded from those numbers that 90 Hz was the steadier rate; SteamVR's own
  counters say otherwise.
- **The packaged release measures the same**: installed from its tarball, 72 frames a second with 2–5%
  reprojected among the trees outside Pelagiad and 0–1% in the towns; the same binaries with the markers
  and the postpass back on, 36 and 50%.
- **Played**, the release configuration looked as before and felt much smoother to the one who played
  it. The session SteamVR recorded was short: one minute from a cave out into the Ascadian Isles, 2.9%
  reprojected. A longer one, and the [bench route](BENCH.md), are still to be recorded.

## What held the game at half rate

SteamOS builds Mesa with support for gpuvis tracing, keeps the kernel's trace buffer switched on and lets
every user write to it. Mesa then formats a line of text and makes a `write()` system call at the start
and at the end of every traced driver function, and one of those runs for every OpenGL draw call. OpenMW
makes a few thousand draw calls a frame.

[`shim/no_trace_marker.c`](../shim/no_trace_marker.c) is a small library, loaded by the launcher, that
makes Mesa's one attempt to open the marker file fail; Mesa then writes nothing. The story of how it was
found is in [TECHNICAL-NOTES.md](TECHNICAL-NOTES.md#the-driver-thread-that-was-writing-text).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/chart-cpu-per-thread-dark.svg">
  <img alt="With the trace markers on, Mesa's driver thread used 17.1 ms of CPU per frame, more than the 13.9 ms of one refresh at 72 Hz; with them off it uses 4.4 ms. The other three threads changed little." src="images/chart-cpu-per-thread-light.svg" width="760">
</picture>

What a frame cost each thread, in milliseconds of CPU time (waiting not counted), from bench series 04:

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

## The transparent postpass

With the markers gone the CPU had room, and one scene still reprojected a third of its frames: the trees
outside Pelagiad, whose frames take about 8 ms of GPU time where a view inside a town takes 1 to 4
(SteamVR's timing of the game's frames). What helped there, at 72 Hz (series 07):

| Change | Reprojected | GPU time of a frame |
|---|---|---|
| None | 30%, 35% | 8.1–8.5 ms |
| `[Post Processing] transparent postpass = false` | 5% | 6.6 ms |
| Eye resolution 1536×1536 | 5% | 4.2 ms |
| Eye resolution 1440×1440 | 2% | 4.3 ms |
| View distance 5000 (default 7168) | 0% | 2.5 ms |
| `[Shaders] lighting method = shaders` | 54% | 8.0 ms |

The postpass draws every transparent object a second time, with alpha clipping, into a depth buffer made
for post-processing shaders. Among trees that is every leaf. No such shader is in use by default, so the
pass is work nobody sees. This build turns it off through [`config/game-settings.cfg`](../config/game-settings.cfg),
which `build.sh` places next to the game as `settings.cfg`: OpenMW reads it as defaults, and a player's
own `settings.cfg` overrides it. Two screenshots of the same view, with the pass and without, look the
same. Anyone who adds post-processing shaders that need the depth of
transparent objects should set it back to `true`. (The setting also decides which depth buffer the engine
hands to the VR runtime, but only when depth sharing is switched on, `[VR Debug] disable
XR_KHR_composition_layer_depth = false`, and it is off by default.)

A lower resolution or a shorter view distance buy more, at a visible price; they stay the player's choice.

## After 1.2.0: a sharper picture

In preparation for release 1.3.0, measured the same evening (series 11 to 17). The size this section
settles on, 1920×1920 per eye, was overtaken the next day: with [the driver drawing the scene
directly](#tiled-or-direct) the default is the panels' own 2160×2160. With the frame rate
settled, the question became what the freed time can buy. Everything here is at 72 Hz among the trees
outside Pelagiad, the view that costs the GPU most, unless a place is named.

**What things cost on release 1.2.0** (series 11):

| Change | Reprojected | GPU time of a frame |
|---|---|---|
| None: 1728×1728 per eye, as SteamVR recommends | 2% | 5.3–5.8 ms |
| 1920×1920 per eye | 5% | 7.0 ms |
| 2064×2064 | 45% | 9.4 ms |
| 2160×2160, the panels' own size | 18% | 9.8 ms |
| 2160×2160 on Balmora's riverside street | 2% | 5.4 ms |
| Trilinear filtering and 16× anisotropy | 2% | 6.2 ms |
| Distant land (view distance 24000) | 13% | 7.3 ms |
| Shadows, all casters | held at 36 fps | |
| Water shader with refraction, on the shore at Seyda Neen | 35% (0% without) | 7.6 ms (1.1 without) |
| Anti-aliasing, 2× or 4× | the game crashed | |

The GPU times in this section are SteamVR's figure for the game's frames. It is not the whole frame
(the [driver's own record](#what-the-gpu-does-in-a-frame) puts that at 8 to 9.5 ms where SteamVR says 3
to 7), and it climbs faster than the number of pixels where the real cost does not. The reprojection
count is what the conclusions rest on.

**The copy in the middle of the frame.** Before the transparent objects are drawn, the engine copies the
whole depth buffer of the opaque scene, for each eye and in every frame, for effects that are off by
default: soft particles, and the depth texture and distortion effect of the post-processing chain. On a
tile-based GPU like the Frame's such a copy ends the frame's render pass half-way, and the picture has to
be stored and loaded again. [Patch 11](../patches/11-skip-unused-opaque-depth-copy.patch) makes the copy
only when something reads it. Measured with a switch for it first (series 12 to 14), then with the patch
deciding by itself (series 15):

| | With the copy | Without |
|---|---|---|
| GPU time of a frame, 1728×1728 | 4.7–5.4 ms | 2.4–3.6 ms |
| Reprojected at 1920×1920 | 5% | 2% |
| Reprojected at 2048×2048 | 41% | 11–12% |
| Reprojected at 90 Hz, a hillside outside Balmora | 37% | 0% |
| Reprojected at 90 Hz, the shore at Seyda Neen | 17% | 1% |
| Reprojected at 90 Hz, among the trees | 14–28% | 43% (no better) |

With soft particles, post-processing or the transparent postpass switched on, the copy is made as before
(5.6 to 7.1 ms in the same view). Screenshots of the same views with and without the copy show no
difference. The copy was also the anti-aliasing crash: on a multisampled buffer it is a resolve that
Mesa's Zink does not survive. Without it the game runs with anti-aliasing, at a price nobody should pay
here (2× reprojects half the frames among the trees).

**The defaults of that evening.** [`config/game-settings.cfg`](../config/game-settings.cfg) was given
1920×1920 per eye (2160×2160 since the next day), trilinear texture filtering and 16× anisotropy. With
patch 11 (series 15 to 17):

| Place | Performance profile | Balanced profile |
|---|---|---|
| Among the trees outside Pelagiad | 2%, 2% | 2%, 3% |
| Balmora, riverside street | 1% | 0% |
| Vivec, top of a canton | 0% | 0% |
| The shore at Seyda Neen | 0% | – |

That is 23% more pixels than release 1.2.0 draws, at the reprojection 1.2.0 has. 2048 would be the next
step and is fine in towns (1% on Balmora's street); among trees it is not (11%). A player's own
`settings.cfg` still decides: with the four values set to `auto` there, the game drew 1728×1728 again.

The sharper default was a choice for 72 Hz. At 90 Hz the shore at Seyda Neen, which held at 1728×1728
(1%), reprojected 22% at 1920×1920. (That was before the driver drew the scene directly:
[since then](#tiled-or-direct) 90 Hz works at 1920×1920.)

**Tried and dropped.** The engine also leaves the scene's framebuffer once per eye to clear a small
"distortion" texture; skipping that changed nothing measurable (series 14). A guess that the cost jumps
when the two eyes' framebuffer passes 4096 pixels in width was wrong twice over: each eye has the
framebuffer to itself, and the cost climbs steadily (series 13).

## What the GPU does in a frame

Measured on 2026-12-12 (series 19 and 20). The Vulkan driver can write down every render pass with the
GPU's own clock; `gputrace=1` in a bench matrix asks for it and `benchtool.py gputrace` reads it
([BENCH.md](BENCH.md#what-the-gpu-did-gputrace1)). The figures are per frame, both eyes, at 72 Hz with
patch 11.

**What a frame costs.**

| Place, size per eye | GPU time of a frame | Reprojected |
|---|---|---|
| Trees outside Pelagiad, 1728×1728 | 8.0 ms | 2% |
| The same, 1920×1920 (the default at the time) | 8.7 ms | 3–5% |
| The same, 2048×2048 | 9.5 ms | 43% |
| Balmora's riverside street, 1920×1920 | 7.5 ms | 3% |

So a refresh of 13.9 ms has room for about 9 ms of the game's drawing, and the difference between a
size that holds and one that does not is under a millisecond. Two fifths more pixels cost a fifth more
time: much of a frame does not depend on the size.

**Where it goes**, among the trees at 1920×1920 (8.7 ms):

| Part of the frame | GPU time |
|---|---|
| The scene, one render pass per eye, 3000 draw calls in all | 6.8 ms |
| ... of which: sorting the triangles into the 12 tiles the GPU draws a pass in | 1.6 ms |
| ... of which: drawing the tiles | 5.2 ms (0.8 of it clearing them) |
| The rest of the second eye's scene, in 22 small passes | 0.6 ms |
| Each eye's finished picture drawn into a buffer of its own | 0.5 ms |
| Each of those buffers copied into SteamVR's image | 0.5 ms |
| The HUD's texture (1024×1024, anti-aliased, drawn again in every frame) | 0.3 ms |

The 22 small passes are particle systems. Each uploads its vertices again for each eye; for the first
eye the driver moves the upload ahead of the pass, for the second it cannot and ends the pass there.
It costs nothing we can measure: at 1728×1728 the eye that is cut up takes 3.35 ms, the other 3.50.

**What changes it** (series 20; one run each, so differences under 0.2 ms mean nothing):

| Change | GPU time of a frame | Reprojected |
|---|---|---|
| None | 8.71 ms | 5% |
| The depth copy back (soft particles on) | 9.28 ms | 11% |
| The driver without its coarse depth test (`TU_DEBUG=nolrz`) | 9.05 ms | 9% |
| `[Camera] reverse z = false` | 8.50 ms | 5% |
| `[Shaders] lighting method = shaders` | 8.76 ms | 3% |
| `[Shaders] lighting method = legacy` | 8.68 ms | 5% |
| Texture filtering as OpenMW ships it (4× anisotropy, nearest mipmap) | 8.64 ms | 5% |
| **The driver draws every pass straight into its image, not in tiles (`TU_DEBUG=sysmem`)** | **6.55 ms** | **1%** |

One more thing in that table is not followed up yet: **`lighting method = shaders`** costs the GPU the
same and the CPU less, 5.9 ms of main-thread time a frame where the default takes 7.4, and 19.6 ms over
all threads where it takes 21.9. The rest of this section is what was done about the others.

**Two passes that did nothing** are gone (patches [12](../patches/12-draw-into-the-runtime-image.patch)
and [13](../patches/13-vr-menu-textures-without-multisampling.patch)). Each eye's finished picture is
drawn straight into SteamVR's image: with the old copy switched back on the same build takes 8.45 ms a
frame, without it 8.0. And the HUD's texture had been multisampled by accident: the engine asked for
"1 sample", which OpenSceneGraph takes for multisampling and the driver rounds up to two. It cost
0.31 ms a frame and costs 0.06.

### Tiled or direct

A tile-based GPU draws a render pass once per tile, in a small fast memory of its own, which saves
memory traffic where pixels are drawn over many times. This game's scene is 3000 small draw calls with
cheap pixels, and going through them once for each of 12 to 16 tiles costs more than the tiling saves.
The driver chooses per pass with a tuner, and by default the tuner estimates from the amount of data.
Series 21 tried its other settings (the trees, 1920×1920, a build with patches 12 and 13):

| Driver setting | GPU time of a frame | Reprojected |
|---|---|---|
| Default (`TU_AUTOTUNE_ALGO=bandwidth`) | 8.0 ms | 1–3% |
| **`TU_AUTOTUNE_ALGO=profiled`: measure both ways, keep the faster** | **5.9 ms** | **0%** |
| The same with `TU_AUTOTUNE_FLAGS=preempt_optimize` | 6.0 ms | 0% |
| `TU_AUTOTUNE_ALGO=profiled_imm` | 6.6 ms | 0% |
| `TU_AUTOTUNE_ALGO=prefer_sysmem` | 5.9 ms | 0% (the run lost focus for five seconds) |
| Every pass direct, by debug switch (`TU_DEBUG=sysmem`) | 5.9 ms | 0% |
| `TU_AUTOTUNE_FLAGS=preempt_optimize` alone | 8.0 ms | 1% |
| `TU_AUTOTUNE_FLAGS=big_gmem` | 14.6 ms | 50% (held at 36 fps) |

With `profiled` the driver finds by itself that the two scene passes are faster drawn directly (4.7 ms
where tiling takes 6.8). Now and then it tries the other way again, which shows in the 95th percentile
of the frame's time (6.6 ms) and nowhere else. From 1.3.0 the launcher that `setup.sh` writes sets it; a
value already in the environment is kept. SteamVR dropped no frame in any of these runs.

What a bench cannot show: SteamVR's compositor has to interrupt the game's drawing at every refresh, and
it can do that between tiles more finely than inside one long pass. Some of the tuner's options exist
(by their names) to keep that interruption prompt. Whether the picture stays as steady under the head
with direct passes of 2 to 3 ms was for sessions in the headset to judge, and the first three found
nothing wrong: [see below](#next-steps).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/chart-gpu-frame-time-dark.svg">
  <img alt="Among the trees outside Pelagiad a frame took the GPU 8.7 ms at 1920×1920 per eye; 8.0 ms with two idle passes removed; 5.9 ms with the driver drawing the scene directly; and 6.8 ms at the panels' own 2160×2160, as release 1.3.0 ships. Beyond about 9 ms SteamVR has to fill in frames." src="images/chart-gpu-frame-time-light.svg" width="760">
</picture>

**What it buys** (series 22 and 23; the last of them is the configuration as it ships, nothing
overridden):

| Place | 2160×2160 per eye at 72 Hz | 1920×1920 at 90 Hz |
|---|---|---|
| Trees outside Pelagiad | 6.7–7.0 ms, 0–1% reprojected | 6.1 ms, 4% (at 1728×1728: 5.5 ms, 2%) |
| Balmora, riverside street | 5.2 ms, 0% | 4.7 ms, 0% |
| Seyda Neen, the shore | 6.3–6.9 ms, 0% | 5.6 ms, 0% |
| Suran | 6.6 ms, 0% | |
| Seyda Neen, the village | 5.8 ms, 0% | |
| Pelagiad, the village | 5.6 ms, 0% | |
| Caldera | 5.5 ms, 0% | |
| Sadrith Mora | 4.9 ms, 0% | |
| Ald-ruhn | 4.8 ms, 0% | |
| Vivec, top of a canton | 4.0 ms, 0% | |

The same trees at 2160×2160 with the driver's default tuner: 9.2 ms and 13–26% reprojected.

So the default size is now the panels' own: 2160×2160 per eye, half as many pixels again as release
1.2.0 draws (56% more), at its reprojection. In SteamOS's Balanced profile it is the same in the four
places tried: nothing reprojected among the trees, in Suran, on the shore and in Balmora (series 24).
The Powersave profile was not measured. 90 Hz has become a choice at 1920×1920: standing still, nothing reprojected on Balmora's
street and on the shore and 4% among trees (one run each), where release 1.2.0 had 7%, 17% and 14–28%.
What somebody who had set 90 Hz under 1.2.0 gets on updating, 90 Hz at 2160×2160, was not measured; `setup.sh` tells them to choose.

All of these runs were traced, and tracing is not free: among the trees the same configuration read 2%
untraced and 3–5% traced the day before.

**Played** (2026-12-12, a test package with this engine and these settings, SteamVR's count over each
session, loading screens included): three minutes at 72 Hz, 0.8% of the refreshes reprojected and 2
dropped; six minutes at 72 Hz in and around Balmora, indoors and out, 2.6% and 7; eight minutes at 90 Hz
and 1920×1920 from the Ascadian Isles to Balmora, 6.7% and none. A played session costs more than a
view held still: the world loads as one walks.

## Setting the refresh rate

SteamVR runs a game it has no setting for at 72 Hz, although the headset's own default is 90, and 72 is
what the measurements above recommend. To try another rate, run `setup.sh --refresh-rate 90` (and, from
1.3.0, set the four eye-resolution values to 1920 in your `settings.cfg`, see
[what it buys](#tiled-or-direct)): the
launcher then keeps SteamVR's rate for the game at that value, checking at every start. The rate stays in
SteamVR when the option is dropped; `setup.sh --refresh-rate 72` and one start of the game put the
default back. The rate is a per-game setting of SteamVR and can be read and set by hand with SteamVR's
command-line tool:

```sh
vrcmd=/opt/steamvr/bin/linuxarm64/vrcmd
$vrcmd --settings-int steam.app.<shortcut id>.preferredRefreshRate        # prints nothing if it is not set
$vrcmd --set-settings-int steam.app.<shortcut id>.preferredRefreshRate 90
```

`<shortcut id>` is the number SteamVR's log shows for the game (`appkey=steam.app.…` in
`~/.local/share/Steam/logs/vrserver.txt`); Steam also passes it to the launcher as `SteamAppId`. The tool
can set the key but not remove it ([`tools/vrstats.cpp`](../tools/vrstats.cpp) can); 72 is the same as
not set. The engine cannot ask for a rate itself: the runtime offers `XR_FB_display_refresh_rate`, but
through it SteamVR lists a single rate, the one its setting has already chosen (tried on 2026-12-11 with
an engine that requested 80 and 90 Hz: "rates offered: 72 Hz").

## What made no difference while the markers were on

A series of settings was run before the first cause was known (series 02, 2026-12-11: 16 runs, three of
them the baseline). Every run measured 35.9 to 36.2 fps except one, because the driver thread was the
limit and these settings hardly touch it:

| Setting | Effect while the markers were on |
|---|---|
| `[Shaders] lighting method = shaders` | Cull 4.5 → 3.5 ms; frame rate unchanged. An early run that showed 60 fps with it was a different view, not the setting |
| 4 lights per object (default 8), `transparent postpass = false` | None on the frame rate |
| Eye resolution 1440×1440 | The engine's GPU timer 10.4 → 8.8 ms; frame rate unchanged, so the frame was not limited by pixels |
| `mesa_glthread=false`, `MESA_NO_ERROR=1` | None, or slightly worse |
| View distance 5000 (default 7168) | 40 fps (fewer objects, so fewer draw calls and fewer markers) |

Series 07, above, ran the ones that matter again with the markers off.

## Multiview

With multiview, both eyes are drawn in one pass, which halves the draw calls. It needs an OpenSceneGraph
that has it; upstream's Windows VR releases use a 3.6.5 with multiview merged (commit `0a40582d5`). The
`multiview` branch of this repository builds against that (one patch there) and adds a fix of its own
(a second; they are not the patches 12 and 13 of the release, which came later). It is not in the
release: it waits for a look in the headset.

- **It crashed in release 1.2.0's time** (five runs of series 04, a few seconds after the world appeared).
  The suspect was the copy of the opaque depth buffer, which with multiview is made layer by layer and
  was a depth-only copy of packed depth-stencil buffers, the trigger [patch 09](../patches/09-depth-stencil-copy.patch)
  removed from the ordinary path. Patch 13 copies stencil along with depth there, and
  [patch 11](../patches/11-skip-unused-opaque-depth-copy.patch) stops making the copy by default at all.
- **With both it runs** (series 18, ten runs, 72 and 90 Hz, no crash), also with post-processing switched
  on, which brings the copy back. Whether that second patch is needed on top of patch 11 was not separated.
- **What it buys** at this build's defaults (1920×1920, 72 Hz), multiview off against on:

  | | Off | On |
  |---|---|---|
  | CPU time of a frame, all threads, among the trees | 20.5 ms | 15.5 ms |
  | The same, main thread | 7.1 ms | 5.4 ms |
  | The same on a Vivec canton, all threads | 20.2 ms | 17.7 ms |
  | Reprojected among the trees | 3% | 1%, 1% |
  | Reprojected at 2048×2048 among the trees | 11–12% (earlier series) | 14% |
  | Reprojected at 90 Hz on the shore at Seyda Neen (1920×1920) | 22% | 11% |

  So it frees a quarter of the CPU time and does little for the GPU: the higher resolutions and 90 Hz
  among trees stay out of reach.
- **The picture**: screenshots of both eyes with multiview off and on, among the trees, in Balmora and on
  the shore, show the same scene in each eye. Menus, the HUD and everything that moves have not been
  looked at; that needs someone in the headset.
- With `[Stereo] multiview = false` the multiview build performs like the ordinary one, so the newer
  OpenSceneGraph itself costs nothing.

## Earlier measurements

SteamVR logs a summary for each session in `~/.local/share/Steam/logs/vrcompositor.txt`;
[`scripts/measure.sh`](../scripts/measure.sh) files it with the conditions it ran under. These are played
sessions, with the trace markers on except in the last two:

| Session | Clocks | Eye resolution | CPU per frame | GPU per frame | Reprojected | Game's own rate |
|---|---|---|---|---|---|---|
| 2026-10-01, 11.6 min of play | SteamOS default | 1440×1440 | 15.3 ms | 28.6 ms | 57% | ~31 fps |
| 2026-10-01, 10.7 min, bigger UI, mirror off | SteamOS default | 1440×1440 | 16.1 ms | 28.4 ms | 55% | ~33 fps |
| 2026-10-01, 2.6 min | Performance mode | 1728×1728 | 15.4 ms | 23.1 ms | 44% | ~40 fps |
| 2026-10-01, main menu only, headset not worn | default | — | 6.7 ms | 29.1 ms | 51% | ~35 fps |
| 2026-12-11, release 1.1.0 on SteamOS 0.5.11, 2.7 min at Pelagiad | Performance mode | 1728×1728 | 17.0 ms | 22.9 ms | 46% | ~39 fps |
| 2026-12-11, markers off, postpass still on, 90 Hz: 6.3 min in a cave and across the Ascadian Isles | Performance mode | 1728×1728 | 9.6 ms | 12.6 ms | 26% | ~67 fps |
| 2026-12-11, the configuration of release 1.2.0 (72 Hz): 1 min, the same cave and its surroundings | Performance mode | 1728×1728 | 8.4 ms | 13.6 ms | 2.9% | ~70 fps |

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
performance settings lifts both caps, at the cost of more heat, fan noise and battery drain.

That table is from SteamOS 0.4 in October. On SteamOS 0.5.11 the profiles are Powersave, Balanced and
Performance (`steamosctl get-available-performance-profiles`; `set-performance-profile` takes the name
with its capital). Balanced caps the CPU's fast cores at about 2.5 GHz and leaves the GPU at 903 MHz, and
the game loses little in it (see the first table). The measurements of December 2026 on this page were
made in Performance mode unless they say Balanced.

## Current settings

The recommended [`settings.cfg`](../config/settings.cfg) changes only the font size and turns off the mirror
window, and [`config/game-settings.cfg`](../config/game-settings.cfg), shipped next to the game, turns off
the [transparent postpass](#the-transparent-postpass) and, from 1.3.0, sets
[the panels' 2160×2160 per eye](#tiled-or-direct) and
[sharper texture filtering](#after-120-a-sharper-picture); the launcher sets the graphics driver's tuner
(`TU_AUTOTUNE_ALGO=profiled`). OpenMW's defaults were already light: shadows, water shader and refraction, distant terrain,
groundcover, post-processing and anti-aliasing are all off; view distance is 7168 units; up to 8 lights per
object; anisotropic filtering 4×.

## Next steps

Release 1.2.0 is the configuration of the first sections; release 1.3.0 is what the two sections on
[the picture](#after-120-a-sharper-picture) and on [the GPU's frame](#what-the-gpu-does-in-a-frame)
describe.

- **In the headset.** Everything for 1.3.0 was measured with nobody wearing it, and then
  [played three times](#tiled-or-direct) on 2026-12-12. It ran very well and looked clearly better than
  1.2.0, and nothing was reported of the things only a wearer can judge: the picture under the head with
  the scene drawn in two long passes, the HUD and the menus without multisampling. Of 90 Hz at 1920×1920
  and 72 Hz at 2160×2160, the second was preferred. Still owed: a longer session on the
  [bench route](BENCH.md), recorded with `scripts/measure.sh`.

What is left after that, in the order the measurements suggest. Among the trees at 2160×2160 a frame
takes 6.8 ms of the 9 or so there are at 72 Hz:

- **Spend what is left**: a longer view distance, cheaper variants of shadows and of the water shader
  (each too heavy as it comes). One change per bench series, judged by SteamVR's reprojection count.
- **90 Hz among trees**: 2–4% reprojected at 1920×1920. Half a millisecond would settle it.
- **The last full-screen pass**: each eye's scene is drawn into a buffer and from there into SteamVR's
  image (0.5 to 0.6 ms for both eyes). With post-processing off the scene could be drawn into SteamVR's
  image at once.
- **Hidden-area mask.** The driver reports 15.64% of each eye as hidden by the lenses; the runtime
  offers `XR_KHR_visibility_mask` and the engine shades those pixels anyway.
- **`lighting method = shaders`**: 1.5 ms less main-thread time a frame; needs a look at the lighting.
- **Multiview**: it runs now and frees a quarter of the CPU time ([above](#multiview)); a look in the
  headset decides whether it moves from its branch into the release.

Later, and only if the numbers ask for it:

- **The draw thread's own overhead.** In a profile, about half of the game's draw thread is
  OpenSceneGraph walking its list of shader uniforms for every object drawn, most of which have not
  changed.
- **Cheaper VR menus.** Every visible VR menu layer is drawn into its own 1024×1024 texture every frame,
  even when nothing changed. Since patch 13 that is 0.06 ms a layer.
- **Build flags**: tuning for the Cortex-X4 and A720 cores, link-time optimisation.
- **Foveated rendering and frame synthesis** (`XR_FB_foveation`, `XR_FB_space_warp`,
  `XR_EXT_frame_synthesis` are offered by the runtime).
