# Contributing to Plankton

For a single application, follow the [native examples](README.md#run-an-application).
For all four, install Node 24 with npm, Rust 1.88 or newer with Cargo and
rustfmt, and 64-bit Gforth. Run `npm ci` to install the Elm compiler and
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
| `npm run check:zds -- ../zds` | Test a packed workspace replacement in [Studio](libraries/typescript/README.md#zoo-design-studio). Append `--compiled` for ESM and declarations. |
| `npm run apps` | Run all four isolated native applications |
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
