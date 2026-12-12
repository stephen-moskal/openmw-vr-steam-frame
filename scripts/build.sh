#!/bin/bash
# Native aarch64 build of OpenMW-VR (gitlab.com/madsbuvi/openmw) on the Steam Frame, run on the headset.
#
# Everything is built under $ROOT (default ~/openmw-vr); nothing outside /home is touched. Safe to re-run:
# finished steps are skipped and ninja resumes where it stopped.
#   progress: tail -f $ROOT/logs/build.log
#   result:   $ROOT/logs/status  (RUNNING, OK, or FAILED <exit code>)
#
# Environment overrides: ROOT, JOBS (parallel compile jobs, default 4), REF (git tag to build).
set -euo pipefail

REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
PATCHES=$REPO_DIR/patches
ROOT=${ROOT:-$HOME/openmw-vr}
DEPS=$ROOT/deps    # install prefix for the libraries built here (Boost, FFmpeg)
SRC=$ROOT/src      # OpenMW-VR checkout
BUILD=$ROOT/build
JOBS=${JOBS:-4}   # 6 is faster, but see docs/BUILDING.md on memory pressure
# Latest OpenMW-VR release. The openmw-vr branch the install docs point at stops at the upstream 0.51
# merge and lacks the fixes made for this release (e.g. upside-down, misplaced VR menus).
REF=${REF:-openmw-vr-0.51-rc1}
BOOST_VER=1.83.0   # header-only use plus two static libraries; independent of SteamOS's boost-libs
BOOST_DIR=boost_${BOOST_VER//./_}
# FFmpeg is built here instead of taken from SteamOS: SteamOS 0.5 moved to FFmpeg 8 (libavcodec.so.62),
# which stranded the 1.0 release (linked against .61). 7.1 is the series 1.0 was built against; this
# OpenMW is untested against FFmpeg 8.
FFMPEG_VER=7.1.6
FFMPEG_SHA256=d1406dea139dba8b99409d78222272fe25fe30cc5dad7e11c70874f45e4ed17f   # ffmpeg.org tarball, 2026-12-11

mkdir -p "$ROOT/logs" "$ROOT/dl"
exec >>"$ROOT/logs/build.log" 2>&1
step() { echo; echo "=== $(date '+%F %T') $*"; }
trap 'rc=$?; step "FAILED (exit $rc)"; echo "FAILED $rc" >"$ROOT/logs/status"' ERR
echo RUNNING >"$ROOT/logs/status"

# SteamOS ships the Boost runtime libraries but no headers or CMake config. OpenMW needs only
# iostreams (just stream.hpp, so no compression filters) and program_options; build them static.
if [ ! -f "$DEPS/lib/cmake/Boost-$BOOST_VER/BoostConfig.cmake" ]; then
    step "Boost $BOOST_VER"
    cd "$ROOT/dl"
    if [ ! -f "$BOOST_DIR.tar.gz" ]; then
        curl -fL --retry 3 -o "$BOOST_DIR.tar.gz" \
            "https://archives.boost.io/release/$BOOST_VER/source/$BOOST_DIR.tar.gz"
    fi
    rm -rf "$BOOST_DIR"
    tar xzf "$BOOST_DIR.tar.gz"
    cd "$BOOST_DIR"
    ./bootstrap.sh --with-libraries=iostreams,program_options --prefix="$DEPS"
    ./b2 -j"$JOBS" link=static variant=release threading=multi cxxflags=-fPIC -sNO_COMPRESSION=1 install
fi

# A small private FFmpeg: shared libraries with only the formats Morrowind and common mods play (Bink
# video, MP3, WAV, plus Ogg/Vorbis, Opus, FLAC and a few video codecs), no external codec libraries.
# package.sh ships these five libraries in the release's lib/ directory (LGPL: no --enable-gpl here).
if [ ! -f "$DEPS/lib/pkgconfig/libavcodec.pc" ]; then
    step "FFmpeg $FFMPEG_VER"
    cd "$ROOT/dl"
    if [ ! -f "ffmpeg-$FFMPEG_VER.tar.xz" ]; then
        curl -fL --retry 3 -o "ffmpeg-$FFMPEG_VER.tar.xz" "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VER.tar.xz"
    fi
    echo "$FFMPEG_SHA256  ffmpeg-$FFMPEG_VER.tar.xz" | sha256sum -c -
    rm -rf "ffmpeg-$FFMPEG_VER"
    tar xJf "ffmpeg-$FFMPEG_VER.tar.xz"
    cd "ffmpeg-$FFMPEG_VER"
    ./configure --prefix="$DEPS" --enable-shared --disable-static --enable-pic \
        --disable-programs --disable-doc --disable-network --disable-autodetect \
        --disable-avdevice --disable-avfilter --disable-everything \
        --enable-protocol=file \
        --enable-demuxer=bink,mp3,wav,ogg,flac,matroska,mov,avi,aac,mpegps \
        --enable-parser=mpegaudio,vorbis,opus,flac,aac,h264,vp8,vp9,mpeg4video,mpegvideo \
        --enable-decoder=bink,binkaudio_dct,binkaudio_rdft,mp3,mp3float,mp2,vorbis,opus,flac,aac \
        --enable-decoder=theora,vp8,vp9,h264,mpeg4,mpeg1video,mpeg2video,adpcm_ms,adpcm_ima_wav \
        --enable-decoder=pcm_s16le,pcm_s16be,pcm_u8,pcm_s8,pcm_s24le,pcm_s32le,pcm_f32le,pcm_alaw,pcm_mulaw
    make -j"$JOBS"
    make install
fi
# Make OpenMW's FindFFmpeg pick this FFmpeg, not SteamOS's (whose headers sit in /usr/include).
export PKG_CONFIG_PATH="$DEPS/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export FFMPEG_HOME="$DEPS"

if [ ! -d "$SRC/.git" ]; then
    step "Clone $REF"
    git clone --depth 1 --branch "$REF" https://gitlab.com/madsbuvi/openmw.git "$SRC"
elif [ "$(git -C "$SRC" describe --tags --exact-match 2>/dev/null || true)" != "$REF" ]; then
    # Discards local changes to the checkout; the patches below are re-applied.
    step "Switch source to $REF"
    git -C "$SRC" fetch --depth 1 origin tag "$REF"
    git -C "$SRC" checkout -f "$REF"
    rm -f "$ROOT/logs/patches.applied"
fi

# Source fixes for the Frame, one topic per patch (each file starts with a description), in order.
# Whenever the tag or the patches differ from what was applied last time, a pristine copy of the tag is
# patched and the checkout is made to match it. Only files whose content really changed are rewritten,
# so Ninja rebuilds no more than a changed patch requires.
want=$({ echo "$REF"; cat "$PATCHES"/*.patch; } | sha256sum | cut -d' ' -f1)
if [ "$(cat "$ROOT/logs/patches.applied" 2>/dev/null)" != "$want" ]; then
    step "Patches: $(ls "$PATCHES"/*.patch | wc -l) on $REF"
    tmp=$(mktemp -d "$ROOT/patched.XXXXXX")
    git -C "$SRC" worktree prune
    git -C "$SRC" worktree add --quiet --detach "$tmp/src" "$REF"
    for p in "$PATCHES"/*.patch; do
        echo "  $(basename "$p")"
        git -C "$tmp/src" apply "$p"
    done
    # No -t: a file that is identical keeps its time stamp; one that differs is written with a new one.
    rsync -rlp --checksum --delete --exclude .git "$tmp/src/" "$SRC/"
    git -C "$SRC" worktree remove --force "$tmp/src"
    rmdir "$tmp"
    echo "$want" >"$ROOT/logs/patches.applied"
fi

# OSG, Bullet, MyGUI, yaml-cpp, recastnavigation and the OpenXR loader aren't packaged on SteamOS,
# so OpenMW's CMake downloads and builds them statically. The Qt tools (launcher, editor, wizard)
# are skipped. "-include cstdint" guards the older bundled deps against GCC 13+ no longer pulling
# in <cstdint> transitively.
#   CMAKE_POLICY_VERSION_MINIMUM: CMake 4 (SteamOS 0.5) refuses projects that declare a minimum below
#     3.5, which the bundled OSG (2.8), Bullet (2.4.3) and OpenXR SDK (3.0) do.
#   OPENMW_USE_SYSTEM_ICU=OFF: OpenMW's own static ICU (with its small data filter), so a SteamOS ICU
#     update (74 -> 78 stranded the 1.0 release) can't break the binary.
#   CMAKE_BUILD_RPATH: a packaged release finds its FFmpeg in lib/ next to the binaries; in the build
#     tree that directory holds no FFmpeg and the loader falls through to $DEPS/lib, which CMake adds.
#   -U 'FFmpeg_*': forget where FFmpeg was found last time. A build tree made by release 1.0 has SteamOS's
#     FFmpeg in its cache, and CMake does not look again for what it has cached.
step "Configure"
cmake -S "$SRC" -B "$BUILD" -G Ninja -U 'FFmpeg_*' \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DCMAKE_CXX_FLAGS="-include cstdint" \
    -DCMAKE_PREFIX_PATH="$DEPS" \
    -DCMAKE_BUILD_RPATH='$ORIGIN/lib' \
    -DBoost_USE_STATIC_LIBS=ON \
    -DOPENMW_USE_SYSTEM_OSG=OFF -DOPENMW_USE_SYSTEM_BULLET=OFF -DOPENMW_USE_SYSTEM_MYGUI=OFF \
    -DOPENMW_USE_SYSTEM_YAML_CPP=OFF -DOPENMW_USE_SYSTEM_RECASTNAVIGATION=OFF \
    -DOPENMW_USE_SYSTEM_ICU=OFF \
    -DBUILD_OPENMW_VR=ON -DBUILD_OPENMW=ON -DBUILD_MWINIIMPORTER=ON \
    -DBUILD_LAUNCHER=OFF -DBUILD_OPENCS=OFF -DBUILD_WIZARD=OFF -DBUILD_ESSIMPORTER=OFF \
    -DBUILD_BSATOOL=OFF -DBUILD_ESMTOOL=OFF -DBUILD_NIFTEST=OFF \
    -DBUILD_NAVMESHTOOL=OFF -DBUILD_BULLETOBJECTTOOL=OFF

# -k 0: keep compiling past failures so every broken file shows up in one pass.
step "Build (-j$JOBS)"
cmake --build "$BUILD" -j "$JOBS" -- -k 0

# The library that keeps the graphics drivers from writing a trace marker at every draw call (see the
# top of shim/no_trace_marker.c). It goes in lib/ next to openmw_vr, where the launcher looks for it; the
# FFmpeg libraries are still found in $DEPS/lib, the next place the binaries look.
step "Trace-marker library"
mkdir -p "$BUILD/lib"
gcc -O2 -fPIC -shared -Wall -Wextra -o "$BUILD/lib/no_trace_marker.so" "$REPO_DIR/shim/no_trace_marker.c"

# The defaults this build adds for the Frame (see the top of config/game-settings.cfg): OpenMW reads a
# settings.cfg next to the binary after its own defaults and before the player's.
step "Frame defaults"
cp "$REPO_DIR/config/game-settings.cfg" "$BUILD/settings.cfg"

step "DONE"
echo "Run scripts/setup.sh (again, after an update): it writes the launcher, and the launcher is what loads"
echo "the trace-marker library."
echo OK >"$ROOT/logs/status"
