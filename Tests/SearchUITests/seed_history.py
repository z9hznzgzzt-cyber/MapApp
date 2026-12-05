import datetime as dt
import json
from pathlib import Path
import plistlib
import sys

now = dt.datetime.now(dt.timezone.utc)
epoch = dt.datetime(2001, 1, 1, tzinfo=dt.timezone.utc)


def destination(index, name, city=None, *, seconds_ago=None):
    details = {"categoryName": "Café", "categoryIcon": "cup.and.saucer"}
    if city:
        details.update(neighborhood="Centro", city=city)
    record = {
        "name": name,
        "point": {"latitude": -3.73 - 0.001 * index, "longitude": -38.52},
        "details": details,
    }
    if seconds_ago is not None:
        record["lastVisited"] = (now - epoch).total_seconds() - seconds_ago
    return record


entries = [
    destination(0, "Café da Praça", "Fortaleza", seconds_ago=1),
    destination(1, "Café da Praça", "Sobral", seconds_ago=2),
    *(destination(i, f"Destino {i}", seconds_ago=i + 1) for i in range(2, 19)),
    destination(19, "Destino legado"),
    destination(20, "Fora do limite"),
]
preferences = Path(sys.argv[1]) / "Library/Preferences/com.pedro.MapApp.plist"
preferences.parent.mkdir(parents=True, exist_ok=True)
preferences.write_bytes(plistlib.dumps({"recentDestinations.v1": json.dumps(entries).encode()}))

