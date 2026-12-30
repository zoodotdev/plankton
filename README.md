# Plankton

Plankton lets features join and leave a running application. Each feature
declares what it contributes and which resources it needs. A **registry**
assembles those declarations and keeps shared resources alive for as long
as anyone in the registry needs them.

## An example: which command handles Escape?

In a drawing editor, Escape normally clears the selection. While the line
tool is active, Escape should cancel the line instead.

```ts
import { contribute, Facet, Registry, slot } from '@kittycad/plankton'

const escape = new Facet('Escape', (commands: readonly string[]) => commands.at(0))
const clear = contribute(escape, () => 'clearSelection')
const cancel = contribute(escape, () => 'cancelLine', { precedence: 'high' })
const tool = slot([])

await using app = new Registry()
await app.configure([clear, tool])
console.log(app.get(escape)) // clearSelection

await app.replace(tool, [cancel])
console.log(app.get(escape)) // cancelLine

await app.replace(tool, [])
console.log(app.get(escape)) // clearSelection
```

The **facet** picks the first command in priority order. The **slot** holds
the active tool's contributions. Emptying it restores the default without
the line tool needing to know what the default was.

## Choose a native library

**Write your application in TypeScript, Rust, Elm, Forth or C.** The native
libraries include their generated code. Native builds use their own toolchains.
Application authors never need to install Lean or write a Lean program.

| Library | What to use | Handwritten application |
| --- | --- | --- |
| [TypeScript](libraries/typescript) | `@kittycad/plankton` ESM package with declarations, reactive registry and `@kittycad/plankton/ordered` | [main.ts](examples/typescript/main.ts) |
| [Rust](libraries/rust) | `plankton-rust` crate with typed registry, signals, async lifecycle and ordered edits | [main.rs](examples/rust/src/main.rs) |
| [Elm](libraries/elm) | `Plankton` and `Plankton.*` source modules for immutable registries and ordered edits | [Main.elm](examples/elm/src/Main.elm) |
| [C](libraries/c) | C11 source, synchronous registry, dependency cleanup and persistent ordered edits | [main.c](examples/c/main.c) |
| [Forth](libraries/forth) | `plankton.fs` for Gforth snapshots, ordered edits and ownership identities | [main.fs](examples/forth/main.fs) |

These are local packages and source distributions. No registry download of
Plankton is required. Platform capabilities vary. All five track resource lifetimes.
TypeScript and Rust provide live registries. Elm returns effects from pure
state transitions. Gforth and C run synchronous hooks on snapshot publication.

## Run an application

The five linked applications exercise the same change in each language.
Two features share a resource. Removing one keeps the resource alive.
Removing the last one releases it.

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

### C · C11 compiler

```sh
cc -std=c11 -Ilibraries/c examples/c/main.c libraries/c/plankton.c -o /tmp/notices
/tmp/notices
```

Copy `libraries/c` into your project and include `plankton.h`.

### Forth · Gforth

```sh
gforth examples/forth/main.fs
```

Load `libraries/forth/plankton.fs` once from your own program. The current
implementation targets 64-bit Gforth and uses a fixed arena.

## Explore the model

[Lean](language) defines the reference semantics and proves properties of the
models. The native libraries combine generated algorithms with handwritten
APIs and platform code. Conformance tests compare their behavior with Lean
on finite cases.

See [CONTRIBUTING.md](CONTRIBUTING.md) to build the models, regenerate
the libraries, or run the tests and benchmarks.

- [Unified replacement theorem](language/README.md#unified-replacement-theorem) and [Lean proof](language/Unified.lean)
- [When can a replacement reuse later siblings?](language/README.md#dynamic-checkpoint-reuse) See the [proof](language/Checkpoint.lean) and [counterexamples](language/CheckpointTests.lean).
- [Cleanup across resources](language/README.md#cleanup-across-resources) and [replacement and rollback proofs](language/CleanupOrder.lean)
- [Ownership equivalence proof](language/OwnershipEquivalence.lean) and [first acquisition and last release proofs](language/SharedOwnership.lean)
- [Language guide](language/README.md) and [platform requirements](language/Portability.lean)
- [Facet-local order and ownership](language/README.md#facet-local-order-and-ownership) and [equivalence proofs](language/LocalEquivalence.lean)
- [Stable ordering](language/StableOrder.lean) and [complexity bounds](language/Complexity.lean)
- [Open question · Incremental aggregation](docs/questions/001-incremental-aggregation.md)
- [Open question · Retained children](docs/questions/002-branch-acquisition.md)
- [Open question · Withdrawing dependent plugins](docs/questions/003-plugin-publication.md)

## Acknowledgments

[Leonardo de Moura’s account on The Peterman Pod at 6:05](https://youtu.be/KzdYKeAqWhY?t=365)
of [Kim Morrison’s lean-zip](https://github.com/kim-em/lean-zip) inspired
Plankton’s approach to optimization. Every change to the Lean codec had to
preserve the proof that decompressing compressed data recovers the input.
Plankton applies the same idea to [incremental updates](language/Unified.lean)
by proving that they agree with full recomputation in the Lean model.

[Roc’s platform model](https://www.roc-lang.org/docs/stable/langref/platforms/)
inspired the [division of responsibilities](language/README.md#who-calls-whom)
between Plankton and its host. The [TypeScript library](libraries/typescript/src/algebra.ts)
uses [Preact Signals](https://github.com/preactjs/signals) for reactive reads.
[Lean](https://lean-lang.org/) provides the language and proof checker for
the reference models.

Related designs include [CodeMirror’s ordered facets](https://github.com/codemirror/website/blob/main/site/examples/config/index.md)
and [OSGi’s dynamic service bindings](https://docs.osgi.org/specification/osgi.cmpn/8.1.0/service.component.html).
The [prior art guide](docs/related-work.md) connects these systems and earlier
research to specific decisions about ordering, resource lifetimes and reuse.

## Origins

Plankton began in [Zoo Design Studio](https://github.com/KittyCAD/modeling-app)
to help developers build a modular, extensible application. It moved to this
standalone repository under the [MIT license](LICENSE).

See [source provenance](CONTRIBUTING.md#source-provenance) for the original revisions.
