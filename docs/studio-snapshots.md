# Installing personal plugin snapshots in Studio

The Plugin Builder and capability broker branches both publish personal
plugins to one Plankton slot per account. Each publication copies the
namespace map and replaces the slot with all current contributions.
Plankton can skip planning unrelated Studio features around the slot.
It still visits the plugin collection and stages bindings.

Studio checks capability requirements in the installation manager.
A plugin requiring another plugin's capability does not automatically
receive a Plankton factory dependency. When a provider disappears, the
manager stops its consumers, which can in turn stop their consumers.
When the new provider starts, waiting consumers reconcile from their saved
snapshots. Even a compatible version bump can cause this cascade.

## Independent snapshots

Studio `codex/community-plugin-builder` at `2825188325` supports
project-authored snapshots. This run omits named capability declarations.

| Operation | Registry replacements | Embedded, ms | Plankton bcfc07e82f42, ms |
| --- | ---: | ---: | ---: |
| First snapshot | 1 | 27.47 | 27.78 |
| Add snapshots 2–8 | 1 | 6.73 | 5.77 |
| Add snapshots 25–32 | 1 | 5.45 | 4.62 |
| Update one of 32 | 2 | 7.61 | 5.79 |

The first publication builds the checkpoint. Later additions saved about
a millisecond each. Peak worker RSS shifted from 316.8 to 312.8 MiB and
collected live heap from 129.11 to 129.69 MiB.

## Named capability chain

Studio `codex/plugin-call-broker` at `586ff97aa8` supports named
requirements. Each plugin after the first requires its predecessor's
capability. These are synthetic command plugins on the actual host.
The two external Plankton builds are `45fb9db` (disjoint keys) and
`bcfc07e82f42` (agreement on shared winners).

| Operation | Registry replacements | Embedded, ms | Disjoint, ms | Agreement, ms |
| --- | ---: | ---: | ---: | ---: |
| First snapshot | 1 | 26.90 | 27.54 | 27.03 |
| Add snapshots 2–8 | 1 | 6.69 | 5.85 | 5.45 |
| Add snapshots 25–32 | 1 | 5.95 | 4.94 | 5.01 |
| Update provider at depth 4 | 8 | 47.63 | 36.92 | 36.91 |
| Update provider at depth 16 | 32 | 180.73 | 137.87 | 139.55 |
| Update provider at depth 32 | 64 | 335.50 | 288.25 | 279.22 |

At depth 32 the embedded package took 326–353 ms across workers and the
agreement build took 277–295 ms. The disjoint build took 261–307 ms.
The two external builds overlap, so this is evidence for the broader
runtime changes. A separate instrumented run found 135 replays after the first publication,
all with zero shared keys. Both guards would accept them. A named plugin
capability relationship need not create any shared Plankton key.

The 32-plugin update returned from `install()` after 73.29 ms with the
embedded package and 46.15 ms with the agreement build. All 32 sessions
took much longer to recover. Summed time inside `Registry.replace`
fell from 125.27 to 72.55 ms. Both builds withdrew and republished every
plugin. Checkpointing reduces the cost of each visit while leaving that
count intact.

Peak worker RSS went from 346.3 to 339.6 MiB. Live heap after forced
collection with all 32 sessions active went from 129.64 to 130.34 MiB.
These figures include the test harness, compiler and module loading.
The embedded package loads as TypeScript and the external builds as
compiled JavaScript. The difference cannot isolate checkpoint memory.

## Transactional withdrawal

The experiment on Studio branch `codex/transactional-plugin-publication`
keeps each account's slot, queue and plugin sessions. The queue joins
adjacent withdrawals from one host until its turn begins. An intervening
enqueue, including an activation or another account's update, separates
transactions. Each session still disables its runtime synchronously.
At execution time the host copies the latest namespace index once, deletes
all requested names and replaces the slot once. All callers receive the
same outcome.

A pre-commit rejection keeps the old index and contributions visible.
Callbacks remain revoked even if the old commands are still displayed.
A retry can remove them. A lifecycle error after commit leaves the new
index in place. Neither case rolls back preferences, VM disposal or
side effects outside Plankton. A cancellation before the turn starts
releases the callers without running a replacement.

[Publication.lean](../language/Publication.lean) models ordered rows and
revoked generation tokens. It proves successful deletion preserves the
exact survivor order of separate commits, including duplicate and missing
names. Rejection leaves the pre-transaction rows intact. Any later history
of publications, withdrawals and stops preserves revocation. These results
assume fresh generations, a correct list of stops, and a serial queue.
Lean does not verify Studio's scheduling, runtime disposal or detection
of commit status.

The comparison is at transaction boundaries. An observer can see fewer
intermediate command lists. If the previous implementation committed one
removal before the next failed, its partial result would differ from the
new rollback. Lean checks a counterexample to that stronger equivalence.

### Paired Studio measurements

Six alternating pairs used the same optimized Plankton build
(`bcfc07e82f42`) in both Studio worktrees. Compare `586ff97aa8` with
`e80ec45d29` using the chain protocol below. Times are medians in ms.

| Depth | Replacements before → after | Registry work before → after | Settled before → after |
| --- | ---: | ---: | ---: |
| 4 | 8 → 5 | 11.64 → 7.57 | 39.43 → 35.84 |
| 16 | 32 → 17 | 36.92 → 23.24 | 152.06 → 138.28 |
| 32 | 64 → 33 | 77.54 → 44.02 | 310.74 → 273.46 |

Every depth-32 pair saved 31 replacements. Recovery was faster in five
of six pairs. The ranges were 261–334 ms before and 256–285 ms after.
The installation call itself returned after 47.81 versus 13.55 ms.
Median peak worker RSS shifted from 333.0 to 319.2 MiB. Collected live
heap rounded to 130.39 MiB in both builds. Additions 25–32 still used
one replacement each and took 5.24 versus 5.65 ms.

One withdrawal followed by 32 individual activations explains the 33
turns. Each start still needs a running provider and a successful
publication. Concurrent queue work or pending session operations can
split a withdrawal across turns. The count is specific to this workload.

## Transactional activation

The Studio experiment on `codex/transactional-plugin-activation` updates a
snapshot provider with previously running snapshot consumers. Studio follows
capabilities from the changed provider through the waiting consumers. It
prepares the provider and then the consumers in dependency layers, retaining
installation order within each layer. Linked development plugins keep their
editor-driven reload behavior. The experiment leaves ordinary installs,
account restore and manual retry on their existing paths.

The draft reads and compiles the saved snapshots and verifies identities,
permissions and contracts. A prepared VM can satisfy a declared requirement
without entering the public broker. Plugin calls and notifications remain
unavailable during activation. The registry queue rechecks the generations
and requirements against the latest catalog, prepares contribution adapters
and replaces the account slot once. The manager publishes running status in
a signal batch after registry acceptance. The registry and the manager have
separate observation points.

Failure discards the private VMs in reverse preparation order. This rollback
starts **after withdrawal**. Old callbacks stay revoked, and the saved
snapshot and preferences remain on disk. A lifecycle error reported after
registry commit keeps the new rows. A manual retry can restart the provider
and let waiting consumers reconcile individually.

[Activation.lean](../language/Activation.lean) checks a proposed order
against a fixed catalog of matches and host-supplied compatibility and
generation decisions. Every successful requirement has exactly one match
which is live or earlier in the draft. Removing a required provider with no
earlier substitute invalidates the check. With fresh namespaces, success
has the same final ordered rows as sequential starts in that order.
Rejection or a failed check keeps the starting state and returns a
reverse-order release list. Previously revoked tokens remain unusable.
This proves properties of the model. The TypeScript graph search, VM
cleanup, sandbox, queue timing, persistent storage and host compatibility
checks are outside the proof.

### Paired activation measurements

Six alternating pairs of fresh Studio workers compared withdrawal only
(`e80ec45d29`) with draft activation (`04bef48ba6`) using Plankton
`bcfc07e82f42` throughout. The existing chain fixture verified the expected
number of running sessions after each edit. Times are medians in ms.

| Depth | Replacements before → after | Registry work before → after | Settled before → after |
| --- | ---: | ---: | ---: |
| 4 | 5 → 2 | 11.56 → 3.56 | 57.95 → 34.66 |
| 16 | 17 → 2 | 27.62 → 2.75 | 174.27 → 132.65 |
| 32 | 33 → 2 | 51.41 → 3.37 | 321.24 → 265.77 |

At depth 32 all six pairs saved 31 replacements. Recovery improved in five
pairs, with ranges of 273–420 ms before and 235–360 ms after. The caller
waits for the entire transaction. Median time to return from `install()`
increased from 15.32 to 265.76 ms. The individual VM starts, snapshot
reads and compilation still happen.

Peak worker RSS rose from 273.94 to 289.44 MiB. The ranges overlapped
(254–326 and 257–329 MiB). Collected live heap moved from 130.42 to
130.58 MiB. These measurements cannot isolate VM or draft allocation.
Compare only within this paired run. The earlier withdrawal experiment
used different workers.

## Method

The [fixture](../tools/studio-snapshots/registry.test.ts) loads the bundled
Studio registry in happy-dom and injects the personal plugin host beside
the normal personal plugin entry. It uses Studio's snapshot and TOML
serialization, in-memory file operations, real isolated plugin sessions,
command contributions and the publication queue. Each synthetic plugin
contributes one command. No command is invoked.

Timing starts with an already compiled candidate at the installation
manager, after the editor review and preview steps. It includes saving,
activation and publication. The end point is the manager's settled state
with every expected plugin running. Reopening a downstream snapshot can
include compilation. Physical disk latency, browser painting, interactive
approval, preview shutdown, KCL execution and brokered calls are outside
the measurement.

The chain timings checked running sessions directly. The reusable
fixture checks the manager's settings view of running sessions so it
also works on the builder branch. Both checks run outside timed intervals.

Each fresh worker installs 32 plugins in order. After 4, 16 and 32 installs
it updates plugin zero with the same capabilities and a higher version.
For each build, take the median of six workers. For ranges of additions
take each worker's median first. Compare builds within a branch. The two
branches differ beyond their dependency support.

## Reproduce

Use disposable Studio checkouts with their usual dependencies and generated
assets. Set `PLANKTON` to an absolute path to this repository. From each
Studio root, copy the fixture and Vitest config into an unused directory.

```sh
mkdir -p scripts/snapshot-perf
cp "$PLANKTON"/tools/studio-snapshots/*.ts scripts/snapshot-perf/
export VITE_ZOO_API_TOKEN=''
# Set FLAT=1 for the builder branch, FLAT=0 for the capability chain.
export FLAT=0
# Unset PLANKTON_ENTRY for Studio's bundled implementation.
# For a comparison, set it to the absolute path to the built dist/index.js
# copied with its dist directory under Studio's node_modules.
node_modules/.bin/vitest run --pool=forks --execArgv=--expose-gc \
  --mode=development --config scripts/snapshot-perf/vitest.config.ts
```

Save stdout separately per worker. Alternate build order for two builds
and use all six permutations for three. Run
`python3 "$PLANKTON/tools/studio-snapshots/summarize.py" build-*.log`
for each group of six successful runs. Build the TypeScript libraries with
`npm ci && npm run build` at each Plankton revision. Keeping copies of
`libraries/typescript/dist` under Studio's node_modules lets both use the
same Studio dependencies.
