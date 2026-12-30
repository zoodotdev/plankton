# Plankton

Plankton is a family of libraries for composing application extensions.
A **facet** collects contributions, a **service** selects a provider, and a
**factory** manages an instance and its dependencies.

**Write your application in TypeScript, Rust, Elm or Forth.** The native
libraries include their generated code. Native builds use their own toolchains.
Application authors never need to install Lean or write a Lean program.

| Library | What to use | Handwritten application |
| --- | --- | --- |
| [TypeScript](libraries/typescript) | `plankton` ESM package with declarations, reactive registry and `plankton/ordered` | [main.ts](examples/typescript/main.ts) |
| [Rust](libraries/rust) | `plankton-rust` crate with typed registry, signals, async lifecycle and ordered edits | [main.rs](examples/rust/src/main.rs) |
| [Elm](libraries/elm) | `Plankton` and `Plankton.*` source modules for immutable registries and ordered edits | [Main.elm](examples/elm/src/Main.elm) |
| [Forth](libraries/forth) | `plankton.fs` for Gforth snapshots, ordered edits and ownership identities | [main.fs](examples/forth/main.fs) |

These are local packages and source distributions. No registry download of
Plankton is required. Platform capabilities vary. All four track resource lifetimes.
TypeScript and Rust provide live registries. Elm returns effects from pure
state transitions. Gforth runs synchronous hooks on snapshot publication.

## Run an application

A neighborhood noticeboard advertises a seed swap. When the rooftop
panels produce more power than the block needs, the bike co-op posts a
higher-priority notice under the same key, `marquee`. As clouds roll in,
the co-op withdraws its notice and the original message reappears.

One registry holds the neighborhood. Two factories, the courtyard and
bike co-op, both depend on the same solar feed. The feed depends on the
microgrid. Plankton connects the grid first, keeps both connections alive
as the co-op comes and goes, and disconnects the feed before the grid
when the last consumer leaves. Log messages simulate the connections.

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

The marquee key decides which notice wins. Dependencies decide which
resources stay alive. The courtyard still uses the feed while the bike co-op
has the winning notice. No application counts references or opens a second
registry. [Lean checks the ownership strategies](language/README.md#ownership-at-publication)
at the boundary of each complete graph update.

The TypeScript and Rust examples replace the children of a slot. Elm
publishes successive immutable registry values and returns effects for the
host. Gforth configures groups of owner and contribution rows in one batch.
Here is the TypeScript application.

```ts
import { contribute, Facet, factory, Registry, slot } from 'plankton'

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

To take the library to another project, run `npm pack --workspace plankton`
after `npm ci` and install the resulting tarball there. Applications share
one `@preact/signals-core` instance with Plankton. The archive also includes
the source paths used by [Zoo Design Studio](libraries/typescript/README.md#zoo-design-studio).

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
[cleanup page comparison](docs/cleanup-measurements.md) and
[graph acquisition measurements](docs/acquisition-measurements.md) for results.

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

- [Cleanup across resources](language/README.md#cleanup-across-resources) and [replacement and rollback proofs](language/CleanupOrder.lean)
- [Ownership equivalence proof](language/OwnershipEquivalence.lean) and [first acquisition and last release proofs](language/SharedOwnership.lean)
- [Language guide](language/README.md) and [platform requirements](language/Portability.lean)
- [Facet-local order and ownership](language/README.md#facet-local-order-and-ownership) and [equivalence proofs](language/LocalEquivalence.lean)
- [Stable ordering](language/StableOrder.lean) and [complexity bounds](language/Complexity.lean)
- [Open question · Incremental aggregation](docs/questions/001-incremental-aggregation.md)
- [Open question · Retained children](docs/questions/002-branch-acquisition.md)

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
