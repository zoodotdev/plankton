# Plankton for Gforth

Copy this directory as a unit. Use `require path/to/plankton.fs` once in
a 64-bit Gforth program. The [noticeboard application](../../examples/forth/main.fs)
shows how to use dictionary addresses as facet and binding identities.

| Word | Stack effect | Behavior |
| --- | --- | --- |
| `lease-move` | `holders scope present -- next action` | Start with zero holders. Pass a flag and carry the returned map forward. |
| `initial` | `-- snapshot` | Start empty |
| `input` | `handle token rank key value -- row` | Construct a contribution, with zero for an absent key |
| `insert-first` | `snapshot row -- next` | Commit a front insertion |
| `remove-first` | `snapshot -- next` | Commit a front deletion |
| `facet@` | `snapshot token -- values` | Return a linked list of selected cells |
| `birth@` | `snapshot identity -- stamp-or-zero` | Read an owner’s birth revision |

The [implementation notes](../../targets/forth/README.md) describe splice
batches, the 128 MiB arena and the limits of snapshot ownership. The library
does not schedule callbacks or dispose external resources.
