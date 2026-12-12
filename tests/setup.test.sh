#!/bin/bash
# Tests scripts/setup.sh against a throwaway home directory with a fake Steam library, a fake Morrowind
# and stand-ins for the tools it calls. Needs no headset. Usage: tests/setup.test.sh
set -uo pipefail
REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
SETUP=${SETUP:-$REPO_DIR/scripts/setup.sh}   # SETUP=<file> tests another copy
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
failures=0
check() { # check <description> <command...>
    local what=$1; shift
    if "$@" >/dev/null 2>&1; then echo "ok    $what"; else echo "FAIL  $what"; failures=$((failures + 1)); fi
}

# Stand-ins: ldd reports nothing missing unless told to, steamos-add-to-steam records its argument,
# the importer appends a marker line to the config it is given.
mkdir -p "$T/bin" "$T/game"
cat >"$T/bin/ldd" <<'S'
#!/bin/bash
if [ -n "${FAKE_MISSING_LIB:-}" ]; then echo "	$FAKE_MISSING_LIB => not found"; fi
echo "	libc.so.6 => /usr/lib/libc.so.6 (0x0)"
S
cat >"$T/bin/steamos-add-to-steam" <<'S'
#!/bin/bash
echo "$1" >>"$HOME/added-to-steam"
S
# Steam is running on the made-up machine unless FAKE_NO_STEAM is set.
cat >"$T/bin/pgrep" <<'S'
#!/bin/bash
case "$*" in *"-x steam") [ -z "${FAKE_NO_STEAM:-}" ] ;; *) exit 1 ;; esac
S
cat >"$T/game/openmw-iniimporter" <<'S'
#!/bin/bash
while [ $# -gt 0 ]; do case $1 in -c) cfg=$2; shift ;; esac; shift; done
echo "fallback=imported" >>"$cfg"
S
printf '#!/bin/bash\n' >"$T/game/openmw_vr"
chmod +x "$T"/bin/* "$T"/game/*

new_home() { # new_home <name> <library that holds Morrowind: main|second|none> <expansions...>
    local home=$T/$1 where=$2; shift 2
    local steam=$home/.local/share/Steam second=$home/sdcard/SteamLibrary lib
    mkdir -p "$steam/steamapps" "$second/steamapps"
    printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' \
        "$steam" "$second" >"$steam/steamapps/libraryfolders.vdf"
    case $where in main) lib=$steam ;; second) lib=$second ;; *) lib= ;; esac
    if [ -n "$lib" ]; then
        mkdir -p "$lib/steamapps/common/Morrowind/Data Files"
        touch "$lib/steamapps/common/Morrowind/Morrowind.ini" "$lib/steamapps/common/Morrowind/Data Files/Morrowind.esm"
        for esm in "$@"; do touch "$lib/steamapps/common/Morrowind/Data Files/$esm"; done
    fi
    echo "$home"
}
run() { # run <home> <setup args...>
    local home=$1; shift
    HOME=$home PATH=$T/bin:$PATH bash "$SETUP" "$@"
}

h=$(new_home second second Tribunal.esm Bloodmoon.esm)
check "finds Morrowind in a second Steam library" run "$h" "$T/game"
check "  config points at that library" grep -q -F "data=\"$h/sdcard/SteamLibrary/steamapps/common/Morrowind/Data Files\"" "$h/.config/openmw/openmw.cfg"
check "  load order is Morrowind, Tribunal, Bloodmoon" test "$(grep '^content=' "$h/.config/openmw/openmw.cfg" | tr '\n' ' ')" = "content=Morrowind.esm content=Tribunal.esm content=Bloodmoon.esm "
check "  the importer ran on the config" grep -q "fallback=imported" "$h/.config/openmw/openmw.cfg"
check "  settings.cfg was written" grep -q "font size = 18" "$h/.config/openmw/settings.cfg"
check "  the launcher runs the game and is executable" test -x "$h/openmw-vr/OpenMW-VR" -a -n "$(grep -F "$T/game/openmw_vr" "$h/openmw-vr/OpenMW-VR")"
check "  added to Steam once" test "$(wc -l <"$h/added-to-steam" | tr -d ' ')" = 1
echo "edited by the player" >>"$h/.config/openmw/settings.cfg"
check "a second run succeeds" run "$h" "$T/game"
check "  and keeps the player's settings.cfg" grep -q "edited by the player" "$h/.config/openmw/settings.cfg"

h=$(new_home base main)
check "installs with no expansions" run "$h" "$T/game"
check "  and lists only Morrowind.esm" test "$(grep -c '^content=' "$h/.config/openmw/openmw.cfg")" = 1

h=$(new_home tribunal main Tribunal.esm)
check "installs with Tribunal only" run "$h" "$T/game"
check "  and lists Morrowind and Tribunal" test "$(grep '^content=' "$h/.config/openmw/openmw.cfg" | tr '\n' ' ')" = "content=Morrowind.esm content=Tribunal.esm "

h=$(new_home none none)
check "fails when Morrowind is nowhere" bash -c '! "$@"' _ run "$h" "$T/game"
check "  and writes no config" test ! -e "$h/.config/openmw/openmw.cfg"
mkdir -p "$T/elsewhere/Data Files"; touch "$T/elsewhere/Data Files/Morrowind.esm" "$T/elsewhere/morrowind.ini"
check "--morrowind-dir takes a folder outside Steam" run "$h" --morrowind-dir "$T/elsewhere" "$T/game"
check "  config points at it" grep -q -F "data=\"$T/elsewhere/Data Files\"" "$h/.config/openmw/openmw.cfg"

h=$(new_home missinglib main)
check "fails when a library does not resolve" bash -c '! FAKE_MISSING_LIB=libavcodec.so.61 "$@"' _ run "$h" "$T/game"
check "  and writes no launcher" test ! -e "$h/openmw-vr/OpenMW-VR"

h=$(new_home uninstall main)
run "$h" "$T/game" >/dev/null 2>&1
mkdir -p "$h/.local/share/openmw/saves"; touch "$h/.local/share/openmw/saves/a.omwsave"
check "--uninstall succeeds" run "$h" --uninstall
check "  removes the launcher" test ! -e "$h/openmw-vr/OpenMW-VR"
check "  keeps saves and settings" test -e "$h/.local/share/openmw/saves/a.omwsave" -a -e "$h/.config/openmw/settings.cfg"

check "an unknown option is refused" bash -c '! "$@"' _ run "$h" --frobnicate

# --- the launcher and the trace-marker library (shim/no_trace_marker.c). A release that has the library
# gets it loaded ahead of whatever Steam preloads; one that does not is started as before.
cp -a "$T/game" "$T/game-shim"; mkdir -p "$T/game-shim/lib"; : >"$T/game-shim/lib/no_trace_marker.so"
printf '#!/bin/bash\necho "preload=${LD_PRELOAD:-} args=$*"\n' >"$T/game-shim/openmw_vr"
printf '#!/bin/bash\necho "preload=${LD_PRELOAD:-} args=$*"\n' >"$T/game/openmw_vr"
h=$(new_home shim main)
check "a release with the trace-marker library sets up" run "$h" "$T/game-shim"
check "  its launcher loads the library into the game" test "$("$h/openmw-vr/OpenMW-VR" 2>/dev/null)" = "preload=$T/game-shim/lib/no_trace_marker.so args="
check "  ahead of what was already preloaded, which is kept" test "$(LD_PRELOAD=/steam/overlay.so "$h/openmw-vr/OpenMW-VR" 2>/dev/null)" = "preload=$T/game-shim/lib/no_trace_marker.so:/steam/overlay.so args="
check "  and still passes its arguments on" test "$("$h/openmw-vr/OpenMW-VR" --load-savegame "a save" 2>/dev/null)" = "preload=$T/game-shim/lib/no_trace_marker.so args=--load-savegame a save"
h=$(new_home noshim main)
check "a release without the library sets up" run "$h" "$T/game"
check "  and its launcher preloads nothing" test "$("$h/openmw-vr/OpenMW-VR" 2>/dev/null)" = "preload= args="

# --- the launcher and SteamVR's refresh rate for the game. SteamVR runs a game it has no setting for at
# 72 Hz, and by default the launcher leaves it at that. Set up with --refresh-rate, it keeps SteamVR's
# rate for the game at that value: it asks at every start and sets it when it is something else. The
# stand-in for SteamVR's tool records how it was called (and what was preloaded into it) and answers as
# $FAKE_VR_ANSWER says; with FAKE_VR_HANGS it does not come back.
cat >"$T/bin/vrcmd" <<'S'
#!/bin/bash
echo "$*" >>"$VRCMD_LOG"
echo "preload=${LD_PRELOAD:-}" >>"$VRCMD_LOG.preload"
[ -z "${FAKE_VR_HANGS:-}" ] || sleep 60
case $1 in --settings-int) echo "some chatter"; echo "${FAKE_VR_ANSWER:-}" ;; esac
S
chmod +x "$T/bin/vrcmd"
launch() { # launch <home> [VAR=value...]: runs the launcher as Steam would, prints what the stand-in tool was asked
    local home=$1; shift
    : >"$T/vrcmd.log"
    env VRCMD="$T/bin/vrcmd" VRCMD_LOG="$T/vrcmd.log" "$@" "$home/openmw-vr/OpenMW-VR" >"$T/launch.out" 2>/dev/null
    cat "$T/vrcmd.log"
}
h=$(new_home norate main)
check "setup without a refresh rate" run "$h" "$T/game"
check "  the launcher leaves SteamVR alone" test -z "$(launch "$h" SteamAppId=4242)"
check "  and starts the game" grep -q '^preload= args=$' "$T/launch.out"
h=$(new_home rate main)
check "setup --refresh-rate 90" run "$h" --refresh-rate 90 "$T/game"
check "  the launcher asks SteamVR for the game's rate and, finding none, sets 90 Hz" test "$(launch "$h" SteamAppId=4242 | tr '\n' ';')" = "--settings-int steam.app.4242.preferredRefreshRate;--set-settings-int steam.app.4242.preferredRefreshRate 90;"
check "  and still starts the game" grep -q '^preload= args=$' "$T/launch.out"
check "  a rate that already is the one asked for is not set again" test "$(launch "$h" SteamAppId=4242 FAKE_VR_ANSWER=steam.app.4242.preferredRefreshRate=90 | tr '\n' ';')" = "--settings-int steam.app.4242.preferredRefreshRate;"
check "  another rate is replaced, so a rate set up earlier can be changed" test "$(launch "$h" SteamAppId=4242 FAKE_VR_ANSWER=steam.app.4242.preferredRefreshRate=120 | tail -n 1)" = "--set-settings-int steam.app.4242.preferredRefreshRate 90"
if command -v timeout >/dev/null 2>&1; then
    check "  a SteamVR tool that does not answer does not keep the game from starting" bash -c '
        out=$(SteamAppId=4242 VRCMD="$1/bin/vrcmd" VRCMD_LOG="$1/vrcmd.log" VRCMD_TIMEOUT=1 FAKE_VR_HANGS=1 timeout 20 "$2" 2>/dev/null)
        [ "$out" = "preload= args=" ]' _ "$T" "$h/openmw-vr/OpenMW-VR"
else
    echo "skip  the launcher against a hanging SteamVR tool (no timeout command here)"
fi
check "  started outside Steam (no SteamAppId), SteamVR is not touched" test -z "$(launch "$h")"
check "  without SteamVR's tool the game still starts" bash -c 'SteamAppId=4242 VRCMD=/nonexistent/vrcmd "$1" 2>/dev/null | grep -q "^preload= args=$"' _ "$h/openmw-vr/OpenMW-VR"
h=$(new_home rate80 main)
check "setup --refresh-rate=80" run "$h" --refresh-rate=80 "$T/game"
check "  the launcher sets 80 Hz" test "$(launch "$h" SteamAppId=7 | tail -n 1)" = "--set-settings-int steam.app.7.preferredRefreshRate 80"
h=$(new_home rate0 main)
check "setup --refresh-rate 0" run "$h" --refresh-rate 0 "$T/game"
check "  the launcher leaves SteamVR alone" test -z "$(launch "$h" SteamAppId=7)"
check "  a refresh rate that is not a number is refused" bash -c '! HOME="$1" PATH="$2/bin:$PATH" bash "$3" --refresh-rate fast "$2/game"' _ "$h" "$T" "$SETUP"
h=$(new_home rateshim main)
check "setup --refresh-rate with the trace-marker library" run "$h" --refresh-rate 90 "$T/game-shim"
: >"$T/vrcmd.log.preload"; launch "$h" SteamAppId=4242 >/dev/null
check "  the library is loaded into the game" grep -q "^preload=$T/game-shim/lib/no_trace_marker.so args=\$" "$T/launch.out"
check "  and not into SteamVR's tool" test "$(sort -u "$T/vrcmd.log.preload")" = "preload="
check "uninstall says what to do about a refresh rate that was set" bash -c 'HOME="$1" PATH="$2/bin:$PATH" bash "$3" --uninstall | grep -q -i "refresh rate"' _ "$h" "$T" "$SETUP"

# --- LD_PRELOAD takes a list separated by spaces and colons, so a library under a path that has either in it
# cannot be loaded that way. setup.sh must say so, not write a line that silently does nothing.
cp -a "$T/game-shim" "$T/game shim"
h=$(new_home spaced main)
run "$h" "$T/game shim" >"$T/spaced.out" 2>&1
check "a release under a path with a space still sets up" test -x "$h/openmw-vr/OpenMW-VR"
check "  setup says the trace-marker library cannot be loaded from there" grep -q -i "trace-marker library cannot be loaded" "$T/spaced.out"
check "  the launcher starts the game without it" test "$("$h/openmw-vr/OpenMW-VR" 2>/dev/null)" = "preload= args="

# --- 90 Hz and this release's picture. The default size, 2160x2160 per eye, is for 72 Hz. Whoever asks for
# a higher rate is told what to set, and so is whoever updates over a launcher that kept a higher rate:
# SteamVR still has that rate, though the new launcher no longer asks for it.
h=$(new_home ratenote main)
run "$h" --refresh-rate 90 "$T/game" >"$T/ratenote.out" 2>&1
check "setup --refresh-rate 90 names the eye resolution to set for it" grep -q "left eye resolution x = 1920" "$T/ratenote.out"
check "  all four lines" test "$(grep -c "eye resolution [xy] = 1920" "$T/ratenote.out")" = 4
run "$h" "$T/game" >"$T/rateupdate.out" 2>&1
check "an update over a launcher that kept 90 Hz says SteamVR still has that rate" grep -q "SteamVR still has" "$T/rateupdate.out"
check "  names the rate" grep -q "90 Hz" "$T/rateupdate.out"
check "  and both ways out" test "$(grep -c -e "--refresh-rate 72" -e "--refresh-rate 90" "$T/rateupdate.out")" = 2
run "$h" "$T/game" >"$T/rateupdate2.out" 2>&1
check "  a second plain setup, over a launcher without a rate, says nothing of it" bash -c '! grep -q "SteamVR still has" "$1"' _ "$T/rateupdate2.out"
h=$(new_home rate72note main)
run "$h" --refresh-rate 72 "$T/game" >"$T/rate72.out" 2>&1
check "setup --refresh-rate 72 has no advice about the eye resolution" bash -c '! grep -q "eye resolution" "$1"' _ "$T/rate72.out"
run "$h" "$T/game" >"$T/rate72update.out" 2>&1
check "  and an update over that launcher says nothing either" bash -c '! grep -q "SteamVR still has" "$1"' _ "$T/rate72update.out"

# --- Steam and the shortcut. With no Steam client running, handing Steam something starts a client of its
# own, outside the session; on the Frame that once ended with SteamOS resetting the Steam client. So the
# shortcut is only added while Steam runs.
h=$(new_home nosteam main)
check "without Steam running, setup ends with an error status" bash -c '! FAKE_NO_STEAM=1 HOME="$1" PATH="$2/bin:$PATH" bash "$3" "$2/game" >"$2/nosteam.out" 2>&1' _ "$h" "$T" "$SETUP"
check "  it did not hand Steam the launcher" test ! -e "$h/added-to-steam"
check "  it says so, and what to do" grep -q -i "Steam is not running" "$T/nosteam.out"
check "  everything else is in place: the launcher is written" test -x "$h/openmw-vr/OpenMW-VR"
check "with Steam running, the same setup adds the shortcut" bash -c 'HOME="$1" PATH="$2/bin:$PATH" bash "$3" "$2/game" >/dev/null 2>&1 && test -s "$1/added-to-steam"' _ "$h" "$T" "$SETUP"

# --- the launcher and the graphics driver's tuner. Mesa's Vulkan driver chooses between two ways of
# drawing a render pass; the launcher asks it to measure both and keep the faster (docs/PERFORMANCE.md).
# A choice already in the environment is the player's and is kept.
cp -a "$T/game" "$T/game-tuner"
printf '#!/bin/bash\necho "tuner=${TU_AUTOTUNE_ALGO:-}"\n' >"$T/game-tuner/openmw_vr"
h=$(new_home tuner main)
check "a release sets up (the driver's tuner)" run "$h" "$T/game-tuner"
check "  its launcher asks the graphics driver to measure both ways of drawing" test "$("$h/openmw-vr/OpenMW-VR" 2>/dev/null)" = "tuner=profiled"
check "  a choice made in the environment is kept" test "$(TU_AUTOTUNE_ALGO=bandwidth "$h/openmw-vr/OpenMW-VR" 2>/dev/null)" = "tuner=bandwidth"

if [ "$failures" = 0 ]; then echo "setup.sh: all tests passed"; else echo "setup.sh: $failures test(s) failed"; exit 1; fi
