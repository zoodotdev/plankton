"""Summarize one mode's profile logs. Timing columns are milliseconds."""

import json
from pathlib import Path
from statistics import median
import sys


def read(path):
    lines = Path(path).read_text().splitlines()
    [line] = [s for s in lines if s.startswith("SNAPSHOT_RESULT ")]
    run = json.loads(line.removeprefix("SNAPSHOT_RESULT "))
    updates = [row for row in run["results"] if row["revision"]]
    assert [r["active"] for r in updates] == [4, 8, 16, 32]
    phases = {}
    for row in updates:
        size = row["active"]
        measurements = row["phases"]
        assert row["calls"] == 2
        assert measurements["read"]["count"] == size - 1
        for key in ("vm", "module"):
            assert measurements[key]["count"] == size
        times = {k: v["ms"] for k, v in measurements.items()}
        if "readOutsideVm" in times:
            times["read"] = times.pop("readOutsideVm")
        times.setdefault("compile", 0)
        times["vm"] -= times["module"]
        times["registry"] = row["registry"]
        times["other"] = row["total"] - sum(times.values())
        times["total"] = row["total"]
        phases[size] = times
    return phases, run["heap"] / 2**20, run["rss"] / 1024, run


if len(sys.argv) < 2:
    sys.exit("Pass one or more profile logs for the same mode.")
runs = [read(path) for path in sys.argv[1:]]
keys = "save read compile module vm registry other total".split()
print("workers", len(runs), "heap MiB", round(median(r[1] for r in runs), 2),
      "peak RSS MiB", round(median(r[2] for r in runs), 2))
print("n", *keys, "min max")
for count in (4, 8, 16, 32):
    rows = [run[0][count] for run in runs]
    times = [row["total"] for row in rows]
    print(count, *(f"{median(r[k] for r in rows):.2f}" for k in keys),
          f"{min(times):.2f}", f"{max(times):.2f}")

print("First install ms", round(median(r[3]["results"][0]["total"] for r in runs), 2))
for phase in ("live", "released"):
    if all(phase in r[3] for r in runs):
        print(phase, "MiB", *(
            f"{key}={median(r[3][phase][key] for r in runs) / 2**20:.2f}"
            for key in ("heapUsed", "external", "arrayBuffers", "rss")
        ))
