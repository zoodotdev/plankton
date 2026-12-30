# Plankton for Elm

Add this directory’s `src` to the `source-directories` in an Elm 0.19.1
application. Only `elm/core` is needed by the library. See the
[worker](../../examples/elm/src/Main.elm) and [manifest](../../examples/elm/elm.json)
for an executable example using `elm/json` for ports.

- `Plankton` exposes factories, instance identities and immutable registries.
  `configure` and `replace` return a new registry on success. Retain the old
  registry on error. `collect` projects and combines contributions.
- `Plankton.Lifecycle` adds resource effects to the same registry. Use
  `Lifecycle.resource key start stop` for a leaf or
  `Lifecycle.resourceWith key [ grid ] start stop` for a dependent resource.
  Use `Lifecycle.Local` for ordinary state. Thread the result of `Lifecycle.configure` or
  `Lifecycle.replace` through successive publications and interpret the
  returned effects. Configure an empty list to shut down. Resource identity
  follows the stable key within this registry. Start effects follow
  acquisition order. Cleanup runs in reverse acquisition order so that
  consumers finish before their dependencies. A rejected draft emits no
  effects.
- `Plankton.Policy` supplies priority selection and service resolution.
  Smaller numeric ranks win. Equal ranks preserve input order.
- `Plankton.Changes` applies ordered edits to a persistent snapshot.
  `Plankton.Tape` exposes the adaptive sequence. The remaining modules
  implement storage and cursor policy.

These generated sources are ready to copy together. No Lean tools, example
host or generated application are needed.
