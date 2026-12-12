#!/bin/bash
# Tests shim/no_trace_marker.c: builds it, and loads it into a small program that opens files.
# Needs Linux and a C compiler (the headset has both); elsewhere it skips. Usage: tests/shim.test.sh
set -uo pipefail
REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
SHIM_SRC=${SHIM_SRC:-$REPO_DIR/shim/no_trace_marker.c}
CC=${CC:-cc}
if [ "$(uname -s)" != Linux ] || ! command -v "$CC" >/dev/null; then echo "skip  the shim tests need Linux and a C compiler"; exit 0; fi
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
failures=0
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok    $what"; else echo "FAIL  $what"; failures=$((failures + 1)); fi; }

# A program that opens one file and says what happened: "opened" or "refused <errno>". The flags come
# from the command line, so a compiler that fortifies calls sends them through __open_2 and its like.
cat >"$T/opener.c" <<'C'
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main(int argc, char **argv)
{
    int fd = -1, flags = O_RDONLY;
    if (argc != 4) return 2;
    if (!strcmp(argv[2], "write")) flags = O_WRONLY | O_CLOEXEC;
    if (!strcmp(argv[2], "create")) flags = O_WRONLY | O_CREAT | O_EXCL;
    if (!strcmp(argv[2], "dir")) flags = O_RDONLY | O_DIRECTORY;
    if (!strcmp(argv[1], "open")) fd = (flags & O_CREAT) ? open(argv[3], flags, 0640) : open(argv[3], flags);
    if (!strcmp(argv[1], "openat")) fd = (flags & O_CREAT) ? openat(AT_FDCWD, argv[3], flags, 0640) : openat(AT_FDCWD, argv[3], flags);
    if (!strcmp(argv[1], "constant")) fd = open(argv[3], O_WRONLY | O_CLOEXEC);
    if (fd < 0) { printf("refused %d\n", errno); return 0; }
    printf("opened\n");
    close(fd);
    return 0;
}
C
check "the shim builds without a warning" "$CC" -O2 -fPIC -shared -Wall -Wextra -Werror -o "$T/shim.so" "$SHIM_SRC"
check "the test program builds (plain, and fortified with 64-bit offsets)" bash -c '
    "$1" -O0 -o "$2/plain" "$2/opener.c" && "$1" -O2 -D_FILE_OFFSET_BITS=64 -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2 -o "$2/fortified" "$2/opener.c"' _ "$CC" "$T"
mkdir -p "$T/tracing"; echo data >"$T/tracing/trace_marker"; echo data >"$T/tracing/trace_marker_raw"; echo data >"$T/ordinary"
echo data >"$T/tracing/my_trace_marker"
EACCES=13
for prog in plain fortified; do
    run() { LD_PRELOAD="$T/shim.so" "$T/$prog" "$@"; }
    check "$prog: an ordinary file opens for reading and for writing" test "$(run open read "$T/ordinary")$(run openat write "$T/ordinary")" = openedopened
    check "  a new file is made with the mode asked for" bash -c 'rm -f "$3"; [ "$(LD_PRELOAD="$1" "$2" open create "$3")" = opened ] && [ "$(stat -c %a "$3")" = "$(printf "%o" $((0640 & ~$(umask))))" ]' _ "$T/shim.so" "$T/$prog" "$T/new-$prog"
    check "  and through openat" bash -c 'rm -f "$3"; [ "$(LD_PRELOAD="$1" "$2" openat create "$3")" = opened ] && [ "$(stat -c %a "$3")" = "$(printf "%o" $((0640 & ~$(umask))))" ]' _ "$T/shim.so" "$T/$prog" "$T/new-$prog"
    check "  a file that is not there is still not there (errno 2)" test "$(run open read "$T/nowhere")" = "refused 2"
    check "  trace_marker is refused (EACCES) through open" test "$(run open write "$T/tracing/trace_marker")" = "refused $EACCES"
    check "  through openat" test "$(run openat write "$T/tracing/trace_marker")" = "refused $EACCES"
    check "  and with flags the compiler can see" test "$(run constant write "$T/tracing/trace_marker")" = "refused $EACCES"
    check "  a file that only starts with that name opens" test "$(run open write "$T/tracing/trace_marker_raw")" = opened
    check "  a file that only ends with that name opens" test "$(run open write "$T/tracing/my_trace_marker")" = opened
    check "  the bare name is refused too" bash -c 'cd "$3/tracing" && [ "$(LD_PRELOAD="$1" "$2" open write trace_marker)" = "refused 13" ]' _ "$T/shim.so" "$T/$prog" "$T"
    check "  a directory opens as a directory, through open and openat" test "$(run open dir "$T/tracing")$(run openat dir "$T/tracing")" = openedopened
    check "  and a file asked for as a directory is refused by the kernel (errno 20)" test "$(run open dir "$T/ordinary")" = "refused 20"
    check "  without the shim the marker opens (so the refusals above are the shim's)" test "$("$T/$prog" open write "$T/tracing/trace_marker")" = opened
done
check "the shim defines the open family and nothing else" test "$(nm -D --defined-only "$T/shim.so" | awk '{print $3}' | sort | tr '\n' ' ')" = "__open64_2 __open_2 __openat64_2 __openat_2 open open64 openat openat64 "

if [ "$failures" = 0 ]; then echo "no_trace_marker.c: all tests passed"; else echo "no_trace_marker.c: $failures test(s) failed"; exit 1; fi
