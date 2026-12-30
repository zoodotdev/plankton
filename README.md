# Plankton

Plankton is an experimental language for composing extensions that share
resources. Write a program in Lean, check its requirements against a platform,
and generate workspace code for TypeScript, Rust or Elm. The ordered
interpreter also runs on [Forth](targets/forth).

```lean
import PlanktonPrelude
open Plankton

def workspace := plankton% {
  Σ panels : Panel via Prelude.collect
  ★ editing : Document

  ⚙ paper : Document := openDoc()
    [self ↦ editing]

  ⚙ editor : View := attach(paper)
    ∿ paint(panels)
    [panels ← page]

  ≡ app [editor]
}
```

The editor needs a document. The dependency on `paper` determines acquisition
order. The paper publishes its document through `editing`. The editor adds a
page to the panel collection and observes it after publication. The host
supplies `openDoc`, `attach`, `page` and `paint`.

[The complete workspace](language/Workspace.lean) adds a replaceable sidebar.
It includes an ASCII spelling that Lean proves is the same program.

## Run it

Use Node 24 with npm, [elan](https://github.com/leanprover/elan), and stable
Rust with Cargo and rustfmt (Rust 1.88 or newer). The workspace pins Elm 0.19.1
and TypeScript. Install Gforth for the full suite (`brew install gforth` or
`sudo apt-get install gforth`). Lake selects [the Lean version](language/lean-toolchain).
Initial setup needs network access for uncached toolchains and packages.

```sh
npm ci
npm test
npm run bench
```

For a smaller first run, `npm run verify -- typescript` checks just the
ordered interpreter with Node and Lean. To print a generated workspace, run
`cd language && lake build && lake env lean --run Main.lean ts-tiny`.

## Explore

| Question | Start here |
| --- | --- |
| How does the language work? | [Language guide](language/README.md) · [Syntax](language/Plankton.lean) · [Prelude](language/PlanktonPrelude.lean) |
| What does the application require? | [Interfaces](language/Interface.lean) · [Portability](language/Portability.lean) |
| Does order have to be global? | [Facet-local model](language/README.md#facet-local-order-and-ownership) · [Equivalence proofs](language/LocalEquivalence.lean) |
| What survives a change? | [Positional transactions](language/Change.lean) · [Stable ordering](language/StableOrder.lean) · [Complexity](language/Complexity.lean) |
| How do the runtimes differ? | [TypeScript](targets/typescript) · [Rust](targets/rust) · [Elm](targets/elm) · [Forth](targets/forth) |
| How can another language join? | [Contributing](CONTRIBUTING.md) · [Driver protocol](docs/targets.md) |
| What remains open? | [Q001 · Incremental aggregation](docs/questions/001-incremental-aggregation.md) |

A **target** chooses a programming language and representation. A **platform**
chooses facilities such as storage, scheduling and ownership. Several
platforms can share one target. For example, TypeScript can run the same
workspace on Preact Signals, Tiny Pulse or a snapshot platform. A program
that requires live subscriptions rules out a snapshot-only platform.

## What passes mean

Lean checks theorems about the models. The integration suite generates code,
runs real hosts, checks laws and exercises unsupported combinations. The
[workflow](.github/workflows/verify.yml) also checks each registered ordered
interpreter against every reference observation and records scaling results.
This provides finite evidence about foreign code. It measures behavioral
coverage and leaves source-line coverage unmeasured.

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
