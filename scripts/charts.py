#!/usr/bin/env python3
"""Draws the charts in README.md and docs/PERFORMANCE.md as SVG files under docs/images, each in a light
and a dark version (GitHub shows the one that matches the reader's theme).

  scripts/charts.py            writes docs/images/chart-*.svg

The numbers are the measurements of 2026-12-11 and 12 recorded in docs/PERFORMANCE.md (bench series 04,
08, 10 and 20 to 23, and the check of the installed 1.2.0 package); they are written out below, so the
charts change only when this file does. No dependencies beyond Python 3.
"""
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "images")
FONT = 'system-ui, -apple-system, "Segoe UI", Helvetica, Arial, sans-serif'

THEMES = {
    "light": dict(surface="#ffffff", border="#e7e7e7", ink="#191919", ink2="#666666", grid="#e7e7e7", axis="#c2c2c2",
                  blue="#257de0", blue_soft="#84b9f3", track="#cce3fd", orange="#f47230"),
    "dark": dict(surface="#191919", border="#303030", ink="#efefef", ink2="#9c9c9c", grid="#303030", axis="#474747",
                 blue="#338ced", blue_soft="#1757ac", track="#0e3d7e", orange="#e76624"),
}


class Svg:
    def __init__(self, width, height, theme, title, subtitle, description):
        self.t, self.w, self.h = THEMES[theme], width, height
        self.parts = [
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d" role="img" '
            'aria-label="%s" font-family=\'%s\'>' % (width, height, width, height, esc(description), FONT),
            "<title>%s</title>" % esc(title),
            "<desc>%s</desc>" % esc(description),
            '<rect x="0.5" y="0.5" width="%d" height="%d" rx="8" fill="%s" stroke="%s"/>'
            % (width - 1, height - 1, self.t["surface"], self.t["border"]),
        ]
        self.text(24, 34, title, size=15, weight=600)
        for i, line in enumerate(subtitle):
            self.text(24, 54 + 17 * i, line, size=12, color="ink2")

    def text(self, x, y, s, size=12, color="ink", anchor="start", weight=400):
        self.parts.append('<text x="%.1f" y="%.1f" font-size="%d" font-weight="%d" fill="%s" text-anchor="%s">%s</text>'
                          % (x, y, size, weight, self.t[color], anchor, esc(s)))

    def line(self, x1, y1, x2, y2, color="grid", width=1):
        self.parts.append('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="%s" stroke-linecap="round"/>'
                          % (x1, y1, x2, y2, self.t[color], width))

    def bar(self, x, y, length, thickness, color, both_ends=False):
        """A horizontal bar from a baseline at x: square at the baseline, 4 px rounded at the data end."""
        if length <= 0:
            return
        r = min(4.0, length, thickness / 2.0)
        if both_ends:
            self.parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="%s"/>'
                              % (x, y, length, thickness, r, self.t[color]))
            return
        self.parts.append('<path d="M%.1f %.1f h%.1f a%.1f %.1f 0 0 1 %.1f %.1f v%.1f a%.1f %.1f 0 0 1 %.1f %.1f h%.1f z" fill="%s"/>'
                          % (x, y, length - r, r, r, r, r, thickness - 2 * r, r, r, -r, r, -(length - r), self.t[color]))

    def dot(self, x, y, color, r=5):
        self.parts.append('<circle cx="%.1f" cy="%.1f" r="%d" fill="%s" stroke="%s" stroke-width="2"/>'
                          % (x, y, r, self.t[color], self.t["surface"]))

    def swatch(self, x, y, color, label, round_=False):
        """A legend entry; returns the x where the next one may start."""
        if round_:
            self.parts.append('<circle cx="%.1f" cy="%.1f" r="5" fill="%s"/>' % (x + 5, y - 4, self.t[color]))
        else:
            self.parts.append('<rect x="%.1f" y="%.1f" width="10" height="10" rx="2" fill="%s"/>' % (x, y - 9, self.t[color]))
        self.text(x + 16, y, label, color="ink2")
        return x + 16 + 6.4 * len(label) + 22

    def save(self, name, theme):
        path = os.path.join(OUT, "chart-%s-%s.svg" % (name, theme))
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(self.parts + ["</svg>"]) + "\n")
        return path


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


def frames_delivered(theme):
    """A meter per release: new frames a second out of the display's 72 refreshes, among the trees outside
    Pelagiad. 1.1.0: the binaries of 1.2.0 run as 1.1.0 ran, 36 fps and 50% reprojected. 1.2.0: its
    installed package, 72 fps and 5%. 1.3.0: a build of its engine with its settings, as it ships, 72 fps
    and 1% in the worse of two runs (bench series 23); it draws 2160x2160 per eye, the others 1728x1728."""
    rows = [("Release 1.1.0", 36), ("Release 1.2.0", 68), ("Release 1.3.0", 71)]
    s = Svg(760, 251, theme, "New frames reaching the display each second",
            ["Pelagiad test scene on a 72 Hz display. SteamVR fills in the refreshes the game misses by",
             "showing the previous frame again, reprojected. Releases 1.1.0 and 1.2.0 drew 1728×1728 per",
             "eye; release 1.3.0 draws 2160×2160, half as many pixels again."],
            "Release 1.1.0 delivered 36 new frames a second out of the display's 72; release 1.2.0 delivers 68; "
            "release 1.3.0 delivers 71 while drawing 2160×2160 per eye, where the others drew 1728×1728.")
    x0, x1, y = 136, 690, 115
    scale = (x1 - x0) / 72.0
    for i, (name, value) in enumerate(rows):
        top = y + 30 * i
        s.text(24, top + 11, name)
        s.bar(x0, top, x1 - x0, 14, "track")
        s.bar(x0, top, value * scale, 14, "blue")
        s.text(x1 + 14, top + 12, str(value), size=14, weight=600)
    base = y + 30 * len(rows) + 2
    for tick in (0, 18, 36, 54, 72):
        s.text(x0 + tick * scale, base + 14, str(tick), size=11, color="ink2", anchor="middle")
    s.text(x1, base + 34, "new frames per second, of the 72 the display shows", size=11, color="ink2", anchor="end")
    return s.save("frames-delivered", theme)


def cpu_per_thread(theme):
    """Before and after per thread: CPU milliseconds per frame with the trace markers on and off (bench
    series 04, Pelagiad), against the length of one refresh at 72 Hz."""
    rows = [("Mesa driver thread", 17.1, 4.4), ("Mesa OpenGL thread", 7.4, 4.3),
            ("Game, main thread", 7.2, 7.0), ("Game, draw thread", 6.3, 5.4)]
    s = Svg(760, 300, theme, "CPU time per frame, by thread",
            ["A frame passes through these four threads in turn, so the slowest sets the pace. With the trace",
             "markers on, the driver thread needed longer than one refresh of the display."],
            "With the trace markers on, Mesa's driver thread used 17.1 ms of CPU per frame, more than the 13.9 ms of "
            "one refresh at 72 Hz; with them off it uses 4.4 ms. The other three threads changed little.")
    x0, x1, y = 170, 716, 128
    scale = (x1 - x0) / 18.0
    legend = s.swatch(24, 96, "blue_soft", "Trace markers on (release 1.1.0)", round_=True)
    s.swatch(legend, 96, "blue", "Off (release 1.2.0)", round_=True)
    bottom = y + 30 * len(rows) - 6
    for tick in range(0, 19, 3):
        s.line(x0 + tick * scale, y - 12, x0 + tick * scale, bottom, "grid")
        s.text(x0 + tick * scale, bottom + 16, str(tick), size=11, color="ink2", anchor="middle")
    s.text(x1, bottom + 34, "milliseconds of CPU per frame", size=11, color="ink2", anchor="end")
    limit = x0 + 13.9 * scale
    s.line(limit, y - 26, limit, bottom, "axis")
    s.text(limit + 6, y - 17, "one refresh: 13.9 ms", size=11, color="ink2")
    for i, (name, before, after) in enumerate(rows):
        cy = y + 30 * i
        s.text(24, cy + 4, name)
        s.line(x0 + after * scale, cy, x0 + before * scale, cy, "blue_soft", 2)
        s.dot(x0 + before * scale, cy, "blue_soft")
        s.dot(x0 + after * scale, cy, "blue")
        if i == 0:      # the row the chart is about carries its numbers; the axis carries the rest
            s.text(x0 + before * scale + 11, cy + 4, "%.1f" % before, weight=600)
            s.text(x0 + after * scale - 11, cy + 4, "%.1f" % after, weight=600, anchor="end")
    return s.save("cpu-per-thread", theme)


def reprojection_by_rate(theme):
    """Two bars per place: the share of refreshes SteamVR filled with a reprojected frame at 72 and at 90 Hz
    (release configuration, Performance mode). Open country from bench series 08 (the trees outside
    Pelagiad are the mean of two runs each: 4 and 4%, 14 and 28%); the two towns from series 10."""
    rows = [("Trees outside Pelagiad", 4, 21), ("Shore at Seyda Neen", 0, 17), ("Hillside outside Balmora", 0, 37),
            ("Balmora, riverside street", 1, 7), ("Vivec, top of a canton", 0, 1)]
    s = Svg(760, 366, theme, "Frames SteamVR had to fill in, by place and display rate",
            ["Share of display refreshes shown with a reprojected frame. Release 1.2.0 settings, Performance",
             "mode, 1728×1728 per eye. Lower is better."],
            "At 72 Hz SteamVR filled in between 0% and 4% of the frames in five places; at 90 Hz it filled in 21% "
            "among the trees outside Pelagiad, 17% on the shore at Seyda Neen, 37% on a hillside outside Balmora, "
            "7% on Balmora's riverside street and 1% on a Vivec canton.")
    x0, x1, y = 196, 700, 126
    scale = (x1 - x0) / 40.0
    legend = s.swatch(24, 96, "blue", "72 Hz (SteamVR's default)")
    s.swatch(legend, 96, "orange", "90 Hz")
    bottom = y + 44 * len(rows) - 8
    for tick in range(0, 41, 10):
        s.line(x0 + tick * scale, y - 10, x0 + tick * scale, bottom, "axis" if tick == 0 else "grid")
        s.text(x0 + tick * scale, bottom + 16, "%d%%" % tick, size=11, color="ink2", anchor="middle")
    for i, (name, at72, at90) in enumerate(rows):
        top = y + 44 * i
        s.text(24, top + 17, name)
        for j, (value, color) in enumerate(((at72, "blue"), (at90, "orange"))):
            bar_top = top + 14 * j      # 12 px bars, a 2 px gap between the pair
            s.bar(x0, bar_top, value * scale, 12, color)
            s.text(x0 + value * scale + 7, bar_top + 10, "%d%%" % value, size=11)
    return s.save("reprojection-by-rate", theme)


def gpu_frame_time(theme):
    """One bar per step of 2026-12-12: what a frame costs the GPU among the trees outside Pelagiad at 72 Hz,
    from the graphics driver's own record (bench series 20, 21 and 23). The first three bars are at
    1920x1920 per eye, the last at the panels' 2160x2160, which is what release 1.3.0 ships. The line marks
    where SteamVR starts to fill in frames: 3-5% of them at 8.7 ms, 13-43% at 9.2 to 9.5 ms."""
    rows = [("Before", 8.7, "blue_soft"), ("Two idle passes removed", 8.0, "blue_soft"),
            ("The driver draws the scene directly", 5.9, "blue_soft"), ("The same at 2160×2160", 6.8, "blue")]
    s = Svg(760, 292, theme, "GPU time of a frame, among the trees outside Pelagiad",
            ["What the game's drawing costs the GPU per frame at 72 Hz, by the graphics driver's own record.",
             "Lower is better."],
            "Among the trees outside Pelagiad a frame took the GPU 8.7 ms at 1920×1920 per eye; 8.0 ms with two "
            "idle passes removed; 5.9 ms with the driver drawing the scene directly; and 6.8 ms at the panels' "
            "own 2160×2160, as release 1.3.0 ships. Beyond about 9 ms SteamVR has to fill in frames.")
    x0, x1, y = 258, 706, 134
    scale = (x1 - x0) / 10.0
    legend = s.swatch(24, 100, "blue_soft", "1920×1920 per eye")
    s.swatch(legend, 100, "blue", "2160×2160, the panels' own (release 1.3.0)")
    bottom = y + 30 * len(rows) - 8
    for tick in range(0, 11, 2):
        s.line(x0 + tick * scale, y - 10, x0 + tick * scale, bottom, "axis" if tick == 0 else "grid")
        s.text(x0 + tick * scale, bottom + 16, str(tick), size=11, color="ink2", anchor="middle")
    s.text(x1, bottom + 34, "milliseconds of GPU time per frame", size=11, color="ink2", anchor="end")
    limit = x0 + 9.0 * scale
    s.line(limit, y - 22, limit, bottom, "axis")
    s.text(limit - 6, y - 14, "about 9 ms: beyond this, frames arrive late", size=11, color="ink2", anchor="end")
    for i, (name, value, color) in enumerate(rows):
        top = y + 30 * i
        s.text(24, top + 11, name)
        s.bar(x0, top, value * scale, 14, color)
        label_x = x0 + value * scale + 8
        if limit - 30 < label_x < limit + 4:       # a value that would sit on the 9 ms line goes past it
            label_x = limit + 7
        s.text(label_x, top + 12, "%.1f" % value, size=12, weight=600)
    return s.save("gpu-frame-time", theme)


if __name__ == "__main__":
    for theme in THEMES:
        for chart in (frames_delivered, cpu_per_thread, reprojection_by_rate, gpu_frame_time):
            print(os.path.relpath(chart(theme)))
