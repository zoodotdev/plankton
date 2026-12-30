# Plankton for Elm

Add this directory’s `src` to the `source-directories` in an Elm 0.19.1
application. Only `elm/core` is needed by the library. See the
[worker](../../examples/elm/src/Main.elm) and [manifest](../../examples/elm/elm.json)
for an executable example using `elm/json` for ports.

- `Plankton` exposes factories, instance identities and immutable registries.
  `configure` and `replace` return a new registry on success. Retain the old
  registry on error. `collect` projects and combines contributions.
- `Plankton.Lease` tracks one resource across scopes. Declare
  `Lease.factory key start stop` and mount it like any other factory. Start
  with `Lease.session`, call `Lease.configure`, `Lease.replace` and `Lease.close` for each
  named scope, and interpret their returned effects in order. Keep one
  definition per key. Use `Lease.Local` for ordinary factory state.
- `Plankton.Policy` supplies priority selection and service resolution.
  Smaller numeric ranks win. Equal ranks preserve input order.
- `Plankton.Changes` applies ordered edits to a persistent snapshot.
  `Plankton.Tape` exposes the adaptive sequence. The remaining modules
  implement storage and cursor policy.

These generated sources are ready to copy together. No Lean tools, example
host or generated application are needed.
