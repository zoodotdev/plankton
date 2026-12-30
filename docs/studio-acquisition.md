# Replacing a plugin in Zoo Design Studio

The TypeScript registry can reuse acquisition decisions for a slot nested
inside a keyed factory, even when the roots contain groups and bindings.
In the Studio IFC Model Tree benchmark the median warm toggle fell from
1.56 ms to 0.90 ms. The first edit still pays to build the checkpoint.

For project-authored plugins see [installing snapshots and updating a provider](studio-snapshots.md).

## What ran

The [Studio benchmark](https://github.com/KittyCAD/modeling-app) used
the local `codex/plankton-dependency` checkout at `2637f97b5d` with
`scripts/plankton/registry.test.ts` and its dedicated Vitest configuration.
It loaded the same bundled registry in both builds, with 494 factories,
426 bindings and 127 facets. Only the Plankton entry point changed.
The baseline was the standalone library at `5fd971d1763b`. The candidate
was `11a00d449992`. This comparison does not use Studio's original embedded
implementation as its baseline.

Eight pairs of fresh Vitest forks alternated which build ran first on
macOS arm64, Node 24.11.0. Each process configured the registry once and
toggled the IFC controller 120 times. The test checked active state on
every toggle and final graph counts. The first 20 toggles were excluded
from the warm sample. The table gives medians across processes and the
range of the eight per-process measurements.

| Metric | Before | With checkpoint |
| --- | ---: | ---: |
| Configure, ms | 31.59 (30.77–33.93) | 33.41 (31.18–45.90) |
| First toggle, ms | 4.01 (3.90–4.54) | 4.20 (4.01–4.46) |
| Warm median, ms | 1.56 (1.49–1.63) | 0.90 (0.88–0.96) |
| Warm p95, ms | 2.49 (2.29–2.61) | 1.25 (1.15–1.38) |
| Peak worker RSS, MiB | 406.8 (405.2–408.1) | 348.0 (344.1–348.8) |
| Final live heap, MiB | 132.09 (132.08–132.09) | 132.07 (132.06–132.07) |
| Heap growth from configuration, KiB | 608 (604–655) | 716 (538–764) |

The worker collected garbage after configuration and after toggles 20 and
120, outside the timed intervals. The final reading precedes disposal.
The checkpoint retains selected definitions, inspection rows, ancestor
paths and pending plans for one owner. Heap growth was about 108 KiB
higher at the median, with overlapping ranges. This does not isolate the
checkpoint's size. Peak RSS includes Vite, imports, the test environment
and temporary allocations. The lower peak does not imply a comparable
reduction in steady-state application memory.

The fixture runs under happy-dom, defers Wasm initialization and does
not grant the signed-in IFC feature. It exercises the controller and gate.
Opening the model tree, rendering, engine work and user-visible frame
times are outside the measurement.

## What gets reused

A separate diagnostic run counted 468 rows before and including the
edited owner and 452 after its children. Both sides replayed on repeated
IFC toggles. Each binding still installs and each source is staged for
publication. The registry still builds the mounted map and computes
cleanup order. A changed child can claim a key that a later factory
depends on. In that case the registry resumes the enclosing plans at the
next sibling so that later keys and dependencies are resolved again.
The [tests](../libraries/typescript/src/acquisition.test.ts) compare those
histories with full traversal and check rejection, cleanup and recovery.
The [dynamic checkpoint proof](../language/README.md#dynamic-checkpoint-reuse)
extends the [closed region result](../language/Acquisition.lean) to modeled
key lookups and pending siblings. It proves agreement on the previous
lookup path suffices for replay at a fixed checkpoint. The native tests still matter because Lean assumes
complete lookup tracking and correct restoration of the enclosing plans,
and does not model callback effects.

## Reusing a shared winner

A follow-up compared Plankton `45fb9db` (disjoint keys) with `bcfc07e82f42`
(same answers). The usual Studio IFC toggle already replayed the remaining
graph on all 119 edits after the first. There was no extra work to skip.
The warm median rose by 0.016 ms with overlapping ranges.

For a controlled comparison, Studio `62dab00175fc` adds an optional
`PLANKTON_OVERLAP=1` fixture. A later owner reveals a child that also
appears in both IFC replacement lists. This adds two factories to the
Studio graph. Separate diagnostic runs counted zero replays with the old
guard and 119 with the new one. The shared child is synthetic. These
numbers describe what happens when a plugin keeps a shared key across
edits, not a speedup for today's IFC graph.

Each column summarizes eight fresh workers using the same alternating
order, warmup, sampling and GC protocol as above. The usual graph used
Studio `2637f97b5d` and the candidate before a braces-only formatting
pass. The shared graph used the committed candidate. Neither timed build
included replay logging.

| Median across workers | Usual, old | Usual, new | Shared, old | Shared, new |
| --- | ---: | ---: | ---: | ---: |
| First toggle, ms | 4.322 | 4.500 | 4.465 | 4.670 |
| Warm median, ms | 0.921 | 0.937 | 1.257 | 0.978 |
| Warm median range, ms | 0.900–0.941 | 0.904–1.020 | 1.218–1.291 | 0.940–1.039 |
| Warm p95, ms | 1.323 | 1.341 | 1.786 | 1.360 |
| Peak worker RSS, MiB | 348.4 | 348.5 | 396.5 | 369.2 |
| Final live heap, MiB | 132.768 | 132.784 | 132.842 | 132.828 |
| Live heap growth since configuration, KiB | 730 | 731 | 791 | 761 |

With the shared child, the warm median dropped 22% and peak worker RSS
fell 27.3 MiB. Final live heap differed by only 14 KiB. RSS includes
transient allocations, module loading and the test runner. The measured
peak difference cannot be attributed to retained checkpoint storage.
The new checkpoint retains the later rows and read set even on overlap,
plus one winner reference per distinct shared key.

## Reproduce locally

In Studio, run the steps in `scripts/plankton/README.md` for each of the two
revisions, unpacking to separate directories under `node_modules`. Set
`PLANKTON_ENTRY` to the respective `dist/index.js`. Run each command in a
fresh process with `--pool=forks --execArgv=--expose-gc`. Compare the
`PLANKTON_RESULT` records in alternating order. Timing fields are in
milliseconds, heap fields in bytes and RSS in KiB.

## Synthetic control

`npm run bench:cleanup -- 236d1e1` at `0ac277c` also compares the native
libraries outside Studio. At 2,048 factories the one-child TypeScript
edit with an empty group fell from 1,353 to 375 µs. The simple ungrouped
case already had a specialized path and rose from 7.5 to 13.2 µs. At
8,192 factories that path went from 8.8 to 9.8 µs. These short samples
show a tradeoff for small isolated edits. They are different workloads
from the Studio plugin, which includes hundreds of bindings.
