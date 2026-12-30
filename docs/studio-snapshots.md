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

## Recovery profile

On Studio `04bef48ba6` and Plankton `bcfc07e82f42`, repeated setup of the
QuickJS engine dominated the 32-plugin update. Reusing the compiled engine
while still creating fresh guest VMs reduced median recovery by 66%.
Adding exact-source compilation reuse brought the observed reduction to
78%. These were benchmark experiments on that revision. See [Studio engine reuse](#studio-engine-reuse) for the subsequent implementation.

Six fresh workers per mode ran in interleaved order, using in-memory
file operations for comparison with the activation benchmark. The profile
adds a provider update after eight installs. These measurements are from
a new run. The earlier 266 ms and the new 238 ms are separate baselines.
All entries are median elapsed milliseconds.

| Affected plugins | Chain | One provider, direct consumers | Chain with engine reuse | Chain with both caches |
| ---: | ---: | ---: | ---: | ---: |
| 4 | 33.87 | 33.10 | 14.44 | 11.43 |
| 8 | 65.78 | 57.79 | 22.67 | 14.57 |
| 16 | 127.79 | 106.79 | 50.44 | 31.65 |
| 32 | 238.41 | 210.86 | 81.51 | 51.26 |

Doubling the number of affected plugins roughly doubled baseline
recovery on this range. A chain of 32 and a two-level graph with 31
consumers both started 32 VMs. A binary tree can still grow rapidly
with depth because each level adds twice as many distinct consumers.
The experiment does not prove a complexity bound. Provider searches,
dependency layers and contract checks can add nonlinear work.

| Phase at 32 | Chain | Engine reuse | Both caches |
| --- | ---: | ---: | ---: |
| Snapshot reads and verification | 5.05 | 16.20 | 8.53 |
| Plugin compilation | 16.82 | 13.62 | 0.00 |
| QuickJS module startup | 178.03 | 11.60 | 10.21 |
| Remaining VM setup and activation | 20.54 | 18.29 | 17.70 |
| Two registry replacements | 3.21 | 3.25 | 3.01 |
| Saving preferences and snapshot | 0.76 | 0.85 | 0.68 |
| Other | 13.54 | 15.47 | 11.95 |
| Total range | 211–297 | 68–125 | 48–127 |

The module step fell by about 166 ms. Source caching eliminated 31
recompilations but the full difference between the two cached medians
cannot be attributed to compilation. Read time also varied. The median
peak worker RSS was 340.4, 314.9 and 317.6 MiB respectively. Live heap
after collection was 130.50, 130.57 and 130.43 MiB. Neither the small
plugins nor the short run establish long-term cache costs.

### Local file check

A separate check used temporary directories, Studio's coordinated file
operations, NodeFS and the same snapshot verifier. At 32 plugins the
median across three fresh workers was 224.07 ms normally, 104.38 ms
with engine reuse and 82.78 ms with both caches. Reads and verification
accounted for 14.49, 36.97 and 35.70 ms respectively. The baseline and
engine-only runs alternated, followed by three runs with both caches.
These files were just written and could be in the OS cache. The fixture
does not measure cold disks, remote storage or browser persistence.
Once engine setup gets cheaper it is worth testing bounded concurrent
reads, retaining verification and checking revocations before publication.

### What the profiler measures

The [profile fixture](../tools/studio-snapshots/recovery.test.ts) measures
wall time in the same Studio host and checks that a provider update causes
two replacements. At size 32 it verifies 31 snapshot reads, 32 fresh
runtimes and 32 distinct WebAssembly memories. The replacement provider
is already compiled at the start of the timer. Dependent reads include
digest verification and decoding. Compilation includes manifest parsing,
Sucrase transformation and module checks. QuickJS module startup includes
loading the embedded engine and instantiation. That interval is nested
inside runtime creation and is subtracted to obtain the remaining VM
time, including context setup, bridge installation and guest activation.
The remainder includes dependency checks, withdrawal, cleanup, scheduling
and any work outside those timed calls. Async wall times can include GC
and contention. The fixture does not measure CPU samples.

The engine experiment observes the first QuickJS instantiation in an
isolated test worker, immediately restores the spy, then passes the
compiled WebAssembly module to QuickJS via `newVariant`. Studio still
creates a new instance and guest context for every generation. No VM,
guest heap, permission grant or callback passes from an old generation to
a new one. A production implementation should package the matching engine
binary explicitly and cache its compiled module per engine build. The
test spy belongs only in the benchmark.

The source experiment retains successful compilation results by exact
source text in the worker. Every consumer still reads and verifies its
snapshot. A production cache should be bounded, scoped to the account
and invalidated on compiler or SDK changes. Continue checking current
permissions, contracts and provider availability on each activation.

### Perceived latency

`install()` currently includes the transaction outcome. A separate saved
acknowledgement could let the editor show “Saved, activating…” and keep
working while a readiness promise tracks publication or failure. Only
the final publication can establish that commands are ready. During
that interval revoked callbacks must stay unavailable. This is an API
and UX option, independent of the measured code reuse.

## Studio engine reuse

Studio `55cfc8d159` compiles the QuickJS WebAssembly asset once per
renderer on demand. Concurrent starts await the same compilation. Each
plugin generation still instantiates its own engine, linear memory,
callbacks and context. Failed fetches and compilations allow a retry.
Neither plugin source nor a live VM is cached.

The comparison below uses Studio `04bef48ba6` as the baseline and the same
optimized Plankton entry on both branches. Run the recovery profile below
with `PROFILE=1 REUSE_ENGINE=0 REUSE_SOURCE=0` on both revisions. This
keeps the profiler's experimental caches disabled. Alternate which revision
runs first in each pair. The profiler rejects repeated memory identities
and checks that each update performs two registry replacements.

Median provider update time in milliseconds across six pairs of fresh
Vitest workers with in-memory file operations follows.

| Affected plugins | Baseline | Studio engine reuse |
| ---: | ---: | ---: |
| 4 | 31.73 | 14.97 |
| 8 | 57.87 | 18.73 |
| 16 | 105.93 | 38.38 |
| 32 | 214.90 | 70.83 |

At 32 plugins, engine setup fell from 160.96 to 10.97 ms. Total time
fell 67%, close to the 66% in the earlier experiment. The observed
ranges were 208.94–221.66 and 66.01–158.20 ms. The first install took
27.56 and 26.27 ms respectively. Vitest serves the binary as a data URL,
so these first installs exclude real network latency. Browser and Electron
smoke tests exercised the separately emitted asset over HTTP and from disk.

Four further pairs used `DISK=1` with Studio's file scheduler and a
new temporary directory per worker. The OS file cache may be warm.
At 32 plugins median recovery fell from 244.88 to 107.27 ms (56%).
Engine startup fell from 171.12 to 12.85 ms. Snapshot reads and
verification rose from 18.55 to 37.39 ms. These timings include waiting
and GC, and the cause of the increase remains unresolved. Peak worker
resident size fell from 352.19 to 316.26 MiB. The live JS heap increased
from 131.24 to 133.93 MiB.

### Memory at 32 plugins

Median MiB across the six in-memory pairs. Run with `--expose-gc` to
collect twice before sampling the live registry and again one event-loop
turn after awaiting disposal. Peak resident size is sampled through the
live phase. All values cover the worker including Studio and the test
harness. Array buffers are part of external memory.

| Worker metric | Baseline | Studio engine reuse |
| --- | ---: | ---: |
| Peak resident size | 341.75 | 322.81 |
| Live resident size | 335.06 | 316.31 |
| Live JS heap | 130.15 | 132.81 |
| Live external memory | 40.27 | 24.92 |
| Live array buffers | 32.82 | 17.46 |
| Resident size after disposal | 327.16 | 308.63 |
| JS heap after disposal | 126.08 | 128.70 |
| External memory after disposal | 24.92 | 24.92 |

The 15.36 MiB live buffer difference closely matches 32 copies of the
503,134-byte engine binary. These counters cannot attribute individual
allocations. The additional 2.62 MiB of JS heap after disposal includes
any differences in test asset loading. The compiled module remains
available for the renderer lifetime. These samples cannot isolate its
native code size or predict absolute packaged Studio memory use.

## Recovering unchanged consumers

Studio `d561a0ff3b` reads up to four files ahead during a provider update.
Each consumer still goes through the account storage reader, including its
size bound, SHA-256 check against the saved reference and strict UTF-8
decoder. An exact text match with that consumer's previously running
source lets Studio reapply its compiler output. The draft holds references
to the existing source objects. There is no persistent cache or timestamp
heuristic. VM isolation, dependency order and permission checks still apply.

The verification point is the read. A missing or altered file at that
point fails the whole draft. A later edit can only be detected by a
subsequent read. The filesystem offers no atomic multi-file snapshot.
The benchmark updates one provider after 4, 8, 16 and 32 installs. At
32 plugins the profiler checked 31 reads, zero dependent compilations,
32 fresh VM memories and two registry replacements on every update.
The baseline performed 31 dependent compilations.

Five worker pairs per storage mode alternated execution order against
Studio `55cfc8d159`. Both used the same optimized Plankton build.
Median recovery times in milliseconds follow.

| Plugins | Local files before | Local files after | In memory before | In memory after |
| ---: | ---: | ---: | ---: | ---: |
| 4 | 28.07 | 30.08 | 16.52 | 13.05 |
| 8 | 32.12 | 19.40 | 19.62 | 14.68 |
| 16 | 58.66 | 38.26 | 38.96 | 28.91 |
| 32 | 101.31 | 74.76 | 73.46 | 49.30 |

For 32 plugins on local files the time with one or more snapshot reads
outstanding outside VM startup fell from 35.98 to 28.50 ms. This includes
verification, scheduling and any other work during that interval. The
compiler phase fell from 14.05 ms to zero. The total update ranges were
97.27–132.02 and 72.13–82.71 ms. Four-plugin local updates had a 2.01 ms
higher median with overlapping ranges. These small sources and warm files
do not establish a speedup for every workload.

### Memory during recovery

Median worker MiB at 32 plugins. The live and released measurements use
the same forced collection procedure as the engine comparison above.

| Metric | Local files before | Local files after | In memory before | In memory after |
| --- | ---: | ---: | ---: | ---: |
| Peak resident size | 327.97 | 330.88 | 322.00 | 322.77 |
| Live JS heap | 133.94 | 133.91 | 132.82 | 132.78 |
| Live external memory | 24.91 | 24.91 | 24.92 | 24.92 |
| JS heap after disposal | 129.84 | 129.81 | 128.72 | 128.70 |

Concurrent reads can temporarily hold more bytes. The process peak also
includes startup and the rest of Studio. These measurements cannot isolate
peak allocation by the draft or predict memory for maximum-size sources.

To reproduce, use the recovery profile below on each Studio revision with
`REUSE_ENGINE=0 REUSE_SOURCE=0`. Set `DISK=1` for local files and
`DISK=0` for in-memory storage. Set `RECOVERY_PREFETCH=1` only for the
new revision. That flag changes the expected compiler count in the profiler.
Studio selects its own recovery behavior.

## Session snapshots

Studio `592612196b` pins the source and generated JavaScript for each
installation in the account's current plugin manager. The manager already
owns the lifecycle and the storage subscription. Successful installation
verifies the approved bytes on save. The first load from disk verifies the
digest and decodes strict UTF-8. Dormant installations wait until enabled.
Failed loads can be retried.

Provider updates, retries and re-enabling a loaded snapshot reuse the
same compiler output. Each activation rechecks the plugin identity,
contracts and grants and creates a fresh VM. Reinstalling or removing an
installation retires its pin. Reloading installed plugins, including after
another window publishes preferences, discards all pins. Account teardown
and restart also end reuse. Development links keep their usual behavior.

The guarantee changes from detecting damage on each recovery read to
executing the same verified code until the next load. An edited or missing
file cannot supply code during that period. It also cannot stop an already
loaded plugin from being activated again. A transient edit may escape
detection entirely. Disable or uninstall for immediate withdrawal. Reload
to check enabled copies against the saved references. As before, the
reference itself must be trusted.

### Local file measurements

Compare Studio `d561a0ff3b` with `592612196b` using the same optimized
Plankton build and alternating which revision runs first. Both revisions
skip compilation of unchanged consumers. At 32 plugins the profiler checks
31 dependent reads on the earlier revision and zero on the new one.
Both require 32 distinct VM memories per update and two registry replacements.

Three pairs of fresh workers each updated the same provider nine times
at 32 plugins. Median recovery fell from 81.22 to 51.28 ms (37%).
The worker medians ranged from 79.85 to 102.40 ms before and 48.28 to
52.67 ms after. Median JS heap was 134.18 versus 133.97 MiB and peak
resident size was 333.30 versus 344.66 MiB.

An earlier five-pair run with one update at each chain size had more
variation. The table shows median milliseconds. At 32 plugins, ranges
were 84.41–119.48 and 45.88–198.38 ms.

| Plugins | Verify on recovery | Session snapshots |
| ---: | ---: | ---: |
| 4 | 23.04 | 20.14 |
| 8 | 26.04 | 26.91 |
| 16 | 45.93 | 45.72 |
| 32 | 89.27 | 73.40 |

### Memory and source size

The following values are median MiB for entire Vitest workers at 32
plugins. The standard workload used five pairs. Three additional pairs
added a 64 KiB ASCII comment to each source, increasing the total by
2 MiB without adding commands. Those workers also disabled the root
provider and checked that all consumers stopped before sampling again.

| Worker metric | Standard before | Standard after | Padded before | Padded after |
| --- | ---: | ---: | ---: | ---: |
| Live JS heap | 133.93 | 133.81 | 138.08 | 138.01 |
| Live external memory | 24.91 | 24.91 | 24.91 | 24.91 |
| JS heap with chain stopped | — | — | 137.87 | 137.78 |
| JS heap after disposal | 129.82 | 129.72 | 137.63 | 137.54 |
| Peak resident size | 294.52 | 315.72 | 340.17 | 289.52 |

The map references existing compiler results. Sessions already retain
their latest source across stops. No increase in retained JS heap was
apparent here. Peak resident memory moved in opposite directions, so
the process peaks cannot establish the map's allocation cost. Forced
collection does not guarantee disposal of all worker references.

The padded workload had median recovery of 127.38 ms before and
132.89 ms after, with ranges 112.20–291.37 and 84.49–159.32 ms.
These three pairs showed no reliable speedup. Larger input still needs
to be evaluated in each fresh VM.

Use the recovery profile below with `DISK=1 REUSE_ENGINE=0 REUSE_SOURCE=0`.
Set `RECOVERY_PREFETCH=1` on the baseline and `SESSION_SNAPSHOTS=1` on
the new revision to select the assertions. Run separate pairs with
`REPEAT_UPDATES=1` for nine updates per worker at 32 plugins or
`LARGE_SNAPSHOTS=1` for the padded source and stopped-chain sample.
The profile script takes medians within each worker before combining workers.

## Background snapshot verification

Studio `648ec688a5` checks the bytes of installed snapshots against the
references in the current account session. The timer waits five seconds
between serial passes. A busy installation manager delays the next attempt
by 250 ms. The monitor owns no activation, grants or VM state. A mismatch
or read failure warns in Settings while the verified build remains usable.

### Detection and cost

In each of two local-file workers, the fixture installed 32 plugins,
waited for a clean scan, flipped one byte in the last saved copy, observed
the manager warning on the next pass, restored the original bytes and
checked that the following pass cleared the warning. All 32 plugins stayed
active. The padded case adds a 64 KiB comment to each plugin.

| Measurement | Standard | Padded |
| --- | ---: | ---: |
| Edit to warning in manager | 5.030 s | 5.020 s |
| Median elapsed time per scan | 18.85 ms | 23.62 ms |
| Mean process CPU per scan | 25.38 ms | 30.92 ms |
| Approximate share of one core | 0.51% | 0.62% |
| JS heap before scans | 133.91 MiB | 138.11 MiB |
| JS heap after scans | 133.94 MiB | 138.02 MiB |
| External memory before scans | 24.91 MiB | 24.91 MiB |
| External memory after scans | 24.91 MiB | 25.04 MiB |

The CPU estimate divides mean user plus system CPU time by the five-second
delay. Each sample covers the first file check through the last result,
including unrelated worker activity during that window. It excludes
rendering alerts. Heap samples follow forced collection. Neither worker
exceeded its previous peak resident size during the three scans. The padded
fixture logically rereads about 2 MiB per pass, potentially from OS cache.
These are small samples on a warm local filesystem. Detection can take
longer with busy accounts, background timer throttling or slower storage.
An edit reversed between scans can still escape detection. Preferences
themselves are outside the scan.

### Activation

Three pairs of workers alternated order against Studio `592612196b` with
nine provider updates each at 32 plugins. Median recovery was 49.00 ms
before and 48.16 ms after. Worker medians ranged from 47.62 to 49.25 ms
and 47.48 to 50.23 ms respectively. Live heap was 133.96 and 134.03 MiB.
These updates finished before the first scan. A separate Studio test holds
a check open through replacement and verifies that its late result is
ignored. That test establishes independence from the pending read but
does not measure contention for a busy disk.

Use the recovery profile with `DISK=1 SESSION_SNAPSHOTS=1` and
`REPEAT_UPDATES=1` for the activation comparison. Add `OVERLAP_SCAN=1` on the new revision for the paired timing test.
For the monitor measurement on the new revision, replace `REPEAT_UPDATES=1` with
`CHECK_INTEGRITY=1`. Add `LARGE_SNAPSHOTS=1` for the padded case.
Read `INTEGRITY_RESULT` alongside `SNAPSHOT_RESULT` in each worker log.

## Method

The [fixture](../tools/studio-snapshots/scenario.ts) loads the bundled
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

### Profile snapshot recovery

Use the same command and directory as above on the transactional activation
branch with the optimized Plankton entry. Set `PROFILE=1` and start a fresh
process for each sample. The profile includes an additional update at eight
plugins. Leave the other flags unset unless shown.

| Mode | Additional environment |
| --- | --- |
| Chain baseline | — |
| Direct consumers | `STAR=1` |
| Reuse compiled QuickJS | `REUSE_ENGINE=1` |
| Reuse QuickJS and plugin compilation | `REUSE_ENGINE=1 REUSE_SOURCE=1` |
| Local files | `DISK=1`, optionally with the cache flags above |

Keep a separate log per worker and group by mode. Run
`python3 "$PLANKTON/tools/studio-snapshots/profile.py" mode-*.log`.
The `read` column counts time with any snapshot read outstanding outside
VM startup. Older logs use summed serial reads. The `module` column is QuickJS engine setup and `vm` is the remainder of
runtime creation. `other` is calculated within each worker before taking
medians. Do not sum independently rounded medians to reconstruct totals.
