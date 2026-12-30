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

The [next experiment](questions/003-plugin-publication.md) asks whether
Studio can combine withdrawals while preserving immediate revocation.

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
