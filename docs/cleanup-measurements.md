# Persistent cleanup measurements

Local comparison on macOS arm64 with Node 26.0.0 and Rust 1.101.0.
The baseline is `d754057` and the measured implementation is `e61dc4c`.
Run `npm run bench:cleanup -- d754057` from the measured checkout with
the trusted baseline available locally. The [workload](targets.md#registry-replacement)
alternates sets of leaf factories under a middle slot in a single registry.
The numbers summarize three fresh processes per case.

## Managed registry replacements

| Target | Factories | Replaced | Baseline µs | Persistent µs | Baseline peak MiB | Persistent peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Rust | 256 | 1 | 141.8 | 96.4 | 2.97 | 3.00 |
| Rust | 2,048 | 1 | 1,174.0 | 750.7 | 8.00 | 8.02 |
| Rust | 2,048 | 64 | 1,191.5 | 784.2 | 8.17 | 8.17 |
| TypeScript | 256 | 1 | 171.9 | 160.6 | 58.63 | 58.86 |
| TypeScript | 2,048 | 1 | 1,491.4 | 1,332.8 | 95.84 | 96.02 |
| TypeScript | 2,048 | 64 | 1,475.2 | 1,384.3 | 97.45 | 97.33 |

With a single replacement, increasing registry size eightfold increased
persistent replacement time by 7.8× in Rust and 8.3× in TypeScript.
The registry still builds the draft, compares keys and publishes a snapshot.
The comparison combines page sharing, checking child order during acquisition
and narrowing lifecycle candidates. It cannot attribute the speedup to page
sharing alone. Peak resident memory varied across runs. For example,
TypeScript's three one-key runs at 2,048 factories spanned 94.4–98.6 MiB
with persistent cleanup. The differences between versions are too small
to establish a consistent memory advantage.

## Ordered edits across all targets

This independent `npm run bench` workload exercises the ordered editor.
Peak memory covers the entire process across all workloads and sizes.
The timing column selects the median for 128 middle edits at 5,120 entries.

| Runtime | Middle edits µs | Peak RSS MiB |
| --- | ---: | ---: |
| Rust | 276 | 6.44 |
| Gforth | 2,730 | 14.45 |
| TypeScript on Node | 286 | 73.78 |
| Elm on Node | 879 | 142.36 |

RSS includes runtime overhead, test fixtures and allocator behavior.
These local observations serve as a baseline for repeat measurements.
They do not set CI budgets or predict the memory cost of an application.
