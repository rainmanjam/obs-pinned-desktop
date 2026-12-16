"""Decode three independent OBS video regions and validate their boundaries against Quartz."""

from pathlib import Path
import csv
from itertools import groupby
import json
import sys

import cv2
import numpy as np

if not __debug__:
    raise SystemExit("Run with assertions enabled.")
root = Path(__file__).resolve().parents[2]
live_run = len(sys.argv) > 1
folder = root / "build" / "multi-obs" if live_run else root / "docs" / "verification" / "Desktop-3"
path = Path(sys.argv[1]) if live_run else folder / "Center-Multi-Window.mp4"
if live_run:
    assert (folder / "finish").read_text().strip() == "Finished"
meta = json.loads((folder / "layout.json").read_text())
assert [int(meta["original_desktops"][n - 1]) for n in (3, 5)] == [meta["source"], meta["destination"]]
assert "Regular Desktop 5 active" in (folder / "desktop.log").read_text()
assert "Returned to Desktop 3" in (folder / "clock.log").read_text()
assert len(set(meta["ids"])) == 3
with (folder / "activity.csv").open() as f:
    states = {
        int(row["tick"]): {k: int(v) for k, v in row.items() if k != "uptime"} for row in csv.DictReader(f)
    }
video = cv2.VideoCapture(str(path))
assert video.isOpened() and abs(video.get(cv2.CAP_PROP_FPS) - 30) < 0.01
fps = 30
assert meta["size"] == [2560, 1440]
bounds = [[int(v * 0.75) for v in meta["bounds"][str(id)]] for id in meta["ids"]]
colors = np.array([[192, 229, 73], [97, 175, 255], [255, 154, 174]])


def check(im, i):
    x, y, w, h = bounds[i]
    # Locate all four edges by scanning through the black margins into the colored frames.
    # The ten pixels inside the window contain an eight-pixel border and dark fill.
    strips = [
        im[y + 12 : y + h - 12, x - 10 : x + 10].mean(axis=0),
        im[y - 10 : y + 10, x + 12 : x + w - 12].mean(axis=1),
        im[y + 12 : y + h - 12, x + w - 10 : x + w + 10].mean(axis=0)[::-1],
        im[y + h - 10 : y + h + 10, x + 12 : x + w - 12].mean(axis=1)[::-1],
    ]
    edges = []
    for strip in strips:
        bright = np.flatnonzero(strip.mean(axis=1) > 90)
        assert len(bright) >= 6 and np.max(abs(strip[bright[2:6]].mean(axis=0) - colors[i])) < 32
        edges.append(int(bright[0]) - 10)
    window = im[y : y + h, x : x + w]
    code = window[h - 64 : h - 49, 48 : 48 + 16 * 24].reshape(15, 16, 24, 3)[:, :, 5:14].mean(axis=(0, 2, 3))
    assert np.all((code < 90) | (code > 170))
    tick = int("".join("1" if v > 130 else "0" for v in code), 2) - 900 * i
    state = states[tick]
    b, g, r = window[50:64, w - 254 : w - 244].mean(axis=(0, 1))
    active = 1 if g - r > 60 else (0 if r - g > 35 else -1)
    assert active == ((state["active_mask"] >> i) & 1), (i, tick, active, state)
    assert state["pinned_mask"] == 7 and state["center_mask"] == 7
    assert state["current"] == meta["source" if active else "destination"]
    return tick, active, edges


rows = []
previous = [None] * 3
changes = [0] * 3
while True:
    ok, im = video.read()
    if not ok:
        break
    assert im.shape[:2] == (1080, 1920)
    values = [check(im, i) for i in range(3)]
    # Measure the graphics too, masking out all clocks, state badges and codes.
    if all(active == 0 for _, active, _ in values):
        for i, (x, y, w, h) in enumerate(bounds):
            wim = im[y : y + h, x : x + w]
            if i == 0:
                chart = wim[140:700, 140:700, 1].copy()
                chart[200:360, 80:480] = 0
            else:
                chart = wim[88:300, 485:870, 1].copy()
            if previous[i] is not None and np.count_nonzero(cv2.absdiff(chart, previous[i]) > 60) > 50:
                changes[i] += 1
            previous[i] = chart
    frames = len(rows)
    rows.append(
        (frames, *[v[0] for v in values], *[v[1] for v in values], *[max(map(abs, v[2])) for v in values])
    )
video.release()
assert len(rows) > 450
hidden = [r[0] for r in rows if r[4:7] == (0, 0, 0)]
start = hidden[0]
end = hidden[-1] + 1
assert hidden == list(range(start, end)) and len(hidden) >= 300
assert rows[0][4:7] == rows[-1][4:7] == (1, 1, 1)
report = dict(
    frames=len(rows),
    fps=fps,
    display=meta["display"],
    source=meta["source"],
    destination=meta["destination"],
    away_start=round(start / fps, 3),
    away_end=round(end / fps, 3),
    away_seconds=round(len(hidden) / fps, 3),
    away_frames=len(hidden),
    windows=[],
)
for i, name in enumerate(["Orbit", "Signal", "Levels"]):
    all_ticks = [row[i + 1] for row in rows]
    assert all_ticks == sorted(all_ticks)
    ticks = all_ticks[start:end]
    assert all(
        s["active_mask"] == 0
        and s["current"] == meta["destination"]
        and s["pinned_mask"] == s["center_mask"] == 7
        for tick, s in states.items()
        if ticks[0] <= tick <= ticks[-1]
    )
    hold = max(len(list(g)) for _, g in groupby(ticks))
    drift = max(r[7 + i] for r in rows)
    assert len(set(ticks)) > 150 and hold < 15 and drift <= 1 and changes[i] > 150
    report["windows"].append(
        dict(
            name=name,
            window_id=meta["ids"][i],
            x_y_width_height=bounds[i],
            distinct_readings_away=len(set(ticks)),
            graphic_changes_away=changes[i],
            max_hold_frames_away=hold,
            max_edge_error_pixels=drift,
        )
    )
print(json.dumps(report, indent=2))
if live_run:
    with (folder / "decoded.csv").open("w") as f:
        writer = csv.writer(f)
        writer.writerow(
            [
                "frame",
                "tick_a",
                "tick_b",
                "tick_c",
                "active_a",
                "active_b",
                "active_c",
                "error_a",
                "error_b",
                "error_c",
            ]
        )
        writer.writerows(rows)
    (folder / "verification.json").write_text(json.dumps(report, indent=2) + "\n")
else:
    assert report == json.loads((folder / "verification.json").read_text())
    with (folder / "decoded.csv").open() as f:
        assert rows == [tuple(map(int, row)) for row in list(csv.reader(f))[1:]]
print("PASS: Three pinned windows keep updating at their measured positions on the original center desktop.")
