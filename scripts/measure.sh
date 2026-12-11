#!/bin/bash
# Record one play session's performance, on the headset, right after quitting OpenMW-VR.
# SteamVR writes a summary of each app session to the journal when the app exits (frames presented and
# reprojected, average CPU and GPU time per frame). This script files that summary together with what
# it was measured under: build, settings, resolution, refresh rate, clock limits, temperatures.
#   output: $ROOT/measurements/<date>_<time>[_<label>].txt   (ROOT defaults to ~/openmw-vr)
#
# Usage: measure.sh [LABEL]      e.g.  measure.sh bench-default-clocks
# For per-frame engine timings as well, start the game with OPENMW_OSG_STATS_FILE=<file> set; this
# script notes the newest such file it finds under $ROOT/measurements/.
# The route to walk so that sessions are comparable is in docs/BENCH.md.
set -uo pipefail

ROOT=${ROOT:-$HOME/openmw-vr}
LABEL=${1:-}
OUT_DIR=$ROOT/measurements
mkdir -p "$OUT_DIR"
OUT=$OUT_DIR/$(date '+%F_%H%M%S')${LABEL:+_$LABEL}.txt
LOG=$HOME/.config/openmw/openmw.log

section() { echo; echo "== $*"; }
{
    echo "OpenMW-VR session record, $(date '+%F %T %Z')${LABEL:+, label: $LABEL}"

    section "System"
    (. /etc/os-release; echo "SteamOS $VERSION_ID, build $BUILD_ID, variant ${VARIANT_ID:-?}")
    echo "kernel $(uname -r)"
    pacman -Q deckard-mesa-linux-aarch64 2>/dev/null
    echo "SteamVR $(cat /opt/steamvr/bin/version.txt 2>/dev/null || echo '?')"

    section "Build"
    for d in "$ROOT/build" "$ROOT"; do
        if [ -f "$d/BUILDINFO.txt" ]; then cat "$d/BUILDINFO.txt"; break; fi
    done
    if [ -d "$ROOT/src/.git" ]; then
        echo "source: $(git -C "$ROOT/src" describe --tags --always 2>/dev/null), files changed by patches: $(git -C "$ROOT/src" status --short | wc -l)"
    fi

    section "SteamVR session summary (newest openmw_vr session)"
    # The compositor's block runs from "Process openmw_vr (pid) disconnected" to "Total dropped frames";
    # its "Game Info" line has the average CPU and GPU time per frame. SteamVR writes it to its own log
    # file; on some sessions it also reaches the journal, which is the fallback. Keep the last block.
    last_block() {
        awk '/Process openmw_vr .* disconnected/ {block=""; on=1}
             on {block=block $0 "\n"}
             on && /Total dropped frames/ {on=0}
             END {printf "%s", block}' | sed 's/^.* - //'
    }
    summary=$(cat "$HOME/.local/share/Steam/logs/vrcompositor.txt" 2>/dev/null | last_block)
    [ -n "$summary" ] || summary=$(journalctl --user -b --no-pager 2>/dev/null | last_block)
    echo "${summary:-none found}"
    # Share of displayed frames that SteamVR had to make up, and the rate the game itself delivered.
    echo "$summary" | awk '/^Total\./ {p=$2; r=$6} /^Timed out/ {} END {if (p > 0) printf "reprojected: %.1f%% of %d presented frames\n", 100 * r / p, p}'

    section "Display mode (newest lines)"
    grep -h -E "Selected display mode|HMD driver recommended" "$HOME/.local/share/Steam/logs/vrcompositor.txt" 2>/dev/null \
        | tail -n 2 | sed 's/^.* - //'
    journalctl --user -b --no-pager 2>/dev/null | grep "set display refresh rate" | tail -n 3 \
        | sed 's/^\(.\{15\}\).*CGamescopeController: /\1 /'

    section "What the game asked for and got (openmw.log)"
    if [ -f "$LOG" ]; then
        grep -a -E "Recommended x=|Creating swapchain with dimensions|Interaction profile changed|Multiview|OpenGL Version|OpenGL Renderer" "$LOG" \
            | sed 's/^\[[^]]*\] //' | awk '!seen[$0]++' | head -n 20
        echo "OpenXR errors logged: $(grep -a -c 'OpenXR\[Error' "$LOG")"
    else
        echo "no $LOG"
    fi

    section "Power"
    steamosctl get-performance-profile 2>/dev/null
    steamosctl get-cpu-boost-state 2>/dev/null
    steamosctl get-gpu-performance-level 2>/dev/null
    echo "CPU max MHz per policy: $(for p in /sys/devices/system/cpu/cpufreq/policy*/scaling_max_freq; do echo $(($(cat "$p") / 1000)); done | tr '\n' ' ')"
    for g in /sys/class/devfreq/*gpu*; do
        [ -e "$g/max_freq" ] && echo "GPU max MHz: $(($(cat "$g/max_freq") / 1000000)), now: $(($(cat "$g/cur_freq") / 1000000))"
    done

    section "Temperature"
    echo "hottest zone: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -n 1 | awk '{printf "%.1f C", $1 / 1000}')"
    throttling=$(for c in /sys/class/thermal/cooling_device*; do
        s=$(cat "$c/cur_state" 2>/dev/null || echo 0)
        [ "$s" != 0 ] && echo "$(cat "$c/type")=$s"
    done | tr '\n' ' ')
    echo "cooling devices active: ${throttling:-none}"

    section "settings.cfg"
    grep -v -E '^\s*(#|$)' "$HOME/.config/openmw/settings.cfg" 2>/dev/null

    stats=$(ls -t "$OUT_DIR"/*.osgstats 2>/dev/null | head -n 1)
    if [ -n "$stats" ]; then
        section "Engine per-frame timings"
        echo "$stats ($(wc -l <"$stats") lines)"
    fi
} >"$OUT" 2>&1

echo "wrote $OUT"
grep -E "^(Total\.|Game Info|reprojected:)" "$OUT"
