# Plankton

Plankton lets features join and leave a running application. Each feature
declares what it contributes and which resources it needs. A **registry**
assembles those declarations and keeps shared resources alive for as long
as anyone in the registry needs them.

## Conceptual overview

Imagine a neighborhood noticeboard. The courtyard advertises a seed swap.
The bike co-op can temporarily take over the marquee to offer free charging.
Both use the same solar feed. When the co-op leaves, the seed swap should
reappear immediately and the solar feed should stay connected.

Plankton answers two questions independently.

### What should people see?

A **facet** defines how to combine contributions into one value. The
noticeboard collects a list of messages. A **binding** supplies one message
to that list. Each feature can contribute without knowing who else does.

The registry orders contributions by precedence, breaking ties in declaration
order. Within a facet, the first contribution for each **key** wins.
Both notices use the key `marquee`, so the co-op's higher-priority message
temporarily hides the courtyard's. A notice with a different key can appear
alongside either one.

A **service** is useful when a caller needs one provider, such as a way to
unlock a bike. After selection, zero providers means the service is missing,
one makes it available, and several are a conflict.

### What must stay alive?

A **factory** creates an instance. It declares its dependencies and can
export a value to its consumers. Follow the arrows to see what each
factory needs.

```text
Courtyard ───┐
             ├──▶ Solar feed ──▶ Microgrid
Bike co-op ──┘
```

The registry connects the microgrid first, then the feed. Both consumers
get the same feed instance. **Losing the marquee does not release the
courtyard's dependency.** Removing the last consumer disconnects the feed
before the grid.

### How does the application change?

A binding, a factory or a group of extensions is an **extension**. A
**slot** holds a group whose children can be replaced while the slot stays
in place. The application can express the whole change in three steps.

```ts
const neighborhood = slot([courtyard])
await app.configure([neighborhood])                     // Seed swap
await app.replace(neighborhood, [courtyard, bikeCoop])  // Free charging
await app.replace(neighborhood, [courtyard])            // Seed swap
```

In the TypeScript registry, replacement prepares the new instances before
publishing their contributions together. If preparation fails, the registry
cleans up the new instances and keeps the previous configuration visible.
A successful change retires resources that are no longer needed.

Use a declared dependency when a factory needs a particular instance to do
its work. Use an **observation** when a consumer should follow a changing
value, such as the current list of notices, while staying mounted.

## Choose a native library

**Write your application in TypeScript, Rust, Elm or Forth.** The native
libraries include their generated code. Native builds use their own toolchains.
Application authors never need to install Lean or write a Lean program.

| Library | What to use | Handwritten application |
| --- | --- | --- |
| [TypeScript](libraries/typescript) | `@kittycad/plankton` ESM package with declarations, reactive registry and `@kittycad/plankton/ordered` | [main.ts](examples/typescript/main.ts) |
| [Rust](libraries/rust) | `plankton-rust` crate with typed registry, signals, async lifecycle and ordered edits | [main.rs](examples/rust/src/main.rs) |
| [Elm](libraries/elm) | `Plankton` and `Plankton.*` source modules for immutable registries and ordered edits | [Main.elm](examples/elm/src/Main.elm) |
| [Forth](libraries/forth) | `plankton.fs` for Gforth snapshots, ordered edits and ownership identities | [main.fs](examples/forth/main.fs) |

These are local packages and source distributions. No registry download of
Plankton is required. Platform capabilities vary. All four track resource lifetimes.
TypeScript and Rust provide live registries. Elm returns effects from pure
state transitions. Gforth runs synchronous hooks on snapshot publication.

## Run an application

All four examples simulate the same connections and print the same trace.
The solar feed reports a constant surplus. Adding and removing the co-op
changes which notice appears.

```text
Microgrid connected
Solar feed connected
Seed swap in the courtyard
Surplus solar! Charge your bike for free
Seed swap in the courtyard
Solar feed disconnected
Microgrid disconnected
```

### One registry, two consumers

| Active factories | Visible notice | Solar feed |
| --- | --- | --- |
| Courtyard | Seed swap | Connect |
| Courtyard and bike co-op | Free charging | Keep |
| Courtyard | Seed swap | Keep |
| Neither | None | Disconnect |

The application uses one registry. It never counts references itself.
[Lean checks the ownership strategies](language/README.md#ownership-at-publication)
at the boundary of each complete graph update.

The TypeScript and Rust examples replace the children of a slot. Elm
publishes successive immutable registry values and returns effects for the
host. Gforth configures groups of owner and contribution rows in one batch.
Here is the TypeScript application.

```ts
import { contribute, Facet, factory, Registry, slot } from '@kittycad/plankton'

const notices = new Facet('notices', (items: readonly string[]) => items)
const grid = factory({
  create: () => ({
    exports: {},
    start() {
      console.log('Microgrid connected')
      return () => console.log('Microgrid disconnected')
    },
  }),
})

const solarFeed = factory({
  dependencies: { grid },
  create: () => ({
    exports: { surplus: true },
    start() {
      console.log('Solar feed connected')
      return () => console.log('Solar feed disconnected')
    },
  }),
})

const courtyard = factory({
  dependencies: { solarFeed },
  create: ({ solarFeed }) => ({
    items: [
      contribute(
        notices,
        () =>
          solarFeed.surplus
            ? 'Seed swap in the courtyard'
            : 'Seed swap indoors',
        { key: 'marquee' }
      ),
    ],
  }),
})

const bikeCoop = factory({
  dependencies: { solarFeed },
  create: ({ solarFeed }) => ({
    items: solarFeed.surplus
      ? [
          contribute(
            notices,
            () => 'Surplus solar! Charge your bike for free',
            {
              key: 'marquee',
              precedence: 'high',
            }
          ),
        ]
      : [],
  }),
})

const neighborhood = slot([courtyard])
await using app = new Registry()
await app.configure([neighborhood])
console.log(app.get(notices).join(', '))
await app.replace(neighborhood, [courtyard, bikeCoop])
console.log(app.get(notices).join(', '))
await app.replace(neighborhood, [courtyard])
console.log(app.get(notices).join(', '))
await app.replace(neighborhood, [])
```

Run any one of the following from the repository root.

### TypeScript · Node 24 and npm

```sh
npm ci
npm run build
(cd examples/typescript && npm ci && npm start)
```

To take the library to another project, run `npm pack --workspace @kittycad/plankton`
after `npm ci` and install the resulting tarball there. Applications share
one `@preact/signals-core` instance with Plankton. See the [npm release checklist](CONTRIBUTING.md#npm-release-candidate) for packaging and Studio checks.

### Rust · Cargo and Rust 1.88 or newer

```sh
cargo run --locked --manifest-path examples/rust/Cargo.toml
```

The [example manifest](examples/rust/Cargo.toml) shows how to use the crate
as a path dependency. The application supplies its own async executor.

### Elm · Elm 0.19.1 and Node

```sh
(cd examples/elm && elm make src/Main.elm --optimize --output=main.js && node run.cjs)
```

Add `libraries/elm/src` to your application’s `source-directories`.
The sample uses Node to print the Elm worker’s output.

### Forth · Gforth

```sh
gforth examples/forth/main.fs
```

Load `libraries/forth/plankton.fs` once from your own program. The current
implementation targets 64-bit Gforth and uses a fixed arena.

### Check all four

With Node 24, npm, Rust, Cargo and Gforth installed, run `npm ci` followed by
`npm run apps`. npm supplies the Elm compiler. The [client check](tools/check-clients.mjs)
builds in a fresh directory, excludes Lean tools from the search path and
compares every output with the expected trace. The corresponding
[CI job](.github/workflows/verify.yml) checks out only the native inputs and tools.

## For maintainers

[Lean](language) defines reference semantics and proves properties of the
models. `npm run generate` regenerates the checked-in library code, including
selection and lifecycle decisions, from those definitions. Handwritten native
code supplies the public APIs and platform operations. `npm run check:generated`
checks for drift. See [CONTRIBUTING.md](CONTRIBUTING.md) for toolchains and
the [target guide](docs/targets.md) for adding another language.

Measure ordered edits and peak resident memory on all four targets with
`npm run bench`. Run `npm run bench:cleanup` to measure TypeScript and Rust
registry replacements. Both write JSON to `reports/`. See the
[measurement guide](docs/targets.md#process-memory) for workloads and units, and the
[cleanup page comparison](docs/cleanup-measurements.md),
[graph acquisition measurements](docs/acquisition-measurements.md)
and [Studio plugin toggle results](docs/studio-acquisition.md).

The [optional Lean DSL](language/PlanktonPrelude/Forms.lean) lets maintainers
write reference clients, proofs and cross-language fixtures. Here are the
same declarations in both spellings. Each pair is an alternative.

| ASCII | Unicode | Meaning |
| --- | --- | --- |
| `facet panels : Panel via Prelude.collect` | `Σ panels : Panel via Prelude.collect` | Collect panel contributions |
| `service editing : Document` | `★ editing : Document` | Declare a document service |
| `factory paper : Document := openDoc()` | `⚙ paper : Document := openDoc()` | Acquire a document |
| <code>[self &#124;- editing]</code> | `[self ↦ editing]` | Provide the factory’s instance |
| `[panels <- page]` | `[panels ← page]` | Contribute a deferred value |
| `group app [editor, sidebar]` | `≡ app [editor, sidebar]` | Compose extensions |
| `slot sidebar [loud]` | `⊔ sidebar [loud]` | Hold replaceable children |
| `~ paint(panels)` | `∿ paint(panels)` | Observe a live value |
| `~! paint(panels)` | `∿! paint(panels)` | Require a subscription with cleanup |
| `Panel -> Panels` | `Panel → Panels` | Specify a facet’s input and output types |

A factory declares dependencies in its constructor arguments. In
`factory editor : View := attach(paper) []`, the editor depends on
`paper`. The platform decides how to track the lifetime of that resource.

[Workspace.lean](language/Workspace.lean) proves that the ASCII and Unicode
workspace examples elaborate to the same program. Its generated applications
are test clients. They exercise the libraries alongside the independently
written native examples above.

## Explore the model

- [When can a replacement reuse later siblings?](language/README.md#dynamic-checkpoint-reuse) See the [proof](language/Checkpoint.lean) and [counterexamples](language/CheckpointTests.lean).
- [Cleanup across resources](language/README.md#cleanup-across-resources) and [replacement and rollback proofs](language/CleanupOrder.lean)
- [Ownership equivalence proof](language/OwnershipEquivalence.lean) and [first acquisition and last release proofs](language/SharedOwnership.lean)
- [Language guide](language/README.md) and [platform requirements](language/Portability.lean)
- [Facet-local order and ownership](language/README.md#facet-local-order-and-ownership) and [equivalence proofs](language/LocalEquivalence.lean)
- [Stable ordering](language/StableOrder.lean) and [complexity bounds](language/Complexity.lean)
- [Open question · Incremental aggregation](docs/questions/001-incremental-aggregation.md)
- [Open question · Retained children](docs/questions/002-branch-acquisition.md)
- [Open question · Withdrawing dependent plugins](docs/questions/003-plugin-publication.md)

Lean checks the reference models. Generated conformance traces give finite
evidence for native implementations. They do not establish universal
correctness of the emitters or foreign runtimes.

## Origins

Extracted from Zoo Design Studio ([KittyCAD/modeling-app](https://github.com/KittyCAD/modeling-app))
under the [MIT license](LICENSE). The standalone history starts with a snapshot.

| Source package | Source revision |
| --- | --- |
| `packages/plankton-lean` and `packages/plankton` | `441fe745ce6aac4b89c8868a0f5b04c9e55feec2` |
| `packages/plankton-rust` | `745473aeb1363b6c3d52ae4b8e787211fc05a99b` |
| `packages/plankton-elm` | `271813d389e828a3eb0306869af0a71195b7c5a3` |

The two native registries include the language snapshot’s host patch.
Builds use only files from this repository and their declared dependencies.
