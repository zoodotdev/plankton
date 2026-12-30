# Contributing to Plankton

For a single application, follow the [native examples](README.md#run-an-application).
For all five, install Node 24 with npm, Rust 1.88 or newer with Cargo and
rustfmt, a C11 compiler and 64-bit Gforth. Run `npm ci` to install the Elm compiler and
TypeScript tools, then `npm run apps`. This exercises the libraries without Lean.

To regenerate libraries or run the formal and conformance suites, install
elan and use the [pinned Lean toolchain](language/lean-toolchain). Commands
run from the repository root on macOS or Linux. Use separate checkouts for
concurrent suites because generators share `language/.lake/`. Benchmarks
use Python 3.9 or newer to measure child process memory.

## Choose where a change belongs

- **Library.** Keep native API and host code in `libraries/<id>/`. Exercise the
  public entry point from a standalone program in `examples/<id>/`.
- **Language.** Start with a small program in [Workspace.lean](language/Workspace.lean).
  Put reusable vocabulary in the prelude or standard library and reserve new
  syntax for semantics that existing forms cannot express.
- **Model.** Specify observable behavior in Lean. For an optimization, state
  equivalence to recomputation and test failure, persistence and branching.
- **Platform.** Describe capabilities and host effects. A new scheduler in an
  existing language can reuse its emitter. Exercise both accepted and rejected
  programs.
- **Target.** Follow the [driver protocol](docs/targets.md). Start with the
  portable replay corpus. Add native generation and workspace integration as
  separate milestones. Record which milestones work.

## Check the change

| Command | Scope |
| --- | --- |
| `npm run build` | Build the TypeScript package and declarations |
| `npm run check:zds -- ../zds` | Test a packed workspace replacement in [Studio](#npm-release-candidate). Append `--compiled` for ESM and declarations. |
| `npm run apps` | Run all five isolated native applications |
| `npm run generate` | Refresh reusable library sources |
| `npm run check:generated` | Detect library drift without updating files |
| `(cd language && lake build)` | Models, proofs and compiled Lean examples |
| `npm run verify -- rust` | One ordered runtime, without the other compilers |
| `npm run verify` | All discovered ordered targets |
| `npm run integration` | Harness tests, TypeScript registry, generator drift, platform laws and applications |
| `npm test` | Integration and all ordered targets |
| `npm run bench -- elm` | Verify one target, then benchmark it |
| `npm run bench` | Verify and benchmark all target languages |
| `npm run bench:cleanup` | Measure managed registry replacements and process memory |
| `sh language/bench-tape.sh` | Include the compiled Lean reference for comparison |

Edit generated behavior in Lean and inspect the diff after regeneration.
[generate-libraries.sh](language/generate-libraries.sh) runs the TypeScript
policy, planner and lifecycle generators and the cross-target emitters.
[library-files.mjs](tools/library-files.mjs) selects reusable outputs from
the staging directory. Keep application fixtures separate. Run
`sh language/generate-typescript.sh` to refresh TypeScript integration fixtures.
`sh language/generate-native.sh` stages the Rust and Elm libraries alongside
test clients in disposable copies under `language/.lake/`.

## Reference clients in Lean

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
written [native examples](README.md#run-an-application).

## Review evidence

Include the smallest example that distinguishes the old behavior from the
new one. Explain which properties Lean proves and which depend on the host.
For performance claims include toolchain, machine, workloads, before/after
results and any workloads that regressed. Compare runs on the same machine.

The [workflow](.github/workflows/verify.yml) runs integration separately from
the target matrix. Reports in `reports/<id>.json` contain matched frame counts,
peak RSS and median microseconds per workload. The scaling check is a smoke test for
large regressions. Absolute timings vary with machine load. Investigate a
failure using the attached inputs, expected frames and actual output before
changing any budget.

The [native client check](tools/check-clients.mjs) builds in a fresh directory
with Lean tools removed from the search path. It compares the output from
each application against a shared trace. The corresponding CI job checks
out only native inputs and tools.

For benchmark workloads and units, see the [measurement guide](docs/targets.md#process-memory).
Previous results cover [cleanup](docs/cleanup-measurements.md),
[graph acquisition](docs/acquisition-measurements.md) and
[Studio plugin toggles](docs/studio-acquisition.md).

## npm release candidate

Only the TypeScript workspace ships on npm. Keep the repository root private.
Use Node 24 and a clean checkout of the intended commit.

1. Run `npm ci`, `npm test` and `npm run apps`. The native client job checks
   the archive's contents, license, declarations and three entry points.
2. Run `npm run check:zds -- ../zds --compiled` with Studio dependencies
   and Wasm assets installed. This checks the packed ESM and declarations
   under Studio's existing `plankton` import name. The optional source mode
   without `--compiled` adds local library sources for white-box tests.
3. Run `npm pack --workspace @kittycad/plankton --json`. Review the file list
   and integrity value. The archive should contain dist, README, LICENSE and
   the manifest. No Lean sources or consumer build scripts are required.
4. Check that CI passed for the exact commit and confirm npm scope access
   and approval for public distribution. The release candidate uses the
   `next` tag. Publication is a separate manual decision. No workflow
   publishes on push or tag.

For a version change, update the workspace manifest, both lockfiles, and
installation instructions. Keep the package license in sync with the root.
The example lockfile records the local package version. Studio's older
registry may unwind rejected cyclic drafts in a different order from the
library's reverse acquisition cleanup.

## Source provenance

The first commit in this repository combined packages from three branches
of [Zoo Design Studio](https://github.com/KittyCAD/modeling-app). Earlier
commits remain in the Studio repository.

| Source package | Source revision |
| --- | --- |
| `packages/plankton-lean` and `packages/plankton` | `441fe745ce6aac4b89c8868a0f5b04c9e55feec2` |
| `packages/plankton-rust` | `745473aeb1363b6c3d52ae4b8e787211fc05a99b` |
| `packages/plankton-elm` | `271813d389e828a3eb0306869af0a71195b7c5a3` |

The Rust and Elm prototypes were adapted during extraction. The Lean
package included a patch (`native/hosts.patch`) that replaced handwritten
registry rules, including contribution selection and dependency traversal,
with calls to code generated from Lean. Those changes are already included
here. Building Plankton requires no Studio checkout or separate patch.
