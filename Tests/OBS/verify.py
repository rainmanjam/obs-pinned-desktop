"""Decode the app's 16-bit clock from each saved OBS video frame and cross-check the Space log."""

import argparse
from pathlib import Path
import csv
from itertools import groupby
import json

import cv2

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--picker", action="store_true")
parser.add_argument("--evidence", action="store_true")
parser.add_argument("recording", nargs="?", type=Path)
args = parser.parse_args()
picker = args.picker
run = root / "build" / ("picker-obs" if picker else "center-obs")
evidence = root / "docs" / "verification"
if picker:
    evidence = evidence / "Full-Screen-Picker"
offline = args.evidence
if not __debug__:
    raise SystemExit("Run without -O so all verification checks are enabled.")
if offline:
    path = evidence / ("Inactive-Full-Screen.mp4" if picker else "Center-Monitor-OBS.mp4")
    activity = evidence / "clock.csv"
    expected = json.loads((evidence / "verification.json").read_text())
    window_id = expected["window"]
    assert "Clock Space inactive, regular desktop active" in (evidence / "session.txt").read_text()
else:
    path = (
        args.recording
        if args.recording
        else max((run / "recordings").glob("*.mkv"), key=lambda p: p.stat().st_mtime)
    )
    activity = run / "activity.csv"
    window_id = (run / "pin").read_text().strip()
    assert (run / "finish").read_text().strip() == "Finished"
    assert "Clock Space inactive, regular desktop active" in (run / "clock.log").read_text()
with activity.open() as stream:
    states = list(csv.DictReader(stream))
center = states[0]["display"]
state_by_tick = {int(s["tick"]): s for s in states}
video = cv2.VideoCapture(str(path))
assert video.isOpened(), path
# The remuxed MP4 rounds the end timestamp to milliseconds.
assert abs(video.get(cv2.CAP_PROP_FPS) - 30) < 0.01
fps = 30.0
rows = []
while True:
    ok, im = video.read()
    if not ok:
        break
    h, w = im.shape[:2]
    assert (w, h) == (1920, 1080)
    # The squares in the test artwork are bright for 1 and navy for 0.
    levels = im[794:806, 480:1440].reshape(12, 16, 60, 3)[:, :, 24:36, :].mean(axis=(0, 2, 3))
    tick = int("".join("1" if p > 140 else "0" for p in levels), 2)
    b, g, r = im[240:270, 680:700].mean(axis=(0, 1))
    active = 1 if g - r > 60 else (0 if r - g > 35 else -1)
    s = state_by_tick.get(tick)
    match = bool(
        s
        and s["display"] == center
        and s["window"] == window_id
        and s["fullscreen"] == "1"
        and int(s["active"]) == active
    )
    rows.append(
        dict(frame=len(rows), seconds=round(len(rows) / fps, 3), tick=tick, active=active, matched=int(match))
    )
video.release()
assert rows
segments = []
for active, group in groupby(rows, key=lambda r: r["active"]):
    group = list(group)
    ticks = [r["tick"] for r in group]
    segments.append(
        dict(
            active=active,
            start=group[0]["seconds"],
            end=round((group[-1]["frame"] + 1) / fps, 3),
            frames=len(group),
            first_tick=ticks[0],
            last_tick=ticks[-1],
            unique_ticks=len(set(ticks)),
            max_hold_frames=max(len(list(g)) for _, g in groupby(ticks)),
            backwards=sum(b < a for a, b in zip(ticks, ticks[1:])),
            matches=sum(r["matched"] for r in group),
        )
    )
summary = dict(
    recording=path.name, fps=fps, frames=len(rows), display=center, window=window_id, segments=segments
)
print(json.dumps(summary, indent=2))
if picker:
    log = ((evidence if offline else run) / "events.txt").read_text()
    assert (
        log.index("browsing " + window_id) < log.index("pinning " + window_id) < log.index("recording 1 of 1")
    )
    assert [s["active"] for s in segments] == [0, 1], "A direct pin must start while inactive"
    hidden = segments[0]
else:
    assert [s["active"] for s in segments] == [1, 0, 1], "Expected a visible, hidden, visible sequence"
    hidden = segments[1]
background = [s for s in states if hidden["first_tick"] <= int(s["tick"]) <= hidden["last_tick"]]
assert all(
    s["active"] == "0" and s["display"] == center and s["fullscreen"] == "1" and s["window"] == window_id
    for s in background
)
assert all(s["matches"] == s["frames"] and not s["backwards"] for s in segments)
assert hidden["end"] - hidden["start"] >= 8 and hidden["unique_ticks"] > 75
assert hidden["max_hold_frames"] / fps < 0.5
if offline:
    assert summary == dict(expected, recording=path.name)
    with (evidence / "decoded.csv").open() as stream:
        assert list(csv.DictReader(stream)) == [{k: str(v) for k, v in row.items()} for row in rows]
else:
    with (run / "decoded.csv").open("w") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
    (run / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
print("PASS: independent time codes in the OBS recording match the full-screen app while away.")
