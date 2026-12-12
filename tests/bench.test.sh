#!/bin/bash
# Tests the guards of scripts/bench.sh against stand-ins: a made-up home directory, and stand-ins on the
# PATH for steam, pgrep, pkill, systemctl, SteamVR's vrcmd and the compiler. Nothing real is started,
# stopped or changed, with or without a headset. bench.sh needs bash 4 (it runs on the headset); where the
# shell is older, as on macOS, this test skips. Usage: tests/bench.test.sh
set -uo pipefail
REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
BENCH=${BENCH:-$REPO_DIR/scripts/bench.sh}
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then echo "skip  the bench tests need bash 4 or newer (bench.sh does)"; exit 0; fi
command -v timeout >/dev/null || { echo "skip  the bench tests need the timeout command"; exit 0; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
failures=0
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok    $what"; else echo "FAIL  $what"; failures=$((failures + 1)); fi; }

# --- the stand-ins. $S holds the state of the made-up machine: which processes exist, what SteamVR's
# settings are, how often something was asked, and every call of the steam command.
mkdir -p "$T/bin"
cat >"$T/bin/pgrep" <<'STUB'
#!/bin/bash
# pgrep [-o] [-u UID] -x NAME: the process exists while $S/proc-NAME does, and that file holds its pids.
name=${*: -1}
[ -e "$S/proc-$name" ] || exit 1
cat "$S/proc-$name"
STUB
cat >"$T/bin/pkill" <<'STUB'
#!/bin/bash
echo "pkill $*" >>"$S/pkill.calls"; exit 1
STUB
cat >"$T/bin/systemctl" <<'STUB'
#!/bin/bash
# --user cat UNIT | is-active UNIT | show -p MainPID --value UNIT. The Steam unit's main process changes
# after the number of questions in $S/steam-pid-changes-after, if that file is there: a session that restarted.
case "$*" in
    *" cat steam.service") exit 0 ;;
    *" is-active steam.service") cat "$S/steam-unit-state" ;;
    *" show -p MainPID --value steam.service")
        n=$(($(cat "$S/steam-pid.asked" 2>/dev/null || echo 0) + 1)); echo "$n" >"$S/steam-pid.asked"
        if [ -e "$S/steam-pid-changes-after" ] && [ "$n" -gt "$(cat "$S/steam-pid-changes-after")" ]; then echo 999; else echo 100; fi ;;
    *" show -p MainPID --value "*) echo 50 ;;
    *) exit 1 ;;
esac
STUB
cat >"$T/bin/steam" <<'STUB'
#!/bin/bash
echo "steam $*" >>"$S/steam.calls"
STUB
cat >"$T/bin/vrcmd" <<'STUB'
#!/bin/bash
# SteamVR's tool. Settings live in $S/vr.<key>. --stats says standby (activity level 3) for the first
# $S/standby-answers questions, if that file is there, and "worn" (level 1) after them.
case $1 in
    --stats)
        n=$(($(cat "$S/stats.asked" 2>/dev/null || echo 0) + 1)); echo "$n" >"$S/stats.asked"
        if [ -e "$S/standby-answers" ] && [ "$n" -gt "$(cat "$S/standby-answers")" ]; then echo '"activity_level" : 1'; else echo '"activity_level" : 3'; fi ;;
    --settings-bool|--settings-int) [ -e "$S/vr.$2" ] && echo "$2=$(cat "$S/vr.$2")" ;;
    --set-settings-bool) case $3 in 1) echo true ;; *) echo false ;; esac >"$S/vr.$2" ;;
    --set-settings-int) echo "$3" >"$S/vr.$2" ;;
esac
exit 0
STUB
printf '#!/bin/bash\nexit 0\n' >"$T/bin/sleep"
printf '#!/bin/bash\nexit 1\n' >"$T/bin/g++"            # no compiler: bench.sh goes without its counter tool
printf '#!/bin/bash\necho "Performance Profile: Performance"\n' >"$T/bin/steamosctl"
chmod +x "$T"/bin/*

# --- a made-up home: a game, its launcher, the player's settings, a save, Steam's shortcut for the launcher.
new_machine() { # new_machine <name>: prints its home directory; $S is <home>/state
    local h=$T/$1
    mkdir -p "$h/state" "$h/openmw-vr/game" "$h/.config/openmw" "$h/.local/share/Steam/userdata/1/config" "$h/.local/share/Steam/logs"
    printf '#!/bin/bash\nexit 0\n' >"$h/openmw-vr/game/openmw_vr"; chmod +x "$h/openmw-vr/game/openmw_vr"
    printf '#!/bin/bash\n# the player'"'"'s launcher\nexec "%s/openmw-vr/game/openmw_vr" "$@"\n' "$h" >"$h/openmw-vr/OpenMW-VR"; chmod +x "$h/openmw-vr/OpenMW-VR"
    printf '[GUI]\nfont size = 18\n\n[VR]\nmirror texture = false\n' >"$h/.config/openmw/settings.cfg"
    : >"$h/save.omwsave"
    python3 - "$h/.local/share/Steam/userdata/1/config/shortcuts.vdf" "$h/openmw-vr/OpenMW-VR" <<'PY'
import struct, sys
exe = ('"%s"' % sys.argv[2]).encode()
open(sys.argv[1], "wb").write(b"\x00shortcuts\x00" + b"\x000\x00" + b"\x02appid\x00" + struct.pack("<I", 4242) +
    b"\x01AppName\x00OpenMW-VR\x00" + b"\x01Exe\x00" + exe + b"\x00" + b"\x08" + b"\x08\x08")
PY
    # The session as a healthy one looks: Steam and SteamVR running, the headset in standby, SteamVR
    # pausing in standby as it does by default.
    echo 300 >"$h/state/proc-steam"; echo 400 >"$h/state/proc-vrcompositor"; echo active >"$h/state/steam-unit-state"
    echo true >"$h/state/vr.power.pauseCompositorOnStandby"
    printf 'first  | Camera/viewing distance=5000 | | preferredRefreshRate=90\nsecond | | |\n' >"$h/two-runs.matrix"
    cp -p "$h/openmw-vr/OpenMW-VR" "$h/launcher.before"; cp -p "$h/.config/openmw/settings.cfg" "$h/settings.before"
    echo "$h"
}
bench() { # bench <home> <bench.sh arguments...>: runs it on the made-up machine; output in <home>/out.txt
    local h=$1; shift
    HOME=$h S=$h/state PATH=$T/bin:$PATH VRCMD=$T/bin/vrcmd bash "$BENCH" --save "$h/save.omwsave" --warmup 1 --measure 1 "$@" >"$h/out.txt" 2>&1
}
fails() { ! "$@"; }     # in this shell, where bench is a function
untouched() { cmp -s "$1/openmw-vr/OpenMW-VR" "$1/launcher.before" && cmp -s "$1/.config/openmw/settings.cfg" "$1/settings.before"; }
steam_calls() { if [ -e "$1/state/steam.calls" ]; then wc -l <"$1/state/steam.calls" | tr -d ' '; else echo 0; fi; }

# --- no Steam: nothing may be launched, because the steam command would then start a Steam of its own
h=$(new_machine nosteam); rm "$h/state/proc-steam"
check "without Steam the bench refuses to start" fails bench "$h" "$h/two-runs.matrix"
check "  says why" grep -q -i "Steam is not running" "$h/out.txt"
check "  the steam command was never run" test "$(steam_calls "$h")" = 0
check "  launcher and settings are untouched" untouched "$h"

# --- Steam's service failed (it exists, but is not active): the same
h=$(new_machine failedunit); echo failed >"$h/state/steam-unit-state"
check "with Steam's service failed the bench refuses to start" fails bench "$h" "$h/two-runs.matrix"
check "  the steam command was never run" test "$(steam_calls "$h")" = 0

# --- a run that does not start ends the series: the first run is launched, the game never appears
h=$(new_machine didnotstart)
check "a game that does not start: the bench ends with an error status" fails bench "$h" "$h/two-runs.matrix"
check "  the first run was launched, the second was not" test "$(steam_calls "$h")" = 1
check "  the result is on record" grep -q "did not start" "$h"/openmw-vr/measurements/bench-*/01-first/result.txt
check "  the series says it stopped early" grep -q "stopped early" "$h/out.txt"
check "  launcher and settings are put back" untouched "$h"
check "  SteamVR pauses in standby again" test "$(cat "$h/state/vr.power.pauseCompositorOnStandby")" = true

# --- the session is not the one the series started in: Steam is "up", but it is another Steam. That is
# what a session looks like seconds after gamescope crashed and brought everything back.
h=$(new_machine restarted); echo 1 >"$h/state/steam-pid-changes-after"
check "a session that restarted since the start: the bench ends with an error status" fails bench "$h" "$h/two-runs.matrix"
check "  nothing was launched" test "$(steam_calls "$h")" = 0
check "  the run is on record as not run" grep -q "^not run" "$h"/openmw-vr/measurements/bench-*/01-first/result.txt
check "  launcher and settings are put back" untouched "$h"

# --- unattended, and somebody puts the headset on after the series has begun
h=$(new_machine worn); echo 1 >"$h/state/standby-answers"
check "unattended and the headset leaves standby: the bench ends with an error status" fails bench "$h" --unattended "$h/two-runs.matrix"
check "  nothing was launched" test "$(steam_calls "$h")" = 0
check "  it says the headset left standby" grep -q -i "left standby" "$h/out.txt"
check "  launcher and settings are put back" untouched "$h"
check "  SteamVR pauses in standby again" test "$(cat "$h/state/vr.power.pauseCompositorOnStandby")" = true

# --- unattended, the headset worn from the start
h=$(new_machine wornatstart); echo 0 >"$h/state/standby-answers"
check "unattended with the headset worn: the bench refuses to start" fails bench "$h" --unattended "$h/two-runs.matrix"
check "  nothing was launched" test "$(steam_calls "$h")" = 0
check "  SteamVR's settings were not touched" test "$(cat "$h/state/vr.power.pauseCompositorOnStandby")" = true

# --- the launcher a series writes must be harmless without its bench: started when the bench is gone (it
# was killed, the headset lost power), it runs the player's own launcher. Here a series that "did not
# start" has ended; its temporary launcher is rebuilt from what it left and started.
h=$(new_machine orphan)
bench "$h" "$h/two-runs.matrix"
out=$(ls -d "$h"/openmw-vr/measurements/bench-*)
check "a series keeps the launcher it wrote for a run" test -s "$out/01-first/launcher.txt"
printf '#!/bin/bash\necho "the player'"'"'s launcher ran: $*"\n' >"$out/launcher.yours"; chmod +x "$out/launcher.yours"
check "  started without its bench, that launcher runs the player's own" test "$(bash "$out/01-first/launcher.txt" --an-argument 2>/dev/null)" = "the player's launcher ran: --an-argument"

# --- a temporary launcher left in place by a series that died: the next series must not take it for the
# player's, and --restore puts things back from that series' folder.
h=$(new_machine leftover)
bench "$h" --unattended "$h/two-runs.matrix"     # unattended: the series also changed SteamVR's standby setting
out=$(ls -d "$h"/openmw-vr/measurements/bench-*)
cp "$out/01-first/launcher.txt" "$h/openmw-vr/OpenMW-VR"; echo "viewing distance = 5000" >>"$h/.config/openmw/settings.cfg"
echo false >"$h/state/vr.power.pauseCompositorOnStandby"; rm -f "$h/state/steam.calls"
check "a bench finding another bench's temporary launcher refuses to start" fails bench "$h" "$h/two-runs.matrix"
check "  and says how to put things back" grep -q -e "--restore" "$h/out.txt"
check "  nothing was launched" test "$(steam_calls "$h")" = 0
check "bench.sh --restore puts back what that series saved" bench "$h" --restore "$out"
check "  launcher and settings are the player's again" untouched "$h"
check "  SteamVR pauses in standby again" test "$(cat "$h/state/vr.power.pauseCompositorOnStandby")" = true

if [ "$failures" = 0 ]; then echo "bench.sh: all tests passed"; exit 0; fi
echo "bench.sh: $failures test(s) failed"
for f in "$T"/*/out.txt; do echo "--- $(basename "$(dirname "$f")"): what bench.sh said"; tail -n 12 "$f"; done
exit 1
