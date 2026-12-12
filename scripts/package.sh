#!/bin/bash
# Turn a finished build (scripts/build.sh) into a binary release that other Steam Frame owners can unpack
# and run without compiling. Run it on the headset.
#   output: $ROOT/dist/openmw-vr-steam-frame-<version>-aarch64.tar.xz and .tar.xz.sha256
# The release carries its own FFmpeg (lib/) and has ICU linked in, the two libraries whose SteamOS
# versions changed under release 1.0. It still uses SteamOS's SDL2, OpenAL, LuaJIT and system
# libraries, whose names have been stable; setup.sh checks that every library resolves.
# Environment overrides: ROOT (default ~/openmw-vr), VERSION (default: the repository's VERSION file).
set -euo pipefail

REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
ROOT=${ROOT:-$HOME/openmw-vr}
SRC=$ROOT/src
BUILD=$ROOT/build
[ "$(cat "$ROOT/logs/status" 2>/dev/null)" = OK ] || { echo "no finished build in $ROOT" >&2; exit 1; }

DEPS=$ROOT/deps
REF=$(git -C "$SRC" describe --tags --exact-match)
VERSION=${VERSION:-$(cat "$REPO_DIR/VERSION")}
NAME=openmw-vr-steam-frame-$VERSION-aarch64
OUT=$ROOT/dist/$NAME
rm -rf "$OUT" "$ROOT/dist/$NAME.tar.xz" "$ROOT/dist/$NAME.tar.xz.sha256"
mkdir -p "$OUT/licenses"

# Like the build tree, the release runs in place: its local openmw.cfg points at ./resources.
cp -a "$BUILD"/{openmw_vr,openmw,openmw-iniimporter,openmw.cfg,defaults.bin,gamecontrollerdb.txt} "$OUT/"
cp -a "$BUILD"/{openxrinteractionprofiles.xml,resources} "$OUT/"
[ -f "$BUILD/overrides.bin" ] && cp -a "$BUILD/overrides.bin" "$OUT/"
# The defaults this build adds for the Frame; from the repository, so that a build tree made before the
# file existed still packages with it.
cp "$REPO_DIR/config/game-settings.cfg" "$OUT/settings.cfg"
strip --strip-unneeded "$OUT/openmw_vr" "$OUT/openmw" "$OUT/openmw-iniimporter"
# The private FFmpeg build.sh made. The binaries look in lib/ next to themselves first (their RUNPATH
# starts with $ORIGIN/lib), so these are used whatever FFmpeg the SteamOS of the day has.
mkdir -p "$OUT/lib"
for lib in avcodec avformat avutil swscale swresample; do
    cp -L "$DEPS"/lib/lib$lib.so.[0-9]* "$OUT/lib/" 2>/dev/null || true
    # Keep only the name the binaries ask for (libavcodec.so.61, not .so.61.19.101).
    for f in "$OUT"/lib/lib$lib.so.*.*; do [ -e "$f" ] && rm -f "$f"; done
    ls "$OUT"/lib/lib$lib.so.* >/dev/null   # fails the script if the library is missing
done
strip --strip-unneeded "$OUT"/lib/*.so.*
# The library the launcher preloads so that the drivers write no trace markers. Compiled here from the
# source that is shipped beside it, so that the two cannot differ.
mkdir -p "$OUT/shim" && cp "$REPO_DIR/shim/no_trace_marker.c" "$OUT/shim/"
gcc -O2 -fPIC -shared -Wall -Wextra -o "$OUT/lib/no_trace_marker.so" "$OUT/shim/no_trace_marker.c"
strip --strip-unneeded "$OUT/lib/no_trace_marker.so"
if ldd "$OUT/openmw_vr" | grep -E "libav|libsw" | grep -v -F "$OUT/lib/" | grep -q .; then
    echo "the packaged openmw_vr does not resolve FFmpeg from its own lib/ directory:" >&2
    ldd "$OUT/openmw_vr" | grep -E "libav|libsw" >&2
    exit 1
fi
cp "$REPO_DIR/scripts/setup.sh" "$OUT/"
# The README's commands name this release exactly: a wildcard would match two releases unpacked side by
# side, which is how its own update instructions leave things.
sed "s/openmw-vr-steam-frame-\*-aarch64/$NAME/g" "$REPO_DIR/docs/RELEASE-README.md" >"$OUT/README.md"
cp "$REPO_DIR/docs/CONTROLS.md" "$OUT/"
# The release's source is the upstream tag plus these patches (GPL-3.0).
cp -r "$REPO_DIR/patches" "$OUT/"

# Licenses of OpenMW, of everything linked into the binaries statically (ICU among them) and of the
# FFmpeg libraries shipped in lib/. Libraries that come from SteamOS (LuaJIT, SDL2, OpenAL, SQLite, ...)
# aren't shipped.
lic() { cp "$2" "$OUT/licenses/$1"; }
lic OpenMW-GPL-3.0.txt "$SRC/LICENSE"
lic OpenSceneGraph-OSGPL.txt "$BUILD/extern/fetched/osg/LICENSE.txt"
lic Bullet-zlib.txt "$BUILD/extern/fetched/bullet/LICENSE.txt"
lic MyGUI-MIT.txt "$BUILD/extern/fetched/mygui/COPYING.MIT"
lic recastnavigation-zlib.txt "$BUILD/extern/fetched/recastnavigation/License.txt"
lic yaml-cpp-MIT.txt "$BUILD/extern/fetched/yaml-cpp/LICENSE"
lic OpenXR-SDK-Apache-2.0.txt "$BUILD/_deps/openxr-src/LICENSE"
lic jsoncpp-MIT.txt "$BUILD/_deps/openxr-src/src/external/jsoncpp/LICENSE"
lic Boost-BSL-1.0.txt "$(ls "$ROOT"/dl/boost_*/LICENSE_1_0.txt | head -1)"
lic osg-ffmpeg-videoplayer.txt "$SRC/extern/osg-ffmpeg-videoplayer/License.txt"
FFMPEG_SRC=$(ls -d "$ROOT"/dl/ffmpeg-*/ | head -1)
lic FFmpeg-LGPL-2.1.txt "$FFMPEG_SRC/COPYING.LGPLv2.1"
lic FFmpeg-LICENSE.md "$FFMPEG_SRC/LICENSE.md"
lic ICU-Unicode.txt "$BUILD/extern/fetched/icu/icu4c/LICENSE"
for f in "$SRC"/files/data/fonts/*License.txt; do lic "$(basename "$f")" "$f"; done

cat >"$OUT/BUILDINFO.txt" <<EOF
openmw-vr-steam-frame $VERSION
OpenMW-VR $REF ($(git -C "$SRC" rev-parse HEAD)) from https://gitlab.com/madsbuvi/openmw
Patches applied: $(cd "$REPO_DIR/patches" && ls ./*.patch | xargs -n1 basename | tr '\n' ' ')
Built natively on a Steam Frame with https://github.com/stephen-moskal/openmw-vr-steam-frame (scripts/build.sh), GCC $(gcc -dumpfullversion)
Packaged $(date -u '+%F %H:%M') UTC on $(. /etc/os-release; echo "SteamOS $VERSION_ID, build $BUILD_ID, variant $VARIANT_ID"), $(uname -m)
Graphics stack when packaged: $(pacman -Q deckard-mesa-linux-aarch64 2>/dev/null)
lib/: FFmpeg $(basename "$FFMPEG_SRC" | sed 's/^ffmpeg-//') from https://ffmpeg.org/releases/, unmodified, built as shared libraries under the
  LGPL (no --enable-gpl); replace the files in lib/ to use another build. Configured with:
  $(sed -n 's/^#define FFMPEG_CONFIGURATION "\(.*\)"$/\1/p' "$FFMPEG_SRC/config.h" | sed "s|--prefix=[^ ]* ||")
ICU 70.1 (OpenMW's bundled build) is linked into the binaries.
lib/no_trace_marker.so: built from shim/no_trace_marker.c (in this release), GPL-3.0 like the rest of this repository.
EOF

XZ_OPT=-T4 tar -C "$ROOT/dist" -cJf "$ROOT/dist/$NAME.tar.xz" "$NAME"
(cd "$ROOT/dist" && sha256sum "$NAME.tar.xz" >"$NAME.tar.xz.sha256")
ls -la "$ROOT/dist"
