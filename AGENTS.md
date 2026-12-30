# Working on Plankton

- Read [README.md](README.md) and [CONTRIBUTING.md](CONTRIBUTING.md) first.
  Check for narrower guidance inside a target.
- Put shared semantics, requirements and proofs in `language/`. Keep a target
  language separate from the platforms it can host. Try the prelude or
  standard library before expanding the grammar.
- Keep public libraries under `libraries/<id>/`, handwritten applications under
  `examples/<id>/` and verification drivers under `targets/<id>/`. Applications
  must build from the checked-in libraries without Lean. Run `npm run apps`
  after changing a package boundary or example.
- Change generators at their source. Regenerate checked-in output and include
  it with the change. Treat `language/.lake/` and `reports/` as disposable.
- Keep target drivers independent. They receive inputs and produce observations.
  The harness owns the expected output. Never read expected frames to produce
  actual frames or drop a case a runtime cannot handle.
- Keep theorem statements explicit about assumptions. Document the boundary
  between proofs, finite comparisons, platform declarations and measurements.
  Avoid proof holes and unreviewed axioms.
- Add a small counterexample or trace for a behavioral change. Run the relevant
  target first, then `npm test`. Run `npm run bench` for runtime or performance
  changes. Report unavailable checks and preserve unrelated edits.
- Record unresolved design questions in `docs/questions/` with a stable number,
  a concrete example and a proposed experiment. Link them from the README.
- Keep commits focused. Publishing packages, pushing and changing repository
  visibility require explicit authorization.
