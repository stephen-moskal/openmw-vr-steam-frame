#!/bin/bash
# Run a series of OpenMW-VR configurations one after another while someone sits in the headset, and
# record each: the way to compare settings and builds without playing the same scene by hand ten times.
#
# The game only renders at full rate while the headset is worn, so every run needs it on. Each run starts
# the game through Steam (as the library does), loads the same save, waits for the world and for the
# headset, lets the scene settle, measures, and asks the game to quit. Sit still and look straight ahead;
# nothing has to be pressed. Run it on the headset, from SSH or Konsole.
#
# Usage: bench.sh [--unattended] [--game DIR] [--save FILE] [--warmup SECONDS] [--measure SECONDS] MATRIX
#        bench.sh --restore DIR     put back what the series in DIR (its output folder) saved, after a series
#                                   that did not end cleanly: your settings.cfg, the launcher, SteamVR's settings
#   MATRIX is a text file with one run per line (# starts a comment):
#       label | settings.cfg overrides | environment | SteamVR's settings for the game
#       baseline              |                                         |                     |
#       lighting-shaders      | Shaders/lighting method=shaders          |                     |
#       no-threaded-gl        |                                         | mesa_glthread=false |
#       at-90-hz              |                                         |                     | preferredRefreshRate=90
#     Overrides are 'Section/key=value', several separated by ';'. They are applied to a copy of your
#     settings.cfg for that run only. The environment column takes 'NAME=value' entries separated by
#     spaces; 'game=DIR' among them runs the openmw_vr in DIR for that run (to compare two builds),
#     'console=FILE' runs the console commands in FILE once the save is loaded (coc "Balmora", say, to
#     measure another place; FILE may be given relative to the matrix), 'LD_PRELOAD=' starts the game
#     without the trace-marker library the launcher normally loads, and 'gputrace=1' has Mesa's Vulkan
#     driver write what the GPU did in every render pass to gpu-trace.csv in the run's directory (for
#     'benchtool.py gputrace'; the run's own timings are then not to be compared with others). The
#     fourth column sets SteamVR's own per-game settings (preferredRefreshRate in Hz, resolutionOverride
#     in pixels per eye side), several separated by ';'.
#   --unattended  nobody in the headset: for the length of the series SteamVR is told not to pause when the
#                 headset is not worn, and the game is told to take the head as level and facing forward
#                 (OPENMW_VR_LEVEL_HEAD, see patches/10), so the headset can lie anywhere. Do not move it
#                 during the series. The view is not the one a person had, so compare unattended runs
#                 only with each other.
#   --game DIR    run the openmw_vr in DIR (a build directory, say), not the installed one
#   --save FILE   the save every run loads (default: the newest in $ROOT/fixtures, else your newest save)
#   --warmup S    seconds to let the scene settle before measuring (default 12)
#   --measure S   seconds measured (default 35)
# Output: $ROOT/measurements/bench-<date>_<time>/<nn>-<label>/ with the game log, the engine's per-frame
#   statistics, the CPU time of each thread, SteamVR's frame counters before and after the measured part,
#   its session summary and the settings used; and a table (scripts/benchtool.py report).
# Your settings.cfg and the launcher are put back when the bench ends, however it ends. So are SteamVR's
# settings for the game; one that was not set before is removed again (if the helper for that could not be
# built, it is left at the value SteamVR uses for a game it has no setting for: 72 Hz, 1728 pixels).
# Environment overrides: ROOT (default ~/openmw-vr), LAUNCHER (default $ROOT/OpenMW-VR).
set -uo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
TOOL=$SCRIPT_DIR/benchtool.py
ROOT=${ROOT:-$HOME/openmw-vr}
LAUNCHER=${LAUNCHER:-$ROOT/OpenMW-VR}
CFG=$HOME/.config/openmw/settings.cfg
LOG=$HOME/.config/openmw/openmw.log
VRLOG=$HOME/.local/share/Steam/logs/vrcompositor.txt
VRCMD=${VRCMD:-/opt/steamvr/bin/linuxarm64/vrcmd}
SAVE= WARMUP=12 MEASURE=35 MATRIX= UNATTENDED=0 GAME= RESTORE_FROM=
FOCUS_WAIT=${BENCH_FOCUS_WAIT:-180}   # how long a run waits for the headset to be put on

while [ $# -gt 0 ]; do
    case $1 in
        --unattended) UNATTENDED=1 ;;
        --game) GAME=$2; shift ;;
        --save) SAVE=$2; shift ;;
        --restore) RESTORE_FROM=$2; shift ;;
        --warmup) WARMUP=$2; shift ;;
        --measure) MEASURE=$2; shift ;;
        -h|--help) awk 'NR > 1 && !/^#/ {exit} NR > 1 {sub(/^# ?/, ""); print}' "$0"; exit 0 ;;
        -*) echo "unknown option $1 (see --help)" >&2; exit 2 ;;
        *) MATRIX=$1 ;;
    esac
    shift
done
say() { echo "$(date '+%T') $*"; }
# SteamVR's command-line tool, with a time limit: one that does not answer must not hold the series, or
# the putting-back at its end, for ever.
vr() { timeout "${VRCMD_TIMEOUT:-8}" "$VRCMD" "$@"; }
die() { echo "bench: $*" >&2; exit 1; }
trim() { local s=$*; s=${s#"${s%%[![:space:]]*}"}; printf '%s' "${s%"${s##*[![:space:]]}"}"; }   # no outer blanks

# What a series saves before it changes anything, and how it is put back. SteamVR's settings are read
# back afterwards: when the session itself went down they cannot be set, and then the commands to run
# once it is up again are printed and kept in the series' folder.
put_back() { # put_back <series folder>
    local dir=$1 line key want now undone=
    cp -p "$dir/settings.cfg.yours" "$CFG"
    cp -p "$dir/launcher.yours" "$LAUNCHER"
    while read -r line; do
        key=${line%%=*} want=${line#*=}
        case $key in
            power.*)
                vr --set-settings-bool "$key" "$want" >/dev/null 2>&1
                case "$(vr --settings-bool "$key" 2>/dev/null | tail -n 1):$want" in
                    *=true:1|*=false:0) ;;
                    *) undone="$undone$VRCMD --set-settings-bool $key $want"$'\n' ;;
                esac ;;
            *)
                now=
                if [ "$want" != unset ]; then
                    vr --set-settings-int "$key" "$want" >/dev/null 2>&1
                elif [ -x "$dir/vrstats" ]; then
                    "$dir/vrstats" --remove-setting "${key%.*}" "${key##*.}" 2>/dev/null
                else    # no helper to remove a setting: the value SteamVR uses for a game it has none for
                    want=$(vr_stock "${key##*.}"); vr --set-settings-int "$key" "$want" >/dev/null 2>&1
                fi
                now=$(vr --settings-int "$key" 2>/dev/null | tail -n 1 | sed -n 's/^.*=//p')
                [ "${now:-unset}" = "$want" ] || undone="$undone$VRCMD --set-settings-int $key $want"$'\n' ;;
        esac
    done <"$dir/steamvr.was"
    if [ -n "$undone" ]; then
        printf '%s' "$undone" >"$dir/restore-by-hand.txt"
        echo "bench: SteamVR did not take its settings back. Once it is running, run:" >&2
        sed 's/^/    /' "$dir/restore-by-hand.txt" >&2
    fi
}
vr_stock() { case $1 in preferredRefreshRate) echo 72 ;; resolutionOverride) echo 1728 ;; esac; }
if [ -n "$RESTORE_FROM" ]; then
    [ -f "$RESTORE_FROM/settings.cfg.yours" ] && [ -f "$RESTORE_FROM/launcher.yours" ] && [ -f "$RESTORE_FROM/steamvr.was" ] \
        || die "'$RESTORE_FROM' is not the output folder of a series (no settings.cfg.yours, launcher.yours and steamvr.was in it)"
    pgrep -x openmw_vr >/dev/null && die "the game is running; quit it first"
    put_back "$RESTORE_FROM"
    echo "put back from $RESTORE_FROM: $CFG, $LAUNCHER and SteamVR's settings"
    exit 0
fi

[ -n "$MATRIX" ] && [ -f "$MATRIX" ] || die "give a matrix file (see --help)"
[ -x "$LAUNCHER" ] || die "no launcher at $LAUNCHER (run setup.sh first)"
# A series that was killed, or whose headset lost power, leaves its temporary launcher where yours was.
# Taken for yours it would be saved, and "put back", for ever.
if grep -q "^# Temporary launcher written by bench.sh" "$LAUNCHER"; then
    die "the launcher at $LAUNCHER is the temporary one of a series that did not end cleanly. Put things back first: $0 --restore '$(sed -n "s/^# series: //p" "$LAUNCHER" | head -n 1)'"
fi
[ -f "$CFG" ] || die "no $CFG (start the game once first)"
[ -n "$GAME" ] || GAME=$(sed -n 's/^exec "\(.*\)\/openmw_vr".*/\1/p' "$LAUNCHER")
[ -x "$GAME/openmw_vr" ] || die "no openmw_vr in '$GAME' (give --game, or run setup.sh so the launcher names one)"
if [ -z "$SAVE" ]; then
    SAVE=$(ls -t "$ROOT"/fixtures/*.omwsave "$HOME"/.local/share/openmw/saves/*/*.omwsave 2>/dev/null | head -n 1)
fi
[ -f "$SAVE" ] || die "no save to load (give one with --save)"
pgrep -x openmw_vr >/dev/null && die "the game is running; quit it first"
pgrep -x vrcompositor >/dev/null || die "SteamVR is not running"
# The game is started through Steam ("steam steam://rungameid/..."). With no Steam client running, that
# command starts one of its own, outside the session. On the Frame the session's own Steam (steam.service)
# then finds a Steam already there and exits at once, again and again, and SteamOS's health check takes
# that for a broken installation and resets it. It happened on 2026-12-12, when gamescope crashed in the
# middle of a series and this script went on to the next run. So: nothing is launched unless the session's
# Steam is up, and a series ends at the first run that does not start.
# "Up" is not enough: seconds after such a crash a Steam is up again, and it is another one. The series
# may only use the session it started in: the same Steam, the same SteamVR, the same compositor, known
# by the main processes of their services and by the oldest process of each name.
HAVE_STEAM_UNIT=0; systemctl --user cat steam.service >/dev/null 2>&1 && HAVE_STEAM_UNIT=1
SESSION=
session_now() {
    local unit out=
    for unit in gamescope-session steamvr steam; do
        out="$out $unit=$(systemctl --user show -p MainPID --value "$unit.service" 2>/dev/null)"
    done
    echo "$out client=$(pgrep -o -u "$(id -u)" -x steam) compositor=$(pgrep -o -x vrcompositor)"
}
steam_up() {
    pgrep -u "$(id -u)" -x steam >/dev/null || return 1
    if [ "$HAVE_STEAM_UNIT" = 1 ]; then
        [ "$(systemctl --user is-active steam.service 2>/dev/null)" = active ] || return 1
    fi
    [ -z "$SESSION" ] || [ "$(session_now)" = "$SESSION" ]
}
steam_up || die "Steam is not running (on the Frame: 'systemctl --user status steam.service'); restart the headset"
SESSION=$(session_now)
# An unattended series is for a headset nobody wears. SteamVR says so itself: activity level 3 is standby.
# It leaves standby for about five seconds whenever a game starts or exits, hence the patience.
standby() {
    local i
    for ((i = 0; i < 6; i++)); do
        case $(vr --stats 2>/dev/null) in *'"activity_level" : 3'*) return 0 ;; esac
        sleep 2
    done
    return 1
}
GAMEID=$(python3 "$TOOL" gameid "$(ls "$HOME"/.local/share/Steam/userdata/*/config/shortcuts.vdf | head -n 1)" "$LAUNCHER") \
    || die "Steam has no shortcut for $LAUNCHER"
APPKEY=steam.app.$(python3 -c 'import sys; print(int(sys.argv[1]) >> 32)' "$GAMEID")   # SteamVR's name for the game
# A game that stops with a fatal error leaves a dialog (zenity) waiting for an answer nobody gives. While
# it is there Steam takes the game as running and starts no other run.
close_dialogs() {
    local reaper
    for reaper in $(pgrep -x reaper); do
        grep -a -q "AppId=${APPKEY#steam.app.}" "/proc/$reaper/cmdline" 2>/dev/null && pkill -TERM -P "$reaper" -x zenity
    done
    return 0
}

# SteamVR's settings for the game (the matrix's fourth column). VR_WAS holds, for every key the matrix
# touches, what it was before: the value runs that do not name it get, and what is put back at the end.
# "unset" stands for a key that was not there.
declare -A VR_WAS=()
vr_get() { vr --settings-int "$APPKEY.$1" 2>/dev/null | tail -n 1 | sed -n 's/^.*=//p'; }
vr_set() { # vr_set <key> <value|unset>
    if [ "$2" != unset ]; then vr --set-settings-int "$APPKEY.$1" "$2" >/dev/null 2>&1
    elif [ -n "${VRSTATS:-}" ]; then "$VRSTATS" --remove-setting "$APPKEY" "$1" 2>/dev/null
    else vr --set-settings-int "$APPKEY.$1" "$(vr_stock "$1")" >/dev/null 2>&1; fi
}
while IFS='|' read -r label _ _ vrs; do
    case $(trim "$label") in ''|\#*) continue ;; esac
    for kv in $(echo "${vrs:-}" | tr ';' ' '); do
        key=${kv%%=*}
        [ -n "$(vr_stock "$key")" ] && [[ ${kv#*=} =~ ^[0-9]+$ ]] || die "matrix: '$kv' is not a SteamVR setting this script knows (preferredRefreshRate=<Hz>, resolutionOverride=<pixels>)"
        [ -n "${VR_WAS[$key]:-}" ] && continue
        VR_WAS[$key]=$(vr_get "$key")
        [ -n "${VR_WAS[$key]}" ] || VR_WAS[$key]=unset
    done
done <"$MATRIX"

OUT=$ROOT/measurements/bench-$(date '+%F_%H%M%S')
mkdir -p "$OUT"
cp -p "$CFG" "$OUT/settings.cfg.yours"
cp -p "$LAUNCHER" "$OUT/launcher.yours"
# SteamVR's own frame counters, read before and after the measured part of each run (tools/vrstats.cpp).
# Built here: SteamVR ships the library and the header. Without a compiler the report has only SteamVR's
# summary of the whole session.
VRSTATS=$OUT/vrstats
OPENVR_LIB=/opt/steamvr/bin/linuxarm64
g++ -O2 -I/opt/steamvr/tools/hellovr_vulkan_linux/src/openvr/headers "$SCRIPT_DIR/../tools/vrstats.cpp" \
    -L"$OPENVR_LIB" -lopenvr_api -Wl,-rpath,"$OPENVR_LIB" -o "$VRSTATS" 2>"$OUT/vrstats.build.log" || VRSTATS=
# What SteamVR's settings were, on disk before any of them is changed: 'bench.sh --restore' reads it too.
for key in "${!VR_WAS[@]}"; do echo "$APPKEY.$key=${VR_WAS[$key]}"; done >"$OUT/steamvr.was"
BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
restore() {
    # A second Ctrl-C, or the terminal going away, must not stop the putting-back half-way.
    trap '' INT TERM HUP
    echo "bench: putting your settings, the launcher and SteamVR's settings back (this can take half a minute)..." >&2
    # The game writes its settings when it exits: let it finish before putting yours back, or the
    # overrides of the run that was interrupted end up in your file.
    if pkill -TERM -x openmw_vr 2>/dev/null; then
        local i; for ((i = 0; i < 30; i++)); do pgrep -x openmw_vr >/dev/null || break; sleep 1; done
        pkill -KILL -x openmw_vr 2>/dev/null
    fi
    close_dialogs
    put_back "$OUT"
}
trap restore EXIT
trap 'exit 130' INT TERM HUP

if [ "$UNATTENDED" = 1 ]; then
    standby || die "the headset is not in standby (is somebody wearing it?): no unattended series now"
    # vrcmd prints "<key>=true|false" and takes 1 or 0.
    case $(vr --settings-bool power.pauseCompositorOnStandby 2>/dev/null | tail -n 1) in
        *=false) echo "power.pauseCompositorOnStandby=0" ;;
        *) echo "power.pauseCompositorOnStandby=1" ;;
    esac >>"$OUT/steamvr.was"
    vr --set-settings-bool power.pauseCompositorOnStandby 0 >/dev/null 2>&1
fi
runs=$(grep -c -v -E '^\s*(#|$)' "$MATRIX")
say "bench: $runs runs of about $((WARMUP + MEASURE + 30)) s each, save $(basename "$SAVE"), output $OUT"
{
    echo "bench of $(date '+%F %T'), matrix $MATRIX, save $SAVE, warm-up $WARMUP s, measured $MEASURE s"
    echo "game $GAME; unattended: $UNATTENDED"
    (. /etc/os-release; echo "SteamOS $VERSION_ID build $BUILD_ID")
    cat "$GAME/BUILDINFO.txt" 2>/dev/null | head -n 3
    steamosctl get-performance-profile 2>/dev/null
    echo "CPU max MHz per policy: $(for p in /sys/devices/system/cpu/cpufreq/policy*/scaling_max_freq; do echo $(($(cat "$p") / 1000)); done | tr '\n' ' ')"
} >"$OUT/bench.txt" 2>&1

stopped=   # why the series ended before its last run, if it did
last_state() { grep -a "SessionStateChanged" "$LOG" 2>/dev/null | tail -n 1 | sed 's/.*->XR_SESSION_STATE_//'; }
wait_for() { # wait_for <seconds> <command...>: true as soon as the command is, false after the time or if the game died
    local limit=$1 i; shift
    for ((i = 0; i < limit; i++)); do
        "$@" && return 0
        pgrep -x openmw_vr >/dev/null || return 1
        sleep 1
    done
    return 1
}
in_world() { grep -a -q -E 'Playing "music/(explore|battle)' "$LOG" 2>/dev/null; }
gave_up() { grep -a -q 'Quitting peacefully' "$LOG" 2>/dev/null; }   # the game's last line, error or not
in_world_or_gave_up() { in_world || gave_up; }
focused() { [ "$(last_state)" = FOCUSED ]; }

n=0
while IFS='|' read -r -u 3 label overrides envs vrs; do
    label=$(trim "$label"); overrides=$(trim "${overrides:-}"); envs=$(trim "${envs:-}")
    vrs=$(trim "$(echo "${vrs:-}" | tr ';' ' ')")
    case $label in ''|\#*) continue ;; esac
    n=$((n + 1))
    run=$OUT/$(printf '%02d' "$n")-$label
    mkdir -p "$run"
    cp -p "$OUT/settings.cfg.yours" "$CFG"
    if [ -n "$overrides" ]; then python3 "$TOOL" settings "$CFG" "$overrides" || die "bad overrides for $label"; fi
    cp -p "$CFG" "$run/settings.cfg"
    game=$GAME console= gputrace=
    for e in $envs; do
        case $e in
            game=*) game=${e#game=}; game=${game/#\~/$HOME} ;;
            console=*)
                console=${e#console=}; console=${console/#\~/$HOME}
                [ -f "$console" ] || console=$(cd "$(dirname "$MATRIX")" && pwd)/$console
                [ -f "$console" ] || die "no console file '${e#console=}' (run $label)" ;;
            gputrace=*) gputrace=${e#gputrace=}; [ "$gputrace" = 0 ] && gputrace= ;;
        esac
    done
    [ -x "$game/openmw_vr" ] || die "no openmw_vr in '$game' (run $label)"
    { echo "$game"; head -n 3 "$game/BUILDINFO.txt" 2>/dev/null; } >"$run/game.txt"
    {
        echo '#!/bin/bash'
        echo "# Temporary launcher written by bench.sh; the original is restored when the bench ends."
        echo "# series: $OUT"
        # Without its bench (killed, or the headset lost power) this must not start a measuring run for
        # whoever opens the game from the library: it starts the game with your launcher.
        echo "[ \"\$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)\" = '$BOOT' ] && kill -0 $$ 2>/dev/null || exec '$OUT/launcher.yours' \"\$@\""
        echo 'export OPENMW_DISABLE_CRASH_CATCHER=1'
        echo "export OPENMW_OSG_STATS_FILE='$run/frames.osgstats' OPENMW_OSG_STATS_LIST=times"
        [ "$UNATTENDED" = 1 ] && echo 'export OPENMW_VR_LEVEL_HEAD=1'
        # As the real launcher does (setup.sh); a run with 'LD_PRELOAD=' in its environment column goes without.
        [ -f "$game/lib/no_trace_marker.so" ] && echo "export LD_PRELOAD='$game/lib/no_trace_marker.so'\${LD_PRELOAD:+:\$LD_PRELOAD}"
        # As the real launcher does: the graphics driver measures which way of drawing a pass is faster. A
        # run with TU_AUTOTUNE_ALGO=bandwidth in its environment column gets the driver's own default.
        echo 'export TU_AUTOTUNE_ALGO=profiled'
        [ -n "$gputrace" ] && echo "export MESA_GPU_TRACES=print_csv MESA_GPU_TRACEFILE='$run/gpu-trace.csv'"
        for e in $envs; do case $e in game=*|console=*|gputrace=*) ;; *) echo "export $e" ;; esac; done
        echo "exec '$game/openmw_vr' --load-savegame '$SAVE'${console:+ --script-run '$console'}"
    } >"$LAUNCHER"
    cp "$LAUNCHER" "$run/launcher.txt"
    : >"$LOG"   # so that nothing from the previous run is read as this one's
    for key in "${!VR_WAS[@]}"; do
        value=${VR_WAS[$key]}
        for kv in $vrs; do [ "${kv%%=*}" = "$key" ] && value=${kv#*=}; done
        vr_set "$key" "$value"
        echo "$key=$(vr_get "$key")"   # empty: not set
    done >"$run/steamvr-settings.txt"

    say "run $n/$runs: $label${overrides:+  [$overrides]}${envs:+  [$envs]}${vrs:+  [SteamVR: $vrs]}"
    # The check on Steam comes last, with nothing between it and the launch.
    if [ "$UNATTENDED" = 1 ] && ! standby; then
        stopped="the headset left standby (somebody put it on?)"
    elif ! steam_up; then
        stopped="Steam is not running, or the session is not the one this series started in"
    fi
    if [ -n "$stopped" ]; then
        echo "not run: $stopped" >"$run/result.txt"
        say "  not run: $stopped. The series stops here."
        break
    fi
    (DISPLAY=${DISPLAY:-:0} steam "steam://rungameid/$GAMEID" </dev/null >/dev/null 2>&1 &)
    result=ok
    for ((i = 0; i < 60; i++)); do pgrep -x openmw_vr >/dev/null && break; sleep 1; done
    if ! pgrep -x openmw_vr >/dev/null; then
        result="did not start"
    elif ! wait_for 240 in_world_or_gave_up; then
        result="never reached the world"
    elif ! in_world; then
        result="stopped before the world appeared (a start-up error)"
    else
        if ! focused; then
            # Ten seconds after a game exits SteamVR shows its dashboard, and a game started after that
            # stays behind it (visible, not focused) until the dashboard goes.
            vr --hidedashboard >/dev/null 2>&1
            wait_for 6 focused
        fi
        if ! focused; then
            if [ "$UNATTENDED" = 1 ]; then say "  waiting for the session to get focus..."
            else say "  waiting for the headset (put it on and look straight ahead)..."; fi
            wait_for "$FOCUS_WAIT" focused || result="headset not worn"
        fi
        if [ "$result" = ok ]; then
            changes=$(grep -a -c "SessionStateChanged" "$LOG")
            wait_for "$WARMUP" false   # false: just wait, but stop early if the game dies
            # The CPU time each thread has used, before and after the measured part: what a frame costs,
            # whatever rate SteamVR holds the game at.
            python3 "$TOOL" snapshot "$(pgrep -x openmw_vr | head -n 1)" >"$run/threads.start" 2>/dev/null
            [ -n "$VRSTATS" ] && "$VRSTATS" >"$run/vrstats.start" 2>/dev/null
            wait_for "$MEASURE" false
            python3 "$TOOL" snapshot "$(pgrep -x openmw_vr | head -n 1)" >"$run/threads.end" 2>/dev/null
            [ -n "$VRSTATS" ] && "$VRSTATS" >"$run/vrstats.end" 2>/dev/null
            pgrep -x openmw_vr >/dev/null || result="the game ended by itself"
            [ "$(grep -a -c "SessionStateChanged" "$LOG")" = "$changes" ] || result="headset came off during the run"
        fi
    fi
    pid=$(pgrep -x openmw_vr | head -n 1)
    pkill -TERM -x openmw_vr 2>/dev/null
    for ((i = 0; i < 30; i++)); do pgrep -x openmw_vr >/dev/null || break; sleep 1; done
    pgrep -x openmw_vr >/dev/null && { pkill -KILL -x openmw_vr; result="$result; had to be killed"; }
    close_dialogs
    sleep 2
    cp -p "$LOG" "$run/openmw.log" 2>/dev/null
    # SteamVR's summary for this process: from its "disconnected" line to "Total dropped frames".
    awk -v pid="$pid" '$0 ~ "Process openmw_vr \\(" pid "\\) disconnected" {block=""; on=1}
         on {block=block $0 "\n"}
         on && /Total dropped frames/ {on=0}
         END {printf "%s", block}' "$VRLOG" 2>/dev/null | sed 's/^.* - //' >"$run/steamvr.txt"
    echo "$result" >"$run/result.txt"
    say "  $result; $(grep -E '^Game Info' "$run/steamvr.txt" | sed 's/^Game Info\.*//' || true)"
    if [ "$result" = "did not start" ]; then
        stopped="a run did not start"
        say "  The series stops here: a game that does not start means Steam or the session is in trouble."
        break
    fi
    sleep 6   # let Steam and SteamVR settle before the next launch
done 3<"$MATRIX"

restore
trap - EXIT
if [ -n "$stopped" ]; then say "bench stopped early ($stopped): $OUT"; else say "bench finished: $OUT"; fi
python3 "$TOOL" report "$OUT" --window "$MEASURE" | tee "$OUT/report.txt"
grep -L -x ok "$OUT"/*/result.txt 2>/dev/null | while read -r f; do echo "note: $(basename "$(dirname "$f")"): $(cat "$f")"; done
for key in "${!VR_WAS[@]}"; do
    if [ "${VR_WAS[$key]}" = unset ] && [ -z "$VRSTATS" ]; then
        echo "note: SteamVR's $key for the game was not set; it is left at $(vr_stock "$key")."
    fi
done
[ -z "$stopped" ] || exit 3      # the series ended before its last run
exit 0
