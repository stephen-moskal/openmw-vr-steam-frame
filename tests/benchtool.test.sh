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

# --- report: one run: 100 slow frames while the scene settles (50 ms), 100 frames at 25 ms, then 3 frames
# of quitting at 500 ms. Only the 25 ms frames are inside the window.
mkdir -p "$T/bench/01-baseline" "$T/bench/02-notworn"
python3 - "$T/bench/01-baseline/frames.osgstats" <<'PY'
import sys
out, t = [], 10.0
for n in range(203):
    d = 0.05 if n < 100 else (0.025 if n < 200 else 0.5)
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
python3 "$TOOL" report "$T/bench" --window 2 >"$T/report.txt" 2>&1
check "report: runs" test -s "$T/report.txt"
row=$(grep '^01-baseline' "$T/report.txt")
col() { awk -v want="$1" 'NR==1 {for (i=1;i<=NF;i++) if ($i==want) c=i} /^01-baseline/ {print $c}' "$T/report.txt"; }
check "  fps is the median of the window, not of the warm-up or the quit (40.0)" test "$(col fps)" = 40.0
check "  frame time 25.0 ms" test "$(col frame_ms)" = 25.0
check "  SteamVR's averages are carried over" test "$(col cpu_ms)" = 17.0 -a "$(col gpu_ms)" = 22.9
check "  reprojected share 46%" test "$(col 'reproj%')" = 46
check "  the engine's GPU timer is its own column (18.0)" test "$(col gpu_engine_ms)" = 18.0
check "  cull and draw from the camera block" test "$(col cull_ms)" = 3.0 -a "$(col draw_ms)" = 10.0
check "  resolution and focus" test "$(col eye)" = 1728x1728 -a "$(col focused)" = yes
check "  a run without focus is flagged" grep -q '^02-notworn *NO' "$T/report.txt"

if [ "$failures" = 0 ]; then echo "benchtool.py: all tests passed"; else echo "benchtool.py: $failures test(s) failed"; cat "$T/report.txt"; exit 1; fi
