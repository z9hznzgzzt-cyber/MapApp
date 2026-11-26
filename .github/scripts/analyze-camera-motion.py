import csv
import math
import statistics
import sys
from pathlib import Path

def quantile(values, q):
    values = sorted(v for v in values if math.isfinite(v))
    return round(values[round(q * (len(values) - 1))], 3) if values else None

def course(a, b):
    dy = (b["lat"] - a["lat"]) * 111195
    dx = (b["lon"] - a["lon"]) * 111195 * math.cos(math.radians(a["lat"]))
    return math.hypot(dx, dy), math.degrees(math.atan2(dx, dy)) % 360

rows = [{k: float(v) for k, v in row.items()} for row in csv.DictReader(Path(sys.argv[1]).open())]
fixes = {}
for row in rows:
    fixes.setdefault(row["fixTime"], row)
updates = list(fixes.values())
moving = []
for a, b in zip(updates, updates[1:]):
    distance, heading = course(a, b)
    if distance >= 1:
        moving.append((b, distance, heading))
assert len(moving) >= 5, f"Too few moving updates: {len(moving)}"
start, end = moving[0][0]["time"], moving[-1][0]["time"]
track = [r for r in rows if start <= r["time"] <= end]
frames = [b["time"] - a["time"] for a, b in zip(track, track[1:])]
center_errors, target_errors, offscreen, parity_errors = [], [], [], []
positions = []
for row in track:
    h, w = row["height"], row["width"]
    x, y = row["x"], row["y"]
    target = max(h * .5, min(h * .8, h - row["bottom"] - 12))
    center_errors.append(abs(x - w / 2) / w)
    target_errors.append(abs(y - target) / h)
    offscreen.append(not (0 <= x <= w and 0 <= y <= h - row["bottom"]))
    positions.append((x / w, y / h))
turns = []
for (a, _, head_a), (b, _, head_b) in zip(moving, moving[1:]):
    if abs((head_b - head_a + 180) % 360 - 180) <= 15:
        stable = [r for r in track if r["fixTime"] == b["fixTime"]]
        if stable:
            parity_errors.append(abs((head_b - stable[-1]["heading"] + 180) % 360 - 180))
    elif abs((head_b - head_a + 180) % 360 - 180) >= 40:
        turns.append((b["time"], head_b))
print("GPS fixes", len(updates), "moving", len(moving), "GPS distance (m)", round(sum(d for _, d, _ in moving), 1))
print("Headings", [round(h) for _, _, h in moving][::max(1, len(moving) // 15)])
print("Measured span (s)", round(end-start, 3), "samples", len(track), "median display link Hz", round(1 / statistics.median(frames), 1), "frame gap p95/max (s)", quantile(frames,.95), quantile(frames,1))
print("dot outside viewport or behind controls", sum(offscreen), "/", len(track))
print("visible marker outside viewport", sum(not (0 <= r["nativeDotX"] <= r["width"] and 0 <= r["nativeDotY"] <= r["height"]-r["bottom"]) for r in track), "/", len(track))
print("dot x median", quantile([x for x, _ in positions],.5), "dot y median", quantile([y for _, y in positions],.5))
print("horizontal and target errors p95 (fraction of screen)", quantile(center_errors,.95), quantile(target_errors,.95))
print("straight bearing error p50/p95", quantile(parity_errors,.5), quantile(parity_errors,.95))
print("turns (time, bearing, seconds to within 15 degrees)", [
    (round(t - start, 2), round(heading), next((round(r["time"] - t, 2) for r in track
        if 0 <= r["time"] - t <= 3 and abs((heading - r["heading"] + 180) % 360 - 180) <= 15), None))
    for t, heading in turns
])
print("native course availability", sum(0 <= r["course"] < 360 for r,_,_ in moving), "/", len(moving))
camera_steps = []
unchanged_since = track[0]["time"]
pauses = []
for a, b in zip(track, track[1:]):
    distance, _ = course(
        {"lat": a["camLat"], "lon": a["camLon"]},
        {"lat": b["camLat"], "lon": b["camLon"]},
    )
    camera_steps.append(distance)
    if distance >= .005:
        pauses.append(a["time"] - unchanged_since)
        unchanged_since = b["time"]
pauses.append(track[-1]["time"] - unchanged_since)
print("camera center frame distance p50/p95/max (m)", *(quantile(camera_steps, q) for q in (.5, .95, 1)))
print("camera center unchanged for >= 100 ms", sum(d >= .1 for d in pauses), "longest pause (s)", quantile(pauses, 1))
print("lowest/highest dot y", quantile([y for _, y in positions],0), quantile([y for _, y in positions],1))
print("map bounds and center Y", [(quantile([r[key] for r in track], 0), quantile([r[key] for r in track], .5), quantile([r[key] for r in track], 1)) for key in ("boundsY", "frameY", "centerY", "safeTop", "safeBottom")])
print("sample first/middle/last", track[0], track[len(track)//2], track[-1])

