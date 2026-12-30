# Plankton for Elm

This registry composes Elm extensions and keeps shared state alive
when a plugin's children change.

Use the [native library](../../../libraries/elm) and [noticeboard application](../../../examples/elm)
for a standalone build without Lean.

## Run the document workspace integration fixture

With Elm 0.19.1 and Node.js installed, run these commands from the repository root.

```sh
sh language/generate-native.sh
cd language/.lake/elm
../../../node_modules/.bin/elm make examples/DocumentWorkspace.elm --optimize --output=document-workspace.js
node examples/run-workspace.cjs
```

```text
Initially: Editor: Sketch | Outline: Sketch
Outline disabled, document edited: Editor: Assembly
Outline re-enabled: Editor: Assembly | Outline: Assembly, Constraints
The shared document kept its identity and edits.
```

The editor and the outline both depend on the document factory. Disabling the
outline removes the plugin's children. The editor keeps the shared document
mounted and can still edit it. When the outline mounts again, its source reads
the current text from the same document instance. The example exits with an
error if the outline stays mounted while disabled, the document is replaced, or
the restored outline shows stale headings.

## Registry

A factory declares a stable key, dependencies, and a pure constructor. The
constructor receives the instance IDs of its dependencies and returns state and
child extensions. A key identifies one factory definition within a registry.

`configure` replaces the roots. `replace` changes the children of a mounted
instance. Both return a new registry on success and report cycles or constructor
failures through `Result`. The caller keeps the previous registry on failure.
Instances reachable through roots, dependencies, or children retain their IDs
and state.

`collect` projects and combines contributions in traversal order, using the
current registry state. The application defines its state and contribution types.
The prototype manages pure Elm state. The command-line runner uses a port to
print the example's result.
