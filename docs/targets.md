# Adding a target

Start with the ordered interpreter. It exercises persistence, selection,
rollback, ordering and changes of representation without requiring a GUI,
reactivity library or workspace compiler.

## Separate the library from verification

Put the reusable public entry point and its checked-in generated modules in
`libraries/<id>/`. Wire the generator into [generate-libraries.sh](../language/generate-libraries.sh)
and its [output list](../tools/library-files.mjs). Add a handwritten client
in `examples/<id>/` and exercise it in [check-clients.mjs](../tools/check-clients.mjs)
with the native toolchain. Include any new toolchain in the native CI job.
Keep replay inputs and benchmark drivers in `targets/<id>/`. They should
import the library that application authors receive.

## Register a driver

Create `targets/<id>/target.json` and `targets/<id>/driver.sh`. Use a lowercase
directory name starting with a letter, followed by letters, digits or hyphens.
Every directory under `targets/` must register. For example, a Lua interpreter
would start with this manifest.

```json
{ "label": "Lua", "nativeEmitter": false }
```

The [runner](../tools/targets.mjs) invokes `sh driver.sh verify` in a fresh
`language/.lake/tape/<id>/` directory. For benchmarks it then invokes
`sh driver.sh bench` in the same directory. Both receive absolute paths in
`TARGET` (source directory) and `INPUTS` (Lean-generated JSON). Use stdout
only for the protocol, stderr for diagnostics and nonzero exits for errors.
A driver may compile its sources in the working directory. For example:

```sh
#!/bin/sh
set -eu
exec lua "$TARGET/ordered/main.lua" "$1" "$INPUTS"
```

Document local prerequisites. An optional `targets/<id>/setup.sh` runs from
the repository root in the GitHub matrix for that target. Use the runner's
`GITHUB_PATH` file if additional executables must be visible to later steps.

Run `node tools/targets.mjs matrix`, `npm run verify -- lua` and
`npm run bench -- lua` using the actual ID. No workflow edit is needed.

## Replay protocol v1

[GenerateTape.lean](../language/GenerateTape.lean) writes `inputs.json`.
The [TypeScript driver](../targets/typescript/ordered/run.ts) checks the JSON
against the native inputs. The reference implementation defines these cases.

1. Each array in `cases` starts with the width, followed by zero-based
   replacement indices. Begin with values 0 through width minus one. At edit
   number j (starting at zero) write 1000 + j. Retain the initial version and
   each result. In order, print each version and then its independent fork
   replacing index zero with 2000. Empty versions have no fork. Each line is
   cursor credit or `tree`, a colon, then comma-separated values. See
   [Adaptive.lean](../language/Adaptive.lean).
2. The first item in `batches` is a fork probe. Replay the rest from an empty
   cache and retain every result, including rejections. A null batch signals
   failure. Otherwise apply each splice's `offset`, `remove` and `insert`
   sequentially to the draft. Owners carry `owner` and `captures`. Contributions
   carry `handle`, `token`, `rank`, `key` and `value`. A null key is absent,
   while the empty string is a real key. Validate at commit. For each saved
   result print it and the result of applying the probe to that version.
3. Each transaction line contains eight pipe-separated fields in order.
   Revision, affected facets, affected owners, values of a, values of b,
   birth revisions of x/y/z (zero if absent), contribution handles in order,
   and stable keys of all entries. Use commas within lists and slash between
   keys, with comma-separated digits per key. Empty lists produce empty fields.
   See [ChangeCases.lean](../language/ChangeCases.lean) for the exact projection.

Finish every line with LF. The harness derives the required coverage from
the input lengths, checks `adaptiveFrames` and `orderedFrames`, then compares
the entire output with Lean. For a mismatch, diff `language/.lake/tape/expected`
against `language/.lake/tape/<id>/actual`.

## Performance protocol

Follow [the reference workload](../language/IndexedBench.lean) and the
[TypeScript example](../targets/typescript/ordered/bench.ts). Start with
320, 1280 and 5120 entries in blocks of one owner and four contributions.
Prebuild logs of 128 commits. For each sample reuse the same initial version
and check both the result and the persistence of the original.

| Mode | Edit |
| --- | --- |
| near | Alternate replacements in the first two blocks |
| jump | Alternate replacements in the first and last blocks |
| front | Alternate insertion and deletion at zero |
| middle | Alternate insertion and deletion halfway through the initial tape |
| grow | Insert distinct contributions repeatedly at offset one |
| shrink | Delete from the front |

Discard two warmups. Report the median of nine samples in positive integer
microseconds, one line per combination, e.g. `Lua 320 near 415`. The harness
rejects duplicates and missing cells. For the four resize workloads the
largest width must take at most eight times the smallest width plus 250 µs.
This initial budget allows noise on shared runners. It cannot catch uniform
slowdowns or establish asymptotic complexity.

### Process memory

In bench mode wrap only the final runtime command with
`python3 "$TARGET/../../tools/peak-rss.py" peak-rss.bytes`. Leave stdout
available for the existing timing protocol. For example, a Node driver runs
`python3 "$TARGET/../../tools/peak-rss.py" peak-rss.bytes node bench.mjs`.
The wrapper uses the child process's kernel high-water mark, converting
Linux KiB and macOS bytes to bytes. The driver must write one positive
value in its working directory. Compilation, Lean and the harness run
outside this process.

`reports/<id>.json` records `peakRssBytes` for the complete ordered-edit
workload in one process. It includes the language runtime, fixtures,
allocator and live data. TypeScript and Elm include Node. Compare the
same workload, host and architecture. A reserved arena may be much larger
than the pages resident in memory. These figures cannot isolate allocations
by operation or distinguish garbage awaiting collection from live state.

### Registry replacement

`npm run bench:cleanup` records end-to-end replacement time and peak RSS
in `reports/cleanup.json` for the managed Rust and TypeScript registries.
Pass a trusted local Git revision with `npm run bench:cleanup -- d754057`
to compare against the last version before persistent pages. Use
`1d051d1` to isolate graph acquisition with persistent pages already enabled. The runner
builds that revision's library with the same benchmark, toolchain and
installed dependencies. It executes code from the specified commit.

Each fresh process alternates two disjoint sets of leaf factories under
a single slot in the middle of a registry. The reported size includes
the slot and any retained children shared by both sets. The `grouped`
case adds an empty root group to exclude the simple leaf optimization.
Rust traverses that graph in full. TypeScript can reuse a checkpoint. Each case checks start and cleanup counts after disposal.
Timing includes draft acquisition, publication, retirement and startup.
The first of 40 replacements measures cold indexing separately. Seven
more replacements warm up the process. The report keeps
each process's median over 32 timed replacements and its peak RSS over
the whole run, then reports medians across three fresh processes with
alternating version order. TypeScript also records V8 heap usage after
explicit collection with the final registry still live. This includes
the benchmark's own references. Neither metric measures page storage alone.

The replacement workload exercises aligned plans. Use the separate
[repair benchmark](../targets/typescript/bench-repair.mjs) for displaced
children. The two registry benchmarks and the ordered-edit benchmark
measure different operations.

## Beyond replay

A target with `nativeEmitter: true` asks [GenerateTape](../language/GenerateTape.lean)
to emit native sources in its working directory. Existing emitters share
[ordered policy](../language/OrderedCode.lean) and
[tape policy](../language/TapePolicy.lean). [C](../targets/c) and [Forth](../targets/forth) show how to lower the shared transaction and
arithmetic definitions without adding a workspace language. The JSON path avoids that closed
dispatch while a new target is under development.

Full workspace generation additionally needs a Lean backend, host bindings,
platform requirements and integration cases. Start with
[Main.lean](../language/Main.lean) and [check-platforms.sh](../language/check-platforms.sh).
Registering a replay driver alone confers no workspace or subscription support.
