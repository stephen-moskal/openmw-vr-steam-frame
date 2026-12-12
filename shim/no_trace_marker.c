/* no_trace_marker.so: stops the graphics drivers from writing trace markers for this process.
 *
 * SteamOS builds Mesa with gpuvis support, leaves the kernel's trace buffer switched on and lets every
 * user write to it (/sys/kernel/tracing/trace_marker). Mesa then formats a line of text and makes a
 * write() system call at the start and at the end of every traced driver function. One of those is the
 * function behind each OpenGL draw call, and OpenMW makes a few thousand draw calls a frame: on the Steam
 * Frame this cost the driver's thread 13 of its 17 ms a frame and held the game at half the display rate.
 *
 * Mesa has no switch for it. It does give up quietly when it cannot open the marker file, so this
 * library, loaded with LD_PRELOAD, makes exactly that one open fail and passes every other open straight
 * to the kernel (not to the next library in the preload list: an open() hook loaded after this one does
 * not see the game's opens). The launcher written by setup.sh loads it; take that line out of the launcher to trace
 * the game with gpuvis.
 *
 * Build: cc -O2 -fPIC -shared -o no_trace_marker.so no_trace_marker.c   (scripts/build.sh does this)
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))

static int do_open(int dirfd, const char *path, int flags, mode_t mode)
{
    /* The file is refused by its name, wherever it is: the last part of the path, whole. */
    const char *name = path ? strrchr(path, '/') : NULL;
    name = name ? name + 1 : path;
    if (name && strcmp(name, "trace_marker") == 0) {
        errno = EACCES;
        return -1;
    }
    return (int)syscall(SYS_openat, dirfd, path, flags, mode);
}

/* The mode argument is only there when the flags ask for a file to be made. The test is glibc's own
 * (__OPEN_NEEDS_MODE): O_TMPFILE includes the O_DIRECTORY bit, so "any bit of it" would be wrong. */
#define MODE_FROM(last) \
    mode_t mode = 0; \
    if ((flags & O_CREAT) != 0 || (flags & __O_TMPFILE) == __O_TMPFILE) { \
        va_list ap; \
        va_start(ap, last); \
        mode = (mode_t)va_arg(ap, int); \
        va_end(ap); \
    }

EXPORT int open(const char *path, int flags, ...) { MODE_FROM(flags) return do_open(AT_FDCWD, path, flags, mode); }
EXPORT int open64(const char *path, int flags, ...) { MODE_FROM(flags) return do_open(AT_FDCWD, path, flags, mode); }
EXPORT int openat(int dirfd, const char *path, int flags, ...) { MODE_FROM(flags) return do_open(dirfd, path, flags, mode); }
EXPORT int openat64(int dirfd, const char *path, int flags, ...) { MODE_FROM(flags) return do_open(dirfd, path, flags, mode); }

/* What a fortified program calls when the compiler cannot see its flags. */
EXPORT int __open_2(const char *path, int flags) { return do_open(AT_FDCWD, path, flags, 0); }
EXPORT int __open64_2(const char *path, int flags) { return do_open(AT_FDCWD, path, flags, 0); }
EXPORT int __openat_2(int dirfd, const char *path, int flags) { return do_open(dirfd, path, flags, 0); }
EXPORT int __openat64_2(int dirfd, const char *path, int flags) { return do_open(dirfd, path, flags, 0); }
