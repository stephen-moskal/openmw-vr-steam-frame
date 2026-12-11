#!/usr/bin/env python3
"""Helpers for scripts/bench.sh. Each subcommand does one small thing and can be used alone.

  benchtool.py settings SETTINGS_CFG 'Section/key=value; Section/key=value'
      Set values in an OpenMW settings.cfg (the section is created if it is missing).
  benchtool.py gameid SHORTCUTS_VDF LAUNCHER
      Print the Steam game id of the non-Steam shortcut that runs LAUNCHER (for steam://rungameid/<id>).
  benchtool.py snapshot PID [--proc DIR]
      Print the CPU time each thread of a process has used so far (two of these bracket a measurement).
  benchtool.py report BENCH_DIR [--window SECONDS]
      Summarise the runs under BENCH_DIR (one directory per run, as bench.sh leaves them).
  benchtool.py threads RUN_DIR [--window SECONDS]
      One run's CPU time per frame, thread by thread.
"""
import os
import re
import statistics
import struct
import sys
import time


# ---------------------------------------------------------------------------------------------- settings
def apply_settings(path, overrides):
    """overrides: 'Section/key=value; ...'. Existing keys are replaced, new ones added under their section."""
    lines = open(path, encoding="utf-8").read().split("\n") if os.path.exists(path) else []
    while lines and lines[-1] == "":
        lines.pop()
    for item in [o.strip() for o in overrides.split(";") if o.strip()]:
        m = re.fullmatch(r"([^/]+)/([^=]+)=(.*)", item)
        if not m:
            sys.exit("bad settings override %r (want Section/key=value)" % item)
        section, key, value = (s.strip() for s in m.groups())
        header = "[%s]" % section
        try:
            start = lines.index(header)
        except ValueError:
            lines += ["", header, "%s = %s" % (key, value)]
            continue
        end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("[")), len(lines))
        for i in range(start + 1, end):
            if re.match(r"\s*%s\s*=" % re.escape(key), lines[i]):
                lines[i] = "%s = %s" % (key, value)
                break
        else:
            lines.insert(start + 1, "%s = %s" % (key, value))
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


# ---------------------------------------------------------------------------------------------- game id
def game_id(shortcuts_vdf, launcher):
    """Steam stores non-Steam shortcuts in a binary VDF: each entry has '\\x02appid\\0' + 4 bytes and
    '\\x01Exe\\0' + the quoted command. The id Steam launches by is (appid << 32) | 0x02000000."""
    data = open(shortcuts_vdf, "rb").read()
    needle = ('"%s"' % launcher).encode()
    for m in re.finditer(rb"\x02appid\x00(....)", data, re.S | re.I):
        nxt = re.search(rb"\x02appid\x00", data[m.end():], re.I)
        entry = data[m.start(): m.end() + nxt.start()] if nxt else data[m.start():]
        if needle in entry:
            appid = struct.unpack("<I", m.group(1))[0]
            return (appid << 32) | 0x02000000
    sys.exit("no Steam shortcut runs %s (run setup.sh first)" % launcher)


# ---------------------------------------------------------------------------------------------- threads
def thread_snapshot(pid, proc="/proc"):
    """Text: a first line 'time <s> ticks_per_second <n> pid <pid>', then '<tid> <user> <system> <name>' for
    each thread: its CPU time so far in ticks, in its own code and in the kernel. The name sits in brackets
    in the stat line and may itself hold spaces and brackets, so the numbers are counted from the last
    closing bracket."""
    task = os.path.join(proc, str(pid), "task")
    lines = ["time %.3f ticks_per_second %d pid %d" % (time.monotonic(), os.sysconf("SC_CLK_TCK"), pid)]
    for tid in sorted(os.listdir(task), key=int):
        try:
            stat = open(os.path.join(task, tid, "stat"), encoding="utf-8", errors="replace").read()
            fields = stat[stat.rindex(")") + 1:].split()
            lines.append("%s %d %d %s" % (tid, int(fields[11]), int(fields[12]), stat[stat.index("(") + 1: stat.rindex(")")]))
        except (OSError, ValueError, IndexError):
            continue        # the thread ended between the listing and the read
    return "\n".join(lines) + "\n"


def parse_thread_snapshot(path):
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    head = lines[0].split()
    info = dict(zip(head[0::2], head[1::2]))
    threads = {}
    for line in lines[1:]:
        tid, user, system, name = (line.split(" ", 3) + [""])[:4]
        threads[int(tid)] = (int(user), int(system), name)
    return float(info["time"]), float(info["ticks_per_second"]), int(info["pid"]), threads


def thread_cpu(run_dir):
    """CPU seconds each thread used between the run's two snapshots: (wall seconds, [(tid, name, seconds,
    is_main, seconds of those in the kernel)], busiest first). A thread born in between counts from zero;
    one that ended is left out."""
    try:
        t0, tps, pid, before = parse_thread_snapshot(os.path.join(run_dir, "threads.start"))
        t1, _, _, after = parse_thread_snapshot(os.path.join(run_dir, "threads.end"))
    except (OSError, ValueError, KeyError, IndexError):
        return None
    if t1 <= t0:
        return None
    used = []
    for tid, (user, system, name) in after.items():
        user0, system0, _ = before.get(tid, (0, 0, ""))
        used.append((tid, name, (user - user0 + system - system0) / tps, tid == pid, (system - system0) / tps))
    return t1 - t0, sorted(used, key=lambda u: -u[2])


def print_threads(run_dir, window):
    row, cpu = summarise_run(run_dir, window), thread_cpu(run_dir)
    if not cpu or not row.get("rate"):
        sys.exit("%s has no thread snapshots or no frame statistics" % run_dir)
    wall, used = cpu
    per_frame = 1000.0 / (wall * row["rate"])
    print("%-8s %9s %9s %7s  %s" % ("thread", "ms/frame", "in kernel", "%core", "name"))
    for tid, name, seconds, is_main, kernel in used:
        if seconds > 0:
            print("%-8d %9.1f %9.1f %7.0f  %s%s" % (tid, seconds * per_frame, kernel * per_frame, 100.0 * seconds / wall,
                                                     name, " (main)" if is_main else ""))
    print()
    print("CPU time between the two snapshots (%.1f s, %.1f frames a second); 'in kernel' is the part of" % (wall, row["rate"]))
    print("ms/frame spent in system calls. Time a thread spends waiting is not counted, so these do not change")
    print("with how the frames are paced.")


# ---------------------------------------------------------------------------------------------- report
def parse_osg_stats(path):
    """Returns a list of frames; each frame is {key: seconds}. Camera blocks are merged into their frame
    (keys of a second camera get a ' #2' suffix)."""
    frames, current, cameras = [], None, 0
    for line in open(path, encoding="utf-8", errors="replace"):
        if line.startswith("Stats Viewer FrameNumber"):
            current, cameras = {}, 0
            frames.append(current)
        elif line.startswith("Stats Camera FrameNumber"):
            cameras += 1
        elif current is not None and "\t" in line:
            key, _, value = line.strip().rpartition("\t")
            try:
                current[key.strip() + (" #%d" % cameras if cameras > 1 else "")] = float(value)
            except ValueError:
                pass
    return frames


def parse_steamvr_block(text):
    """The compositor's per-session summary: presents, reprojected, average application CPU and GPU ms."""
    out = {}
    m = re.search(r"Total\.+\s+(\d+) presents\.\s+(\d+) dropped\.\s+(\d+) reprojected", text)
    if m:
        out["presents"], out["dropped"], out["reprojected"] = (int(g) for g in m.groups())
    m = re.search(r"FPS Average Target (\d+)\s+ApplicationTime CPU: ([\d.]+)ms / GPU: ([\d.]+)ms", text)
    if m:
        out["target_hz"], out["cpu_ms"], out["gpu_ms"] = int(m.group(1)), float(m.group(2)), float(m.group(3))
    return out


ENGINE_KEYS = [  # label, stats key
    ("frame", "Frame duration"),
    ("update", "Update traversal time taken"),
    ("cull", "Cull traversal time taken"),
    ("draw", "Draw traversal time taken"),
    ("gpu_engine", "GPU draw time taken"),
    ("mech", "mechanics_time_taken"),
    ("phys", "physics_time_taken"),
    ("world", "world_time_taken"),
    ("lua", "lua_time_taken"),
    ("luasync", "luasyncupdate_time_taken"),
    ("script", "script_time_taken"),
    ("gui", "gui_time_taken"),
    ("input", "input_time_taken"),
]


def parse_vrstats(path):
    """What tools/vrstats printed: 'name value' pairs on two lines, as one dictionary of numbers."""
    words = open(path, encoding="utf-8", errors="replace").read().split()
    return {name: float(value) for name, value in zip(words[0::2], words[1::2])}


def summarise_run(run_dir, window):
    row = {"label": os.path.basename(run_dir.rstrip("/"))}
    try:    # SteamVR's counters before and after the measured part
        before = parse_vrstats(os.path.join(run_dir, "vrstats.start"))
        after = parse_vrstats(os.path.join(run_dir, "vrstats.end"))
        if before["pid"] == after["pid"] and after["presents"] > before["presents"]:
            row["reproj%"] = 100.0 * (after["reprojected"] - before["reprojected"]) / (after["presents"] - before["presents"])
            if "scene_gpu_ms" in after:
                row["gpu_scene_ms"] = after["scene_gpu_ms"]
    except (OSError, ValueError, KeyError):
        pass
    block = os.path.join(run_dir, "steamvr.txt")
    if os.path.exists(block):
        row.update(parse_steamvr_block(open(block, encoding="utf-8", errors="replace").read()))
    log = os.path.join(run_dir, "openmw.log")
    if os.path.exists(log):
        text = open(log, encoding="utf-8", errors="replace").read()
        row["focused"] = "->XR_SESSION_STATE_FOCUSED" in text
        m = re.search(r"Creating swapchain with dimensions Width=(\d+) Heigh=(\d+)", text)
        if m:
            row["eye"] = "%sx%s" % m.groups()
    stats = os.path.join(run_dir, "frames.osgstats")
    if os.path.exists(stats):
        frames = [f for f in parse_osg_stats(stats) if "Reference time" in f and "Frame duration" in f]
        if frames:
            end = frames[-1]["Reference time"] - 2.0            # the last frames belong to the quit
            chosen = [f for f in frames if end - window <= f["Reference time"] <= end]
            row["frames"] = len(chosen)
            for label, key in ENGINE_KEYS:
                values = [f[key] * 1000.0 for f in chosen if key in f]
                if values:
                    row[label + "_ms"] = statistics.median(values)
            durations = sorted(f["Frame duration"] * 1000.0 for f in chosen)
            if durations:
                row["frame_p95_ms"] = durations[min(len(durations) - 1, int(0.95 * len(durations)))]
                row["fps"] = row["rate"] = 1000.0 * len(durations) / sum(durations)
                if row.get("target_hz"):       # frames that took more than one and a half display refreshes
                    row["late%"] = 100.0 * sum(d > 1500.0 / row["target_hz"] for d in durations) / len(durations)
    cpu = thread_cpu(run_dir)
    if cpu and row.get("rate"):
        wall, used = cpu
        per_frame = lambda seconds: 1000.0 * seconds / (wall * row["rate"])
        others = [u for u in used if not u[3]]
        row["thr_main"] = per_frame(sum(u[2] for u in used if u[3]))
        for i, u in enumerate(others[:3]):
            row["thr_%d" % (i + 1)] = per_frame(u[2])
        row["thr_all"] = per_frame(sum(u[2] for u in used))
        row["busiest%"] = 100.0 * used[0][2] / wall
    return row


def report(bench_dir, window):
    runs = sorted(d for d in (os.path.join(bench_dir, n) for n in os.listdir(bench_dir)) if os.path.isdir(d))
    rows = [summarise_run(d, window) for d in runs]
    cols = [("label", "%s"), ("focused", "%s"), ("eye", "%s"), ("target_hz", "%d"), ("fps", "%.1f"),
            ("reproj%", "%.0f"), ("gpu_scene_ms", "%.1f"), ("frame_ms", "%.1f"), ("frame_p95_ms", "%.1f"), ("late%", "%.0f"),
            ("cpu_ms", "%.1f"), ("gpu_ms", "%.1f"),
            ("reproj_session%", "%.0f"), ("thr_main", "%.1f"), ("thr_1", "%.1f"), ("thr_2", "%.1f"), ("thr_3", "%.1f"),
            ("thr_all", "%.1f"), ("busiest%", "%.0f"), ("update_ms", "%.1f"), ("cull_ms", "%.1f"),
            ("draw_ms", "%.1f"), ("gpu_engine_ms", "%.1f"), ("mech_ms", "%.2f"), ("phys_ms", "%.2f"), ("world_ms", "%.2f"),
            ("lua_ms", "%.2f"), ("gui_ms", "%.2f"), ("frames", "%d")]
    for r in rows:
        if r.get("presents"):
            r["reproj_session%"] = 100.0 * r["reprojected"] / r["presents"]
    table = [[c for c, _ in cols]]
    for r in rows:
        line = []
        for c, fmt in cols:
            v = r.get(c)
            line.append("-" if v is None else (fmt % v if not isinstance(v, bool) else ("yes" if v else "NO")))
        table.append(line)
    widths = [max(len(row[i]) for row in table) for i in range(len(cols))]
    for row in table:
        print("  ".join(cell.ljust(w) if i == 0 else cell.rjust(w) for i, (cell, w) in enumerate(zip(row, widths))))
    print()
    print("reproj%: the share of display refreshes SteamVR filled with a reprojected frame during the measured")
    print("part; gpu_scene_ms: the GPU time of the game's frames as SteamVR timed them at the end of it (both from")
    print("tools/vrstats). From the engine's own statistics over the last %d s of each run: fps (frames per second)," % window)
    print("late% (the share of frames that took more than one and a half refreshes), and medians for frame, update,")
    print("cull, draw, gpu_engine and the rest. cpu_ms, gpu_ms, reproj_session%: SteamVR's averages over the whole")
    print("session, loading included. focused=NO means the headset was not worn: disregard that run.")
    print("thr_*: CPU milliseconds per frame over the measured part: the main thread, the three busiest other")
    print("threads, and all threads together; busiest%: how much of one core the busiest thread used. Waiting")
    print("is not counted, so these compare configurations even when SteamVR holds them all at one frame rate")
    print("('benchtool.py threads RUN_DIR' names the threads).")
    return rows


def main(argv):
    if len(argv) >= 4 and argv[1] == "settings":
        apply_settings(argv[2], argv[3])
    elif len(argv) == 4 and argv[1] == "gameid":
        print(game_id(argv[2], argv[3]))
    elif len(argv) >= 3 and argv[1] == "snapshot":
        try:
            sys.stdout.write(thread_snapshot(int(argv[2]), argv[argv.index("--proc") + 1] if "--proc" in argv else "/proc"))
        except (OSError, ValueError) as e:
            sys.exit("no such process: %s" % e)
    elif len(argv) >= 3 and argv[1] in ("report", "threads"):
        window = int(argv[argv.index("--window") + 1]) if "--window" in argv else 40
        (report if argv[1] == "report" else print_threads)(argv[2], window)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
