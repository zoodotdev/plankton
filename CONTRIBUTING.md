# Contributing to Plankton

Start with the [setup instructions](README.md#run-it). Commands below run at
the repository root on macOS or Linux. Use a separate checkout for concurrent
suites because generators share `language/.lake/`.

## Choose where a change belongs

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
| `(cd language && lake build)` | Models, proofs and compiled Lean examples |
| `npm run verify -- rust` | One ordered runtime, without the other compilers |
| `npm run verify` | All discovered ordered targets |
| `npm run integration` | Harness tests, TypeScript registry, generator drift, platform laws and applications |
| `npm test` | Integration and all ordered targets |
| `npm run bench -- elm` | Verify one target, then benchmark it |
| `npm run bench` | Verify and benchmark all target languages |
| `sh language/bench-tape.sh` | Include the compiled Lean reference for comparison |

After changing a TypeScript emitter, run the applicable script under
`language/` with `sh` and inspect the generated diff. The scripts are
`generate-policy.sh`, `generate-planner.sh`, `generate-lifecycle.sh` and
`generate-typescript.sh`. The integration suite uses their `--check` mode.
`sh language/generate-native.sh` assembles the Rust and Elm registries under
`language/.lake/`, replacing previous working copies. Edit the sources under
`targets/<id>/registry/` or the Lean generator.

## Review evidence

Include the smallest example that distinguishes the old behavior from the
new one. Explain which properties Lean proves and which depend on the host.
For performance claims include toolchain, machine, workloads, before/after
results and any workloads that regressed. Compare runs on the same machine.

The [workflow](.github/workflows/verify.yml) runs integration separately from
the target matrix. Reports in `reports/<id>.json` contain matched frame counts
and median microseconds per workload. The scaling check is a smoke test for
large regressions. Absolute timings vary with machine load. Investigate a
failure using the attached inputs, expected frames and actual output before
changing any budget.
