# Plankton for Gforth

Copy this directory as a unit. Use `require path/to/plankton.fs` once in
a 64-bit Gforth program. The [noticeboard application](../../examples/forth/main.fs)
shows how to use dictionary addresses as facet and binding identities.

| Word | Stack effect | Behavior |
| --- | --- | --- |
| `new-registry` | `-- registry` | Start with one empty snapshot |
| `resource-factory` | `registry acquire-xt -- token` | Register a resource. Acquire it on first demand. |
| `resource-with` | `registry dependencies acquire-xt -- token` | Register a resource that needs earlier resources in this registry. |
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

Inside a word with local `app`, declare the microgrid before the feed.

```forth
app ['] connect-grid resource-factory { grid }
app grid singleton ['] connect resource-with { feed }
feed singleton 0 factory { consumer }
app consumer singleton configure
app dispose-registry
```

Tokens express lifetime requirements. The acquire word receives no arguments.
Only previously registered tokens in this registry are accepted, so cycles
cannot be constructed through these words. Keep tokens and groups immutable.
The adapter caches transitive dependencies at registration. Each configuration
expands the groups into rows and commits them together. A shared dependency
starts once. Removed resources stop in reverse declaration order, then new
resources start in declaration order. A rejected draft runs no hooks.

Duplicate input handles reject the update before hooks run. The acquire word
`( -- cleanup-xt )` and cleanup word `( -- )` must complete synchronously
without throwing or publishing recursively. Dispose before arena reuse.
