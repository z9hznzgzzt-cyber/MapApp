import json
import math
from pathlib import Path
import shutil
import sys
import time

cache = Path(sys.argv[1]) / "Library/Caches"
report = cache / "regression-ready.json"
for _ in range(45):
    if report.exists():
        break
    time.sleep(1)
else:
    raise SystemExit("O cenário não chegou ao fim das verificações iniciais")
output = Path("motion/velocidade")
output.mkdir(parents=True, exist_ok=True)
shutil.copy2(report, output)
m = json.loads(report.read_text())
before, selected = m["before"], m["selected"]
meters = math.hypot((before[0] - selected[0]) * 111195,
                    (before[1] - selected[1]) * 87900)
assert meters < 2 and abs(before[2] - selected[2]) < 1, (meters, before, selected)
assert m["started"][4] < 250, m["started"]
assert abs(m["flat"][2]) < 2 and m["perspective"][2] > 30, m
print(f"POI simulado: câmera deslocou {meters:.2f} m")
print("Rota salva iniciada; distância da câmera:", m["started"][4])
print("Inclinação alternada 2D/3D:", m["flat"][2], m["perspective"][2])
