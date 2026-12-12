#!/bin/bash
# One-time setup of OpenMW-VR on a Steam Frame, after building it (scripts/build.sh) or unpacking a
# binary release. Run it on the headset; Steam must be running. Safe to run again, and after an update.
#   - checks that every shared library resolves
#   - points OpenMW at Steam's Morrowind install  -> ~/.config/openmw/openmw.cfg  (kept if it exists)
#   - writes recommended settings                 -> ~/.config/openmw/settings.cfg (kept if it exists)
#   - writes the launcher ~/openmw-vr/OpenMW-VR and adds it to Steam as a non-Steam game (once)
#
# Usage: setup.sh [--morrowind-dir DIR] [--refresh-rate HZ] [OPENMW_DIR]
#        setup.sh --uninstall
#   OPENMW_DIR is the directory containing openmw_vr. Default: this script's directory when openmw_vr is
#   next to it (binary release), otherwise ~/openmw-vr/build (source build).
#   --morrowind-dir DIR  the Morrowind folder (the one that contains "Data Files"), if it isn't in a
#                        Steam library. Without it, every Steam library folder is searched.
#   --refresh-rate HZ    the launcher keeps SteamVR's display rate for the game at HZ: it checks at every
#                        start and sets it if it is something else. Without the option (or with 0) the
#                        launcher leaves SteamVR alone, which runs a game it has no setting for at 72 Hz,
#                        the rate the game kept in every place we measured (docs/PERFORMANCE.md). 80 and
#                        90 are the others to try; for those, also set the four "[VR] ... eye resolution"
#                        values to 1920 in your settings.cfg (this build's default of 2160 is for 72 Hz). A rate set this way stays in SteamVR when the option
#                        is dropped: to go back, run setup.sh once with --refresh-rate 72 and start the
#                        game.
#   --uninstall          removes the launcher and says what else is on the headset; saves and settings
#                        are never deleted.
# Environment overrides: MORROWIND_DIR, LAUNCHER, ADD_TO_STEAM=0 (don't touch the Steam library).
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
LAUNCHER=${LAUNCHER:-$HOME/openmw-vr/OpenMW-VR}
CFG_DIR=$HOME/.config/openmw
DATA_DIR=$HOME/.local/share/openmw
STEAM=$HOME/.local/share/Steam
MW=${MORROWIND_DIR:-}
OPENMW_ARG=
UNINSTALL=0
REFRESH_RATE=0

while [ $# -gt 0 ]; do
    case $1 in
        --uninstall) UNINSTALL=1 ;;
        --morrowind-dir) [ $# -ge 2 ] || { echo "--morrowind-dir needs a directory" >&2; exit 2; }; MW=$2; shift ;;
        --morrowind-dir=*) MW=${1#*=} ;;
        --refresh-rate) [ $# -ge 2 ] || { echo "--refresh-rate needs a number" >&2; exit 2; }; REFRESH_RATE=$2; shift ;;
        --refresh-rate=*) REFRESH_RATE=${1#*=} ;;
        -h|--help) awk 'NR > 1 && !/^#/ {exit} NR > 1 {sub(/^# ?/, ""); print}' "$0"; exit 0 ;;
        -*) echo "unknown option $1 (see --help)" >&2; exit 2 ;;
        *) OPENMW_ARG=$1 ;;
    esac
    shift
done

if [ "$UNINSTALL" = 1 ]; then
    if [ -e "$LAUNCHER" ]; then rm -f "$LAUNCHER"; echo "removed the launcher $LAUNCHER"; else echo "no launcher at $LAUNCHER"; fi
    echo "Still on the headset, for you to remove if you want them gone:"
    echo "  - the Steam library entry: in Steam, OpenMW-VR > Manage > Remove non-Steam game from your library"
    echo "  - the game itself: the release directory you unpacked, or ~/openmw-vr for a source build"
    echo "  - settings: $CFG_DIR      saves: $DATA_DIR"
    echo "  - a display refresh rate, if you set one up with --refresh-rate: SteamVR keeps it for the game."
    echo "    72 Hz is what SteamVR uses by itself (run setup.sh --refresh-rate 72 and start the game once"
    echo "    before uninstalling to put that back)."
    exit 0
fi

if [ -n "$OPENMW_ARG" ]; then
    OPENMW_DIR=$(cd "$OPENMW_ARG" && pwd)
elif [ -x "$SCRIPT_DIR/openmw_vr" ]; then
    OPENMW_DIR=$SCRIPT_DIR
else
    OPENMW_DIR=$HOME/openmw-vr/build
fi
[ -x "$OPENMW_DIR/openmw_vr" ] || { echo "openmw_vr not found in $OPENMW_DIR" >&2; exit 1; }
case $REFRESH_RATE in ''|*[!0-9]*) echo "--refresh-rate wants a whole number of Hz (or 0), not '$REFRESH_RATE'" >&2; exit 2 ;; esac
# The library that stops the graphics driver's trace markers is loaded through LD_PRELOAD, which takes a
# list separated by spaces and colons: under a path with either in it the library cannot be named.
PRELOAD_OK=1
case $OPENMW_DIR in
    *[[:space:]:]*)
        PRELOAD_OK=0
        echo "WARNING: the trace-marker library cannot be loaded from a path with a space or a colon in it:" >&2
        echo "  $OPENMW_DIR" >&2
        echo "  The game will run, at about half the frame rate. Move the release to a path without them" >&2
        echo "  (~/openmw-vr is the usual place) and run setup.sh again." >&2 ;;
esac

# Morrowind may be in any Steam library folder (another drive, the SD card). Steam lists them in
# libraryfolders.vdf as  "path"  "<folder>".
steam_libraries() {
    local vdf
    for vdf in "$STEAM/steamapps/libraryfolders.vdf" "$STEAM/config/libraryfolders.vdf"; do
        [ -f "$vdf" ] && sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$vdf"
    done
    echo "$STEAM"
}
if [ -z "$MW" ]; then
    while IFS= read -r lib; do
        if [ -f "$lib/steamapps/common/Morrowind/Data Files/Morrowind.esm" ]; then
            MW=$lib/steamapps/common/Morrowind
            break
        fi
    done < <(steam_libraries | awk '!seen[$0]++')
fi
if [ -z "$MW" ] || [ ! -f "$MW/Data Files/Morrowind.esm" ]; then
    echo "Morrowind not found${MW:+ in $MW}. Install it from Steam on the headset, or pass" >&2
    echo "--morrowind-dir with the folder that contains \"Data Files\"." >&2
    exit 1
fi
echo "Morrowind: $MW"

missing=$(ldd "$OPENMW_DIR/openmw_vr" | awk '/not found/ {print $1}')
if [ -n "$missing" ]; then
    echo "openmw_vr needs libraries this SteamOS doesn't have:" $missing >&2
    echo "The binary release was built for a different SteamOS version; build from source instead" >&2
    echo "(https://github.com/stephen-moskal/openmw-vr-steam-frame#install-from-source)." >&2
    exit 1
fi

mkdir -p "$CFG_DIR"
if [ -e "$CFG_DIR/openmw.cfg" ]; then
    echo "$CFG_DIR/openmw.cfg already exists; leaving it alone"
else
    # Content order is written explicitly: the importer's -g sorts by file time, and Steam's install
    # timestamps make Bloodmoon.esm older than Morrowind.esm. Only the expansions installed are listed.
    {
        echo "data=\"$MW/Data Files\""
        echo "content=Morrowind.esm"
        for esm in Tribunal.esm Bloodmoon.esm; do
            if [ -f "$MW/Data Files/$esm" ]; then echo "content=$esm"; fi
        done
    } >"$CFG_DIR/openmw.cfg"
    # Adds the fallback= values, the BSA archive list and the text encoding from Morrowind.ini.
    ini=$(find "$MW" -maxdepth 1 -iname morrowind.ini | head -n 1)
    [ -n "$ini" ] || { echo "no Morrowind.ini in $MW" >&2; rm -f "$CFG_DIR/openmw.cfg"; exit 1; }
    "$OPENMW_DIR/openmw-iniimporter" -i "$ini" -c "$CFG_DIR/openmw.cfg"
    echo "wrote $CFG_DIR/openmw.cfg ($(grep -c '^content=' "$CFG_DIR/openmw.cfg") content files)"
fi

if [ -e "$CFG_DIR/settings.cfg" ]; then
    echo "$CFG_DIR/settings.cfg already exists; leaving it alone (recommended values: config/settings.cfg)"
else
    cat >"$CFG_DIR/settings.cfg" <<'EOF'
# Recommended for the Steam Frame (openmw-vr-steam-frame).

[GUI]
# Largest font OpenMW allows (12-18); VR text is small at the default 16.
font size = 18

[VR]
# The desktop mirror window only feeds Steam's 2D preview; skip copying both eyes into it every frame.
mirror texture = false
EOF
    echo "wrote $CFG_DIR/settings.cfg"
fi

mkdir -p "$(dirname "$LAUNCHER")"
# The display rate the launcher being replaced kept in SteamVR, if it kept one: SteamVR goes on using it.
OLD_RATE=
[ -f "$LAUNCHER" ] && OLD_RATE=$(sed -n 's/.*--set-settings-int "\$key" \([0-9][0-9]*\) .*/\1/p' "$LAUNCHER" | head -n 1)
cat >"$LAUNCHER" <<EOF
#!/bin/bash
# OpenMW-VR launcher for the Steam Frame; the Steam shortcut runs this.
# OpenMW-VR can crash while shutting down, and OpenMW's crash catcher then hangs with the game stuck
# in the headset. Without it a shutdown crash just ends the process.
export OPENMW_DISABLE_CRASH_CATCHER=1
$(if [ "$REFRESH_RATE" != 0 ]; then cat <<RATE
# Asked for with setup.sh --refresh-rate: keep SteamVR's display rate for this game at $REFRESH_RATE Hz
# (SteamVR runs a game it has no setting for at 72 Hz). Steam tells the launcher the game's id. The time
# limit is there so that a SteamVR which does not answer cannot keep the game from starting.
vrcmd=\${VRCMD:-/opt/steamvr/bin/linuxarm64/vrcmd}
if [ -n "\${SteamAppId:-}" ] && [ -x "\$vrcmd" ]; then
    key=steam.app.\$SteamAppId.preferredRefreshRate
    limit=\${VRCMD_TIMEOUT:-5}
    [ "\$(timeout "\$limit" "\$vrcmd" --settings-int "\$key" 2>/dev/null | tail -n 1 | sed -n 's/^.*=//p')" = $REFRESH_RATE ] \\
        || timeout "\$limit" "\$vrcmd" --set-settings-int "\$key" $REFRESH_RATE >/dev/null 2>&1
fi
RATE
fi)
$(if [ "$PRELOAD_OK" = 1 ]; then cat <<SHIM
# SteamOS's graphics drivers write a marker into the kernel's trace buffer at every draw call, which
# halves this game's frame rate. This library makes them skip it (shim/no_trace_marker.c). Take the line
# out to trace the game with gpuvis.
[ -f "$OPENMW_DIR/lib/no_trace_marker.so" ] && export LD_PRELOAD="$OPENMW_DIR/lib/no_trace_marker.so\${LD_PRELOAD:+:\$LD_PRELOAD}"
SHIM
fi)
# The graphics driver (Mesa's Turnip) draws a render pass either tile by tile in the GPU's own memory or
# straight into the image, and a tuner in it chooses. Left to estimate, the tuner tiles this game's
# scene; asked to measure both ways and keep the faster, it draws the scene directly, which takes a
# quarter less GPU time (docs/PERFORMANCE.md). A choice you have made yourself is kept; take the line
# out to leave the driver to itself.
export TU_AUTOTUNE_ALGO="\${TU_AUTOTUNE_ALGO:-profiled}"
exec "$OPENMW_DIR/openmw_vr" "\$@"
EOF
chmod +x "$LAUNCHER"
echo "launcher: $LAUNCHER -> $OPENMW_DIR/openmw_vr"

# This release draws each eye at 2160x2160 (the settings.cfg next to the game), which the game keeps at
# 72 Hz. At a higher display rate it has to draw less.
eye_lines() { printf '    left eye resolution x = 1920\n    left eye resolution y = 1920\n    right eye resolution x = 1920\n    right eye resolution y = 1920\n'; }
if [ "$REFRESH_RATE" -gt 72 ]; then
    echo
    echo "At $REFRESH_RATE Hz, draw each eye smaller than this release's 2160x2160, which is for 72 Hz. In"
    echo "$CFG_DIR/settings.cfg, under [VR]:"
    eye_lines
elif [ "$REFRESH_RATE" = 0 ] && [ -n "$OLD_RATE" ] && [ "$OLD_RATE" -gt 72 ]; then
    echo
    echo "The launcher this replaces kept SteamVR's display rate for the game at $OLD_RATE Hz, and SteamVR still has"
    echo "that rate. This release draws each eye at 2160x2160, which is for 72 Hz. Either go back to 72 Hz:"
    echo "    $0 --refresh-rate 72      (and start the game once)"
    echo "or keep $OLD_RATE Hz and draw each eye smaller:"
    echo "    $0 --refresh-rate $OLD_RATE"
    echo "and, in $CFG_DIR/settings.cfg, under [VR]:"
    eye_lines
fi

status=0
if [ "${ADD_TO_STEAM:-1}" = 0 ]; then
    echo "ADD_TO_STEAM=0: not adding a Steam shortcut"
elif grep -q -a -F "\"$LAUNCHER\"" "$HOME"/.local/share/Steam/userdata/*/config/shortcuts.vdf 2>/dev/null; then
    echo "Steam already has a shortcut for $LAUNCHER"
elif ! pgrep -u "$(id -u)" -x steam >/dev/null 2>&1; then
    # Handing Steam something while no Steam client runs starts a client of its own, outside the session.
    # On the Frame that once ended with SteamOS resetting the Steam client (docs/TECHNICAL-NOTES.md).
    echo "Steam is not running, so the launcher was not added to your library. Everything else is set up:" >&2
    echo "start Steam (on the Frame, restart the headset if it does not come up) and run this script again." >&2
    status=1
else
    # Same as Desktop Mode's "Add to Steam"; it shows up in the library as "OpenMW-VR".
    steamos-add-to-steam "$LAUNCHER"
    echo "added $LAUNCHER to Steam"
fi
[ "$status" = 0 ] || exit "$status"
echo "Start OpenMW-VR from the Steam library in the headset; it is listed with non-Steam games."
