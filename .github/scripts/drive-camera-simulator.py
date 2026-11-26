import json
from pathlib import Path
import subprocess
import sys
import time

device, container = sys.argv[1:]
track = Path(container) / "Library/Caches/camera-track.json"
for _ in range(140):
    if track.exists():
        break
    time.sleep(1)
else:
    raise SystemExit("Route never became ready")

points = json.loads(track.read_text())
assert len(points) >= 5
coordinates = [f"{p['latitude']},{p['longitude']}" for p in points]
print(f"Feeding {len(coordinates)} route points", flush=True)
command = ["xcrun", "simctl", "location", device, "start", "--speed=15", "--interval=0.5", *coordinates]
process = subprocess.Popen(command)
try:
    time.sleep(32)
    if process.poll() not in (None, 0):
        raise SystemExit(process.returncode)
finally:
    subprocess.run(["xcrun", "simctl", "location", device, "clear"], check=False)
    if process.poll() is None:
        process.terminate()
