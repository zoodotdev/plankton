# Plankton for Gforth

Copy this directory as a unit. Use `require path/to/plankton.fs` once in
a 64-bit Gforth program. The [noticeboard application](../../examples/forth/main.fs)
shows how to use dictionary addresses as facet and binding identities.

| Word | Stack effect | Behavior |
| --- | --- | --- |
| `new-registry` | `-- registry` | Start with one empty snapshot |
| `resource-factory` | `registry acquire-xt -- token` | Register a resource. Acquire it on first demand. |
| `factory` | `dependencies rows -- group` | Bundle a list of resource tokens with input rows |
| `configure` | `registry groups --` | Replace all roots in one publication |
| `registry@` | `registry -- snapshot` | Read the current snapshot |
| `dispose-registry` | `registry --` | Remove all roots and release resources |
| `initial` | `-- snapshot` | Start empty |
| `input` | `handle token rank key value -- row` | Construct a contribution, with zero for an absent key |
| `insert-first` | `snapshot row -- next` | Commit a front insertion |
| `remove-first` | `snapshot -- next` | Commit a front deletion |
| `facet@` | `snapshot token -- values` | Return a linked list of selected cells |
| `birth@` | `snapshot identity -- stamp-or-zero` | Read an owner’s birth revision |

The [implementation notes](../../targets/forth/README.md) describe splice
batches, the 128 MiB arena and the limits of snapshot ownership. Use nonnegative
input handles. Negative handles are reserved for owner rows. Build lists with
`singleton` and `cons`, using zero for an empty list. Share a resource token
by including it in the dependencies of multiple groups in its registry.
This adapter supports direct dependencies from groups to resources. Each
configuration rebuilds the rows and commits them together. Duplicate input
handles reject the update before hooks run. The acquire word
`( -- cleanup-xt )` and cleanup word `( -- )` must complete synchronously
without throwing or publishing recursively. Dispose before arena reuse.
