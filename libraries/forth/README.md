# Plankton for Gforth

Copy this directory as a unit. Use `require path/to/plankton.fs` once in
a 64-bit Gforth program. The [noticeboard application](../../examples/forth/main.fs)
shows how to use dictionary addresses as facet and binding identities.

| Word | Stack effect | Behavior |
| --- | --- | --- |
| `leased-factory` | `acquire-xt -- row` | Create a reusable factory row. The acquisition word returns a cleanup execution token. |
| `lease-scope` | `-- scope` | Allocate a board with no published factories |
| `scope-publish` | `scope snapshot --` | Reconcile mounted factory rows and run first and last hooks |
| `scope-close` | `scope --` | Remove all holders belonging to this scope |
| `lease-move` | `holders scope present -- next action` | Start with zero holders. Pass a flag and carry the returned map forward. |
| `initial` | `-- snapshot` | Start empty |
| `input` | `handle token rank key value -- row` | Construct a contribution, with zero for an absent key |
| `insert-first` | `snapshot row -- next` | Commit a front insertion |
| `remove-first` | `snapshot -- next` | Commit a front deletion |
| `facet@` | `snapshot token -- values` | Return a linked list of selected cells |
| `birth@` | `snapshot identity -- stamp-or-zero` | Read an owner’s birth revision |

The [implementation notes](../../targets/forth/README.md) describe splice
batches, the 128 MiB arena and the limits of snapshot ownership. Use nonnegative
input handles. Negative handles are reserved for owner rows. Pass the same
factory row to every snapshot that needs its resource. The acquire word
`( -- cleanup-xt )` and cleanup word `( -- )` must complete synchronously
without throwing or publishing recursively. Close scopes before arena reuse.
