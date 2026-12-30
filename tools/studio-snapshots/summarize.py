"""Summarize fresh Vitest workers for one Plankton build."""

import json
from pathlib import Path
from statistics import median
import sys


def read_run(path):
    lines = Path(path).read_text().splitlines()
    [data] = [line.split("SNAPSHOT_RESULT ", 1)[1] for line in lines if "SNAPSHOT_RESULT " in line]
    run = json.loads(data)
    rows = run["results"]
    assert [row["active"] for row in rows if not row["revision"]] == list(range(1, 33))
    assert [row["active"] for row in rows if row["revision"]] == [4, 16, 32]
    return run


if len(sys.argv) < 2:
    sys.exit("Pass one Vitest log per worker for the same build.")
runs = [read_run(path) for path in sys.argv[1:]]
print("Workers:", len(runs))
for label, low, high, update in [
    ("First", 1, 1, False),
    ("Adds 2–8", 2, 8, False),
    ("Adds 25–32", 25, 32, False),
    ("Update 4", 4, 4, True),
    ("Update 16", 16, 16, True),
    ("Update 32", 32, 32, True),
]:
    groups = [
        [r for r in run["results"] if low <= r["active"] <= high and bool(r["revision"]) == update]
        for run in runs
    ]
    print(label, end=" ")
    for key in ["calls", "registry", "returned", "total"]:
        values = [median(row[key] for row in group) for group in groups]
        print(f"{key}={median(values):.2f}", end=" ")
    print(f"total range {min(values):.2f}–{max(values):.2f}")

for key, units in [("rss", 1024), ("heap", 1024**2)]:
    print(f"{key} MiB: {median(run[key] for run in runs) / units:.2f}")
