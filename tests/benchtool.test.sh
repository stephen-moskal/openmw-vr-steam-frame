#!/bin/bash
# Tests scripts/benchtool.py with made-up inputs. Needs no headset. Usage: tests/benchtool.test.sh
set -uo pipefail
REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
TOOL=${TOOL:-$REPO_DIR/scripts/benchtool.py}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
failures=0
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok    $what"; else echo "FAIL  $what"; failures=$((failures + 1)); fi; }

# --- settings
printf '[GUI]\nfont size = 18\n\n[Camera]\nfield of view = 99\nviewing distance = 7168\n' >"$T/settings.cfg"
check "settings: runs" python3 "$TOOL" settings "$T/settings.cfg" 'Camera/viewing distance=5000; Shaders/lighting method=shaders; Camera/reverse z=false'
check "  replaces an existing key in place" test "$(grep -c '^viewing distance' "$T/settings.cfg")" = 1 -a "$(grep '^viewing distance' "$T/settings.cfg")" = "viewing distance = 5000"
check "  adds a key under its existing section" test "$(awk '/^\[Camera\]/{on=1;next} /^\[/{on=0} on' "$T/settings.cfg" | grep -c '^reverse z = false')" = 1
check "  creates a missing section" test "$(awk '/^\[Shaders\]/{on=1;next} /^\[/{on=0} on' "$T/settings.cfg" | grep -c '^lighting method = shaders')" = 1
check "  leaves other keys alone" grep -q '^font size = 18' "$T/settings.cfg"
check "  refuses a malformed override" bash -c '! python3 "$1" settings "$2" "no-section-here"' _ "$TOOL" "$T/settings.cfg"
check "settings: creates the file if absent" bash -c 'python3 "$1" settings "$2/new.cfg" "VR/mirror texture=false" && grep -q "^mirror texture = false" "$2/new.cfg"' _ "$TOOL" "$T"

# --- gameid: two shortcuts; ours has appid 0xDF06BBA7 = 3741769447
python3 - "$T/shortcuts.vdf" <<'PY'
import struct, sys
def entry(i, appid, name, exe):
    return (b"\x00" + str(i).encode() + b"\x00" + b"\x02appid\x00" + struct.pack("<I", appid) +
            b"\x01AppName\x00" + name + b"\x00" + b"\x01Exe\x00" + exe + b"\x00" + b"\x08")
open(sys.argv[1], "wb").write(b"\x00shortcuts\x00" + entry(0, 111, b"Other", b'"/home/steamos/other/run"') +
    entry(1, 3741769447, b"OpenMW-VR", b'"/home/steamos/openmw-vr/OpenMW-VR"') + b"\x08\x08")
PY
check "gameid: finds the shortcut for a launcher" test "$(python3 "$TOOL" gameid "$T/shortcuts.vdf" /home/steamos/openmw-vr/OpenMW-VR)" = 16070777404070559744
check "  and the other one" test "$(python3 "$TOOL" gameid "$T/shortcuts.vdf" /home/steamos/other/run)" = $(( (111 << 32) | 0x02000000 ))
check "  fails for a launcher Steam does not know" bash -c '! python3 "$1" gameid "$2" /nowhere/launcher' _ "$TOOL" "$T/shortcuts.vdf"

# --- report: one run: 150 slow frames while the scene settles (50 ms), 120 frames at 25 ms (3 s), then
# 3 frames of quitting at 500 ms. The 2 s window ends 2 s before the last frame, so it lies inside the 25 ms
# frames with half a second to spare at each end, and most of the frames of the run are slow ones.
mkdir -p "$T/bench/01-baseline" "$T/bench/02-notworn"
python3 - "$T/bench/01-baseline/frames.osgstats" <<'PY'
import sys
out, t = [], 10.0
for n in range(273):
    d = 0.05 if n < 150 else (0.025 if n < 270 else 0.5)
    t += d
    out += ["Stats Viewer FrameNumber %d" % n, "    Frame duration\t%g" % d, "    Reference time\t%g" % t,
            "    Update traversal time taken\t0.004", "    mechanics_time_taken\t0.001",
            "Stats Camera FrameNumber %d" % n, "    Cull traversal time taken\t0.003",
            "    Draw traversal time taken\t0.010", "    GPU draw time taken\t0.018"]
open(sys.argv[1], "w").write("\n".join(out) + "\n")
PY
cat >"$T/bench/01-baseline/steamvr.txt" <<'S'
Cumulative stats for pid: 1
Total..................  1000 presents.    0 dropped.  460 reprojected
Game Info..............FPS Average Target 72  ApplicationTime CPU: 17.003ms / GPU: 22.899ms
S
printf '[13:00:00.000 V] XrEventDataSessionStateChanged: state XR_SESSION_STATE_VISIBLE->XR_SESSION_STATE_FOCUSED\n[13:00:01.000 V] Creating swapchain with dimensions Width=1728 Heigh=1728 SampleCount=1\n' >"$T/bench/01-baseline/openmw.log"
printf '[13:00:00.000 V] XrEventDataSessionStateChanged: state XR_SESSION_STATE_READY->XR_SESSION_STATE_SYNCHRONIZED\n' >"$T/bench/02-notworn/openmw.log"
# A run that keeps a 100 Hz display except that one frame in ten takes two refreshes: 400 frames in
# 4.4 s, then the quit. The usual frame takes 10 ms, but that is 90.9 frames a second, and 10% are late.
mkdir -p "$T/bench/03-nearly"
python3 - "$T/bench/03-nearly/frames.osgstats" <<'PY'
import sys
out, t = [], 10.0
for n in range(403):
    d = 0.5 if n >= 400 else (0.02 if n % 10 == 0 else 0.01)
    t += d
    out += ["Stats Viewer FrameNumber %d" % n, "    Frame duration\t%g" % d, "    Reference time\t%g" % t]
open(sys.argv[1], "w").write("\n".join(out) + "\n")
PY
printf 'Total..................  1000 presents.    0 dropped.  100 reprojected\nGame Info..............FPS Average Target 100  ApplicationTime CPU: 5.000ms / GPU: 6.000ms\n' >"$T/bench/03-nearly/steamvr.txt"
# A run in which a pop-up hid the world: frames arrive, but culling takes a tenth of a millisecond.
mkdir -p "$T/bench/04-void"
python3 - "$T/bench/04-void/frames.osgstats" <<'PY'
import sys
out, t = [], 10.0
for n in range(403):
    t += 0.01
    out += ["Stats Viewer FrameNumber %d" % n, "    Frame duration\t0.01", "    Reference time\t%g" % t,
            "Stats Camera FrameNumber %d" % n, "    Cull traversal time taken\t0.0001", "    Draw traversal time taken\t0.002"]
open(sys.argv[1], "w").write("\n".join(out) + "\n")
PY
python3 "$TOOL" report "$T/bench" --window 2 >"$T/report.txt" 2>&1
check "report: runs" test -s "$T/report.txt"
nearly() { awk -v want="$1" 'NR==1 {for (i=1;i<=NF;i++) if ($i==want) c=i} /^03-nearly/ {print $c}' "$T/report.txt"; }
check "  fps is frames per second, not one over the usual frame time (about 91, not 100)" awk -v fps="$(nearly fps)" -v ms="$(nearly frame_ms)" 'BEGIN {exit !(fps > 90.4 && fps < 91.4 && ms == 10.0)}'
check "  one frame in ten was late (10%)" test "$(nearly 'late%')" = 10
row=$(grep '^01-baseline' "$T/report.txt")
col() { awk -v want="$1" 'NR==1 {for (i=1;i<=NF;i++) if ($i==want) c=i} /^01-baseline/ {print $c}' "$T/report.txt"; }
check "  fps is that of the window, not of the warm-up or the quit (40.0)" test "$(col fps)" = 40.0
check "  frame time 25.0 ms" test "$(col frame_ms)" = 25.0
check "  every frame took longer than one and a half refreshes of the 72 Hz display (late 100%)" test "$(col 'late%')" = 100
check "  SteamVR's averages are carried over" test "$(col cpu_ms)" = 17.0 -a "$(col gpu_ms)" = 22.9
check "  reprojected share of the session 46%" test "$(col 'reproj_session%')" = 46
check "  the engine's GPU timer is its own column (18.0)" test "$(col gpu_engine_ms)" = 18.0
check "  cull and draw from the camera block" test "$(col cull_ms)" = 3.0 -a "$(col draw_ms)" = 10.0
check "  resolution and focus" test "$(col eye)" = 1728x1728 -a "$(col focused)" = yes
check "  a run without focus is flagged" grep -q '^02-notworn *NO' "$T/report.txt"
check "  a run whose engine culled next to nothing is called out: no world was on screen" grep -q -E '^note: 04-void: .*0\.1 ms' "$T/report.txt"
check "  and only that run" test "$(grep -c '^note: .*culling' "$T/report.txt")" = 1

# --- snapshot: a made-up /proc with a thread whose name has spaces and brackets in it
mkdir -p "$T/proc/500/task/500" "$T/proc/500/task/501" "$T/proc/500/task/502"
echo '500 (openmw_vr) S 1 500 500 0 -1 4194304 10 0 0 0 100 60 0 0 20 0 3 0 1000 0 0' >"$T/proc/500/task/500/stat"
echo '501 (a (odd) name) R 1 500 500 0 -1 4194304 10 0 0 0 7 5 0 0 20 0 3 0 1000 0 0' >"$T/proc/500/task/501/stat"
: >"$T/proc/500/task/502/stat"   # a thread that ended while we were reading
python3 "$TOOL" snapshot 500 --proc "$T/proc" >"$T/snap.txt" 2>&1
check "snapshot: the first line carries the time, the tick rate and the process" grep -q -E '^time [0-9.]+ ticks_per_second [0-9]+ pid 500$' "$T/snap.txt"
check "  a thread is its id, its user and its system ticks, and its name" grep -q -x '500 100 60 openmw_vr' "$T/snap.txt"
check "  a name with spaces and brackets does not shift the numbers" grep -q -x '501 7 5 a (odd) name' "$T/snap.txt"
check "  a thread that cannot be read is left out" test "$(wc -l <"$T/snap.txt" | tr -d ' ')" = 3
check "  fails for a process that is not there" bash -c '! python3 "$1" snapshot 999 --proc "$2"' _ "$TOOL" "$T/proc"

# --- CPU time per thread: 4 s between the snapshots at 40 frames a second is 160 frames.
# main 1.6 s -> 10.0 ms a frame; 501 3.2 s -> 20.0 (80% of a core); 502 0.8 s -> 5.0; 503 0.16 s -> 1.0;
# 504 was born inside the window (0.16 s -> 1.0); 505 ended inside it and is left out. All: 37.0.
# Of 501's 3.2 s, 0.8 s were spent in the kernel (5.0 ms a frame); the main thread spent none there.
printf 'time 1000.000 ticks_per_second 100 pid 500\n500 90 10 openmw_vr\n501 40 10 openmw_vr:gl0\n502 0 0 openmw_vr\n503 10 0 openmw_vr:zfq0\n505 800 100 gone\n' >"$T/bench/01-baseline/threads.start"
printf 'time 1004.000 ticks_per_second 100 pid 500\n500 250 10 openmw_vr\n501 280 90 openmw_vr:gl0\n502 80 0 openmw_vr\n503 20 6 openmw_vr:zfq0\n504 10 6 late one\n' >"$T/bench/01-baseline/threads.end"
python3 "$TOOL" report "$T/bench" --window 2 >"$T/report.txt" 2>&1
printf 'time 100.000 pid 1 presents 1000 dropped 0 reprojected 100 submits 900\nframes 128 scene_gpu_ms 9.50 total_gpu_ms 11.00 compositor_gpu_ms 1.50 interval_ms 13.90 shown_per_frame 1.250\n' >"$T/bench/01-baseline/vrstats.start"
printf 'time 130.000 pid 1 presents 3000 dropped 20 reprojected 600 submits 2400\nframes 128 scene_gpu_ms 12.30 total_gpu_ms 13.80 compositor_gpu_ms 1.50 interval_ms 13.90 shown_per_frame 1.300\n' >"$T/bench/01-baseline/vrstats.end"
python3 "$TOOL" report "$T/bench" --window 2 >"$T/report.txt" 2>&1
check "report: SteamVR reprojected a quarter of the refreshes of the measured part (25%)" test "$(col 'reproj%')" = 25
check "  and dropped 20 of them (none before the measured part)" test "$(col dropped)" = 20
check "  the whole session's share stays in its own column (46%)" test "$(col 'reproj_session%')" = 46
check "  the GPU time of the scene comes from the snapshot at the end (12.3 ms)" test "$(col gpu_scene_ms)" = 12.3
check "  a run without SteamVR snapshots shows a dash for the measured part" test "$(nearly 'reproj%')" = - -a "$(nearly 'reproj_session%')" = 10
printf 'time 130.000 pid 2 presents 3000 dropped 20 reprojected 600 submits 2400\n' >"$T/bench/01-baseline/vrstats.end"
python3 "$TOOL" report "$T/bench" --window 2 >"$T/report.txt" 2>&1
check "  snapshots of two different processes are not subtracted" test "$(col 'reproj%')" = -
check "report: main thread CPU per frame (10.0 ms)" test "$(col thr_main)" = 10.0
check "  the busiest other threads, in order (20.0, 5.0, 1.0)" test "$(col thr_1)" = 20.0 -a "$(col thr_2)" = 5.0 -a "$(col thr_3)" = 1.0
check "  all threads together (37.0)" test "$(col thr_all)" = 37.0
check "  how busy the busiest thread was (80% of a core)" test "$(col 'busiest%')" = 80
check "  a run without snapshots shows a dash" test "$(awk 'NR==1 {for (i=1;i<=NF;i++) if ($i=="thr_main") c=i} /^02-notworn/ {print $c}' "$T/report.txt")" = -
python3 "$TOOL" threads "$T/bench/01-baseline" --window 2 >"$T/threads.txt" 2>&1
check "threads: lists each thread with its name, busiest first" test "$(awk 'NR==2 {print $1, $2, $4}' "$T/threads.txt")" = "501 20.0 80"
check "  says how much of a thread's time was spent in the kernel (5.0 of 20.0)" test "$(awk '$1==501 {print $3}' "$T/threads.txt")" = 5.0
check "  names the main thread" grep -q -E '^500 +10\.0 +0\.0 +40 +openmw_vr +\(main\)$' "$T/threads.txt"
check "  keeps a name with a space in it" grep -q -E '^504 +1\.0 +0\.4 +4 +late one$' "$T/threads.txt"

# --- GPU trace: the Vulkan driver's record of a run (bench.sh, gputrace=1). Five frames, each one submission
# with a tiled scene pass (binning 1 ms, two tiles, a clear inside the first), a small buffer copy, and a
# one-draw pass that takes 1 ms and ends 1.5 ms after the scene pass. The scene passes take 9, 3, 4, 5 and
# 9 ms; the record ends at 9.5 s, so a 2 s window is 5.5 to 7.5 s and holds the three in the middle:
# frames of 4.5, 5.5 and 6.5 ms. A submission without render passes, a second context and a line cut off
# by the game's end must not disturb it.
python3 - "$T/bench/01-baseline/gpu-trace.csv" <<'PY'
import sys
out = ["frame,batch,time_ns,event,"]
def ev(frame, batch, ms, name, params="", ctx=0):
    out.append("%d,%d,%d,%s,%s" % (frame, batch, round((15000000 + ms) * 1e6), name, (params + ", " if params else "") + "ctx=%d" % ctx))
def frame(n, t, scene):
    ev(n, 0, t - 0.3, "start_cmd_buffer", "appName=openmw_vr"); ev(n, 0, t - 0.2, "end_cmd_buffer", "renderpasses=0")
    ev(n, 1, t - 0.1, "start_cmd_buffer", "appName=openmw_vr")
    ev(n, 1, t, "start_render_pass", "maxSamples=1, clearCPP=8, loadCPP=0, storeCPP=8, hasDepth=true, ubwc=y|y, width=1728, height=1728, attachment_count=2, numberOfBins=11, binWidth=576, binHeight=480")
    ev(n, 1, t, "start_binning_ib"); ev(n, 1, t + 1.0, "end_binning_ib")
    ev(n, 1, t + 1.0, "start_draw_ib_gmem"); ev(n, 1, t + 1.5, "end_draw_ib_gmem")
    ev(n, 1, t + 1.0, "start_generic_clear", "format=r8g8b8a8_unorm"); ev(n, 1, t + 1.2, "end_generic_clear")
    ev(n, 1, t + 1.5, "start_draw_ib_gmem"); ev(n, 1, t + scene, "end_draw_ib_gmem")
    ev(n, 1, t + 1.6, "warning_lrz_write_disabled", "reason=Depth write + blending")
    ev(n, 1, t + scene, "end_render_pass", "tiledRender=true, forceRenderModeReason=, drawCount=1000, lrz=true, lrzDisableReason=, lrzWriteDisableReason=Depth write + blending, lrzWriteDisabledAtDraw=600, lrzStatus=DISABLED")
    ev(n, 1, t + scene + 0.1, "start_copy_buffer"); ev(n, 1, t + scene + 0.2, "end_copy_buffer", "size=288, unaligned=true")
    ev(n, 1, t + scene + 0.5, "start_render_pass", "maxSamples=1, clearCPP=0, loadCPP=4, storeCPP=4, hasDepth=false, width=1728, height=1728, attachment_count=1, numberOfBins=5")
    ev(n, 1, t + scene + 0.5, "start_draw_ib_sysmem"); ev(n, 1, t + scene + 1.5, "end_draw_ib_sysmem")
    ev(n, 1, t + scene + 1.5, "end_render_pass", "tiledRender=false, forceRenderModeReason=Too few draws to tune, drawCount=1, lrz=false, lrzDisableReason=, lrzWriteDisableReason=, lrzStatus=DISABLED")
    ev(n, 1, t + scene + 1.6, "end_cmd_buffer", "renderpasses=2")
ev(0, 0, 100, "start_cmd_buffer", "appName=other", ctx=1); ev(0, 0, 101, "end_cmd_buffer", "renderpasses=0", ctx=1)
for n, (t, scene) in enumerate([(500, 9), (6000, 3), (6500, 4), (7000, 5), (9490, 9)]):
    frame(n + 1, t, scene)
out.append("6,1,15009600")
open(sys.argv[1], "w").write("\n".join(out) + "\n\n")
PY
python3 "$TOOL" report "$T/bench" --window 2 >"$T/report.txt" 2>&1
check "report: the GPU time of a frame comes from the driver's trace (median 5.50 ms)" test "$(col gpu_frame_ms)" = 5.50
check "  a run without a trace shows a dash" test "$(nearly gpu_frame_ms)" = -
python3 "$TOOL" gputrace "$T/bench/01-baseline" --window 2 >"$T/gputrace.txt" 2>&1
check "gputrace: runs" test -s "$T/gputrace.txt"
check "  counts the frames of the window and their rate (3 frames, 2 a second)" grep -q -E '3 frames \(2\.0 a second\)' "$T/gputrace.txt"
check "  the frame's median and 95th percentile (5.50 and 6.50 ms)" grep -q -E 'median 5\.50 ms.*95th percentile 6\.50 ms' "$T/gputrace.txt"
gcol() { awk -v want="$2" -v pat="$1" '$1=="share" {for (i=NF;i>=1;i--) if ($i==want) c=i} $0 ~ pat {print $c; exit}' "$T/gputrace.txt"; }
check "  the scene pass: 4.00 ms a frame, one pass, 1000 draws, tiled in 11 tiles" test "$(gcol ' tiled ' ms) $(gcol ' tiled ' passes) $(gcol ' tiled ' draws) $(gcol ' tiled ' tiles)" = "4.00 1.0 1000 11"
check "  its share of the render passes' time (80%)" test "$(gcol ' tiled ' share)" = "80%"
check "  what it holds: binning 1.00, tiles 3.00 with 0.20 of clearing" grep -q -E ' tiled .*draw_ib_gmem 3\.00.*binning_ib 1\.00.*generic_clear 0\.20' "$T/gputrace.txt"
check "  the one-draw pass: 1.00 ms a frame, direct" test "$(gcol ' direct ' ms) $(gcol ' direct ' draws) $(gcol ' direct ' clear/load/store)" = "1.00 1 0/4/4"
check "  what the driver did between the passes (one copy_buffer a frame)" grep -q -E 'copy_buffer 1\.0 \(0\.10 ms\)' "$T/gputrace.txt"
check "  why passes were not tiled" grep -q -E 'Too few draws to tune.* 1\.0' "$T/gputrace.txt"
check "  where the depth culling stopped being written" grep -q -E 'Depth write \+ blending.* 1\.0' "$T/gputrace.txt"
check "  fails for a run without a trace" bash -c '! python3 "$1" gputrace "$2"' _ "$TOOL" "$T/bench/03-nearly"

if [ "$failures" = 0 ]; then echo "benchtool.py: all tests passed"; else echo "benchtool.py: $failures test(s) failed"; cat "$T/report.txt" "$T/snap.txt" "$T/threads.txt" "$T/gputrace.txt" 2>/dev/null; exit 1; fi
