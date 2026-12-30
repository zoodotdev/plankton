# Persistent graph acquisition

Measured on macOS arm64 with Node 26.0.0 and rustc 1.101.0. Run
`npm run bench:cleanup -- 1d051d1` at `4e696eb` to reproduce. Each pair
reads **full acquisition → branch cache**. Both versions have persistent
cleanup pages. See the [workload](targets.md#registry-replacement) for
timing boundaries and process sampling. The first replacement includes
index construction when eligible. Timings exclude reading the full inspection
list. Only TypeScript reports live heap after explicit collection.

| Runtime | Factories | Edited branch | First µs | Warm µs | Peak RSS MiB | Live heap MiB |
|---|---:|---|---:|---:|---:|---:|
| rust | 256 | 1 changed | 121.75 → 54.79 | 98.98 → 2.12 | 2.84 → 2.55 | — |
| rust | 2048 | 1 changed | 2500.75 → 358.25 | 796.67 → 2.25 | 9.30 → 5.38 | — |
| rust | 2048 | 64 changed | 2227.42 → 1152.83 | 857.31 → 69.65 | 9.44 → 5.36 | — |
| rust | 2048 | 1 changed + 1,023 retained | 2725.96 → 1046.58 | 934.48 → 610.90 | 10.78 → 7.34 | — |
| rust | 2048 | forced full | 1060.33 → 876.38 | 770.25 → 764.08 | 8.52 → 8.62 | — |
| rust | 8192 | 1 changed | 3943.00 → 1376.46 | 3685.42 → 2.04 | 28.14 → 11.72 | — |
| typescript | 256 | 1 changed | 812.29 → 633.12 | 255.21 → 10.17 | 59.08 → 50.44 | 3.62 → 3.59 |
| typescript | 2048 | 1 changed | 5546.00 → 4532.79 | 1690.81 → 22.92 | 96.33 → 60.09 | 6.58 → 6.55 |
| typescript | 2048 | 64 changed | 13772.83 → 3903.04 | 2476.08 → 195.65 | 95.70 → 70.38 | 6.62 → 6.64 |
| typescript | 2048 | 1 changed + 1,023 retained | 5865.08 → 17005.17 | 2099.73 → 1170.25 | 97.05 → 78.89 | 6.67 → 6.87 |
| typescript | 2048 | forced full | 5603.92 → 4411.33 | 1772.96 → 1809.48 | 96.08 → 94.09 | 6.58 → 6.61 |
| typescript | 8192 | 1 changed | 31474.50 → 10266.42 | 8420.65 → 10.19 | 196.62 → 86.81 | 16.65 → 16.56 |

The first edit scans the registry. A warm edit of the same isolated branch
can skip all surrounding roots. The wide branch still pays for its 1,023
retained children. A root group forces the general path even when empty.
Small differences on that control can reflect run-to-run noise.

The cache retains a linear index of surrounding identities and their
inspection rows. Its lifetime spans edits to the same owner. Neither
runtime keeps a chain of old drafts. Peak RSS includes startup, allocator
behavior and temporary drafts. Lower peaks can coexist with extra retained
metadata. The live V8 measurement includes application references. Neither
figure isolates index bytes, and Rust live allocations were not measured.
