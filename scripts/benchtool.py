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
  benchtool.py gputrace RUN_DIR [--window SECONDS]
      One run's GPU time per frame, render pass by render pass (a run with gputrace=1 in the matrix).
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


# --------------------------------------------------------------------------------------------- GPU trace
# The Vulkan driver (Mesa's Turnip) can write down what the GPU did, with the GPU's own clock: bench.sh asks
# for it with MESA_GPU_TRACES=print_csv when a run has gputrace=1. One line per event:
#     frame,batch,time_ns,event,name=value, name=value, ..., ctx=N
# A game frame is one submission (a batch of one context) that holds render passes. Its time runs from the
# start of its first render pass to the end of its last, so whatever else the GPU did in between (SteamVR's
# compositor takes turns with the game) is in it: the median is the game's own cost, the tail is not.
def _trace_params(text):
    return dict(item.split("=", 1) for item in text.split(", ") if "=" in item)


def parse_gpu_trace(path, detail=False):
    """The submissions of a trace that hold render passes: a list of {"passes": [...], "outside": {...}}.
    A pass is {"start", "end" (ms), "begin", "finish" (the driver's fields), "inner": {event: [count, ms]}}.
    Without detail only the passes' times and fields are read, which is several times faster."""
    subs, cur, open_events = {}, None, {}
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if not detail and "_render_pass," not in line:
                continue
            parts = line.rstrip("\n").split(",", 4)
            if len(parts) < 5 or not parts[0].isdigit() or not parts[2].isdigit():
                continue
            key = (parts[4].rsplit("ctx=", 1)[-1], parts[0], parts[1])
            t, event = int(parts[2]) / 1e6, parts[3]
            if event == "start_render_pass":
                cur = {"start": t, "begin": _trace_params(parts[4]), "inner": {}, "warnings": []}
                open_events = {}
            elif event == "end_render_pass":
                if cur is not None:
                    cur["end"], cur["finish"] = t, _trace_params(parts[4])
                    subs.setdefault(key, {"passes": [], "outside": {}, "open": {}})["passes"].append(cur)
                cur, open_events = None, {}
            elif not detail or event.endswith("_cmd_buffer"):
                continue
            elif event.startswith("warning_") and cur is not None:
                cur["warnings"].append(_trace_params(parts[4]).get("reason", event[8:]))
            elif event.startswith("start_"):
                where = open_events if cur is not None else subs.setdefault(key, {"passes": [], "outside": {}, "open": {}})["open"]
                where.setdefault(event[6:], []).append(t)
            elif event.startswith("end_"):
                sub = subs.get(key)
                where, total = (open_events, cur["inner"]) if cur is not None else (sub["open"], sub["outside"]) if sub else ({}, {})
                if where.get(event[4:]):
                    entry = total.setdefault(event[4:], [0, 0.0])
                    entry[0] += 1
                    entry[1] += t - where[event[4:]].pop(0)
    return [s for s in subs.values() if s["passes"]]


def gpu_frames(path, window, detail=False):
    """The frames of the measured part: those that begin in the last 'window' seconds of the record, less the
    2 s in which the game quits. Oldest first."""
    subs = parse_gpu_trace(path, detail)
    if not subs:
        return []
    end = max(s["passes"][-1]["end"] for s in subs) - 2000.0
    chosen = [s for s in subs if end - 1000.0 * window <= s["passes"][0]["start"] <= end]
    return sorted(chosen, key=lambda s: s["passes"][0]["start"])


def gpu_frame_ms(frame):
    return frame["passes"][-1]["end"] - frame["passes"][0]["start"]


def print_gpu_trace(run_dir, window):
    path = os.path.join(run_dir, "gpu-trace.csv")
    if not os.path.exists(path):
        sys.exit("no gpu-trace.csv in %s: give the run gputrace=1 in the matrix's environment column" % run_dir)
    frames = gpu_frames(path, window, detail=True)
    if not frames:
        sys.exit("no render passes in %s" % path)
    n = len(frames)
    times = sorted(gpu_frame_ms(f) for f in frames)
    seconds = (frames[-1]["passes"][0]["start"] - frames[0]["passes"][0]["start"]) / 1000.0
    print("GPU time of a frame over the last %d s: median %.2f ms, 95th percentile %.2f ms; %d frames%s, %d render passes in the usual one."
          % (window, statistics.median(times), times[min(n - 1, int(0.95 * n))], n,
             " (%.1f a second)" % ((n - 1) / seconds) if seconds > 0 else "", statistics.median(len(f["passes"]) for f in frames)))
    kinds, outside, untiled, lrz_off = {}, {}, {}, {}
    for f in frames:
        for name, (count, ms) in f["outside"].items():
            entry = outside.setdefault(name, [0, 0.0])
            entry[0] += count
            entry[1] += ms
        for p in f["passes"]:
            b, e = p["begin"], p["finish"]
            tiled = e.get("tiledRender") == "true"
            key = ("%sx%s" % (b.get("width", "?"), b.get("height", "?")), b.get("maxSamples", "?"), b.get("attachment_count", "?"),
                   "%s/%s/%s" % (b.get("clearCPP", "?"), b.get("loadCPP", "?"), b.get("storeCPP", "?")),
                   "tiled" if tiled else "direct", b.get("numberOfBins", "?") if tiled else "-")
            k = kinds.setdefault(key, {"passes": 0, "ms": 0.0, "draws": 0, "inner": {}})
            k["passes"] += 1
            k["ms"] += p["end"] - p["start"]
            k["draws"] += int(e.get("drawCount", 0) or 0)
            for name, (count, ms) in p["inner"].items():
                k["inner"][name] = k["inner"].get(name, 0.0) + ms
            if not tiled and e.get("forceRenderModeReason"):
                untiled[e["forceRenderModeReason"]] = untiled.get(e["forceRenderModeReason"], 0) + 1
            for reason in {e.get("lrzDisableReason"), e.get("lrzWriteDisableReason")} - {None, ""}:
                lrz_off[reason] = lrz_off.get(reason, 0) + 1
    total = sum(k["ms"] for k in kinds.values()) or 1.0
    table = [["share", "ms", "passes", "draws", "size", "samples", "targets", "clear/load/store", "mode", "tiles", "of which, in ms"]]
    for key, k in sorted(kinds.items(), key=lambda kv: -kv[1]["ms"]):
        inner = ", ".join("%s %.2f" % (name, ms / n) for name, ms in sorted(k["inner"].items(), key=lambda x: -x[1]) if ms / n >= 0.005)
        table.append(["%.0f%%" % (100.0 * k["ms"] / total), "%.2f" % (k["ms"] / n), "%.1f" % (k["passes"] / n),
                      "%.0f" % (k["draws"] / n), key[0], key[1], key[2], key[3], key[4], key[5], inner])
    widths = [max(len(row[i]) for row in table) for i in range(len(table[0]) - 1)]
    print()
    print("Render passes by kind, a frame (a pass's size, samples, number of targets, bytes per pixel cleared/loaded/stored):")
    for row in table:
        print("  " + "  ".join(cell.rjust(w) for cell, w in zip(row, widths)) + "  " + row[-1])
    print()
    if outside:
        print("Between the passes, a frame: " + ", ".join("%s %.1f (%.2f ms)" % (name, count / n, ms / n)
                                                          for name, (count, ms) in sorted(outside.items(), key=lambda x: -x[1][0])))
    for title, reasons in (("Passes the driver drew directly, not in tiles, and its reason, a frame", untiled),
                           ("Passes in which the driver gave up its coarse depth test (LRZ), and its reason, a frame", lrz_off)):
        if reasons:
            print("%s: %s" % (title, ", ".join('"%s" %.1f' % (reason, count / n) for reason, count in sorted(reasons.items(), key=lambda x: -x[1]))))
    print()
    print("mode: tiled = drawn tile by tile in the GPU's own memory (binning_ib sorts the triangles into the tiles,")
    print("draw_ib_gmem draws them; a clear, a load or a store is per tile); direct = drawn straight into the image")
    print("(draw_ib_sysmem). Times are the GPU's own; the names are the driver's (Mesa, Turnip).")


def summarise_run(run_dir, window):
    row = {"label": os.path.basename(run_dir.rstrip("/"))}
    trace = os.path.join(run_dir, "gpu-trace.csv")
    if os.path.exists(trace):
        times = [gpu_frame_ms(f) for f in gpu_frames(trace, window)]
        if times:
            row["gpu_frame_ms"] = statistics.median(times)
    try:    # SteamVR's counters before and after the measured part
        before = parse_vrstats(os.path.join(run_dir, "vrstats.start"))
        after = parse_vrstats(os.path.join(run_dir, "vrstats.end"))
        if before["pid"] == after["pid"] and after["presents"] > before["presents"]:
            row["reproj%"] = 100.0 * (after["reprojected"] - before["reprojected"]) / (after["presents"] - before["presents"])
            row["dropped"] = after["dropped"] - before["dropped"]
            if "scene_gpu_ms" in after:
                row["gpu_scene_ms"] = after["scene_gpu_ms"]
    except (OSError, ValueError, KeyError):
        pass
    block = os.path.join(run_dir, "steamvr.txt")
    if os.path.exists(block):
        session = parse_steamvr_block(open(block, encoding="utf-8", errors="replace").read())
        row.update((k, v) for k, v in session.items() if k != "dropped")   # "dropped" is the measured part's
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
            ("reproj%", "%.0f"), ("dropped", "%d"), ("gpu_frame_ms", "%.2f"), ("gpu_scene_ms", "%.1f"), ("frame_ms", "%.1f"), ("frame_p95_ms", "%.1f"), ("late%", "%.0f"),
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
    print("part, and dropped: the refreshes for which it had no picture at all; gpu_scene_ms: a GPU time SteamVR")
    print("reports for the game's frames at the end of it (all from tools/vrstats; it is not the whole frame). gpu_frame_ms: what the GPU spent on a frame, first render")
    print("pass to last, by the driver's own record (runs with gputrace=1; 'benchtool.py gputrace RUN_DIR' breaks")
    print("it down). From the engine's own statistics over the last %d s of each run: fps (frames per second)," % window)
    print("late% (the share of frames that took more than one and a half refreshes), and medians for frame, update,")
    print("cull, draw, gpu_engine and the rest. cpu_ms, gpu_ms, reproj_session%: SteamVR's averages over the whole")
    print("session, loading included. focused=NO means the headset was not worn: disregard that run.")
    print("thr_*: CPU milliseconds per frame over the measured part: the main thread, the three busiest other")
    print("threads, and all threads together; busiest%: how much of one core the busiest thread used. Waiting")
    print("is not counted, so these compare configurations even when SteamVR holds them all at one frame rate")
    print("('benchtool.py threads RUN_DIR' names the threads).")
    # A game that shows a pop-up "in the void", a menu over nothing or a loading screen still delivers its
    # frames, and very cheap ones: a whole series once measured the tutorial pop-up. The engine's culling
    # time gives it away.
    for r in rows:
        if r.get("cull_ms") is not None and r["cull_ms"] < 0.3:
            print("note: %s: %.1f ms a frame of culling: no world was on screen (a pop-up, a menu, a loading screen?)."
                  " Disregard that run." % (r["label"], r["cull_ms"]))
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
    elif len(argv) >= 3 and argv[1] in ("report", "threads", "gputrace"):
        window = int(argv[argv.index("--window") + 1]) if "--window" in argv else 40
        {"report": report, "threads": print_threads, "gputrace": print_gpu_trace}[argv[1]](argv[2], window)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
