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
    assert len(updates) in (4, 12)
    assert [r["active"] for r in updates] == [4, 8, 16] + [32] * (len(updates) - 3)
    phases = {}
    for row in updates:
        size = row["active"]
        measurements = row["phases"]
        assert row["calls"] == 2
        pinned = measurements.get("pinnedConsumers", {}).get("count", 0)
        assert pinned in (0, size - 1)
        assert measurements.get("read", {}).get("count", 0) == size - 1 - pinned
        for key in ("vm", "module"):
            assert measurements[key]["count"] == size
        times = {k: v["ms"] for k, v in measurements.items()}
        times.pop("pinnedConsumers", None)
        if "readOutsideVm" in times:
            times["read"] = times.pop("readOutsideVm")
        times.setdefault("compile", 0)
        times["vm"] -= times["module"]
        times["registry"] = row["registry"]
        times["other"] = row["total"] - sum(times.values())
        times["total"] = row["total"]
        phases.setdefault(size, []).append(times)
    phases = {
        size: {key: median(row[key] for row in rows) for key in rows[0]}
        for size, rows in phases.items()
    }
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
for phase in ("live", "stopped", "released"):
    if all(phase in r[3] for r in runs):
        print(phase, "MiB", *(
            f"{key}={median(r[3][phase][key] for r in runs) / 2**20:.2f}"
            for key in ("heapUsed", "external", "arrayBuffers", "rss")
        ))

if any(row.get("overlap") for run in runs for row in run[3]["results"]):
    for overlap in (False, True):
        samples = [
            [row["total"] for row in run[3]["results"]
             if row["revision"] >= 32 and row["overlap"] == overlap]
            for run in runs
        ]
        assert all(len(group) == 4 for group in samples)
        print("Update during scan" if overlap else "Update between scans",
              "ms", round(median(median(group) for group in samples), 2))
