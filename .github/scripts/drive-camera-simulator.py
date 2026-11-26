import json
from pathlib import Path
import shutil
import subprocess
import sys
import time

device, container, output = sys.argv[1:]
output = Path(output)
track = Path(container) / "Library/Caches/camera-track.json"
for _ in range(100):
    if track.exists():
        break
    time.sleep(1)
else:
    raise SystemExit(f"Route never became ready: {list(track.parent.glob('*'))}")

points = json.loads(track.read_text())
assert len(points) >= 5
coordinates = [f"{p['latitude']},{p['longitude']}" for p in points]
print(f"Feeding {len(coordinates)} route points", flush=True)
prefix = ["xcrun", "simctl"]
command = [*prefix, "location", device, "start", "--speed=15", "--interval=0.5", *coordinates]
process = subprocess.Popen(command)
try:
    start = time.monotonic()
    captures = []
    for index in range(1, 5):
        time.sleep(max(0, start + 6 * index - time.monotonic()))
        if process.poll() not in (None, 0):
            raise SystemExit(process.returncode)
        captures.append(subprocess.Popen([*prefix, "io", device, "screenshot", str(output / f"drive-{index}.png")]))
    time.sleep(max(0, start + 43 - time.monotonic()))
finally:
    for path in (track, track.with_name("camera-motion.csv")):
        if path.exists():
            shutil.copy2(path, output)
    subprocess.run([*prefix, "location", device, "clear"], check=False, timeout=20)
    if process.poll() is None:
        process.terminate()
    for capture in captures:
        assert capture.wait(timeout=30) == 0
