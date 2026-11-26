import argparse
import csv
import json
import math
from pathlib import Path
import shutil
import subprocess
import time

parser = argparse.ArgumentParser()
parser.add_argument("device")
parser.add_argument("container", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
output = args.output
output.mkdir(parents=True, exist_ok=True)
cache = args.container / "Library/Caches"
track = cache / "camera-track.json"
for _ in range(100):
    if track.exists():
        break
    time.sleep(1)
else:
    raise SystemExit("Rota de teste não ficou pronta")

points = [(p["latitude"], p["longitude"]) for p in json.loads(track.read_text())]
assert len(points) == 5, "Perfil exige quatro trechos e três cruzamentos"
sim = ["xcrun", "simctl"]
location = [*sim, "location", args.device]
events = []
captures = []


def coordinate(point):
    return f"{point[0]},{point[1]}"


def record(label, speed):
    events.append({"phase": label, "epoch": time.time(), "speed_ms": speed})
    print(f"{label}: {speed * 3.6:.1f} km/h", flush=True)


def drive(label, a, b, speed):
    dy = (b[0] - a[0]) * 111195
    dx = (b[1] - a[1]) * 111195 * math.cos(math.radians(a[0]))
    process = subprocess.Popen([*location, "start", f"--speed={speed}", "--interval=0.5",
                                coordinate(a), coordinate(b)])
    try:
        record(label, speed)
        time.sleep(math.hypot(dx, dy) / speed + 0.55)
        if process.poll() not in (None, 0):
            raise subprocess.CalledProcessError(process.returncode, process.args)
    finally:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=10)
    captures.append(subprocess.Popen([*sim, "io", args.device, "screenshot",
                                      str(output / f"{label}.png")]))


def midpoint(a, b):
    return ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)


try:
    a, b, c, d, e = points
    middle = midpoint(a, b)
    drive("aproximacao", a, middle, 8)
    drive("aceleracao", middle, b, 18)
    subprocess.run([*location, "set", coordinate(b)], check=True, timeout=20)
    record("freada-e-parada", 0)
    time.sleep(4)
    drive("saida-do-cruzamento", b, c, 6)
    drive("conversao-e-aceleracao", c, d, 14)
    drive("conversao-e-reducao", d, e, 5)
    time.sleep(1)
finally:
    with (output / "speed-events.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=["phase", "epoch", "speed_ms"])
        writer.writeheader()
        writer.writerows(events)
    for filename in ("camera-motion.csv", "camera-track.json"):
        source = cache / filename
        if source.exists():
            shutil.copy2(source, output / filename)
    subprocess.run([*location, "clear"], check=False, timeout=20)
    for capture in captures:
        if capture.wait(timeout=30):
            print("Uma captura do simulador falhou", file=sys.stderr)
