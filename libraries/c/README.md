# Plankton for C11

Copy this directory into a project. Compile `plankton.c` once and include
`plankton.h` from clients. The two generated includes ship with the source.
A C11 compiler with `uintptr_t` and the standard C library are sufficient.

From the repository root, run the [single-registry application](../../examples/c/main.c).

```sh
cc -std=c11 -Ilibraries/c examples/c/main.c libraries/c/plankton.c -o /tmp/notices
/tmp/notices
```

## Synchronous registry

Start with `pk_registry app = {0}`. Call `pk_configure(&app, factories, count)`
with the complete set of active features in order. Each factory supplies
a slice of entries and an optional NULL-terminated list of required resources.
Call `pk_dispose(&app)` before releasing their storage.

- A contribution has a globally unique handle, a facet name, a rank and
  a `uintptr_t` value. Specify `PK_NORMAL` explicitly for normal priority.
  Zero initializes the rank to `PK_HIGHEST`. Values can hold an integer or
  an object pointer. The application owns the referenced objects.
- `pk_get(&app, "notices")` returns a borrowed slice in priority order,
  stable within a rank. Only the first occurrence of each non-NULL key
  survives per facet. An empty string is a key. A missing facet returns
  count zero. A successful reconfiguration invalidates earlier slices.
- The address of a `pk_resource` identifies one resource within a registry.
  All roots that reference the same descriptor share a single open.
  Dependencies open first. Cleanup runs in reverse acquisition order
  and skips retained resources. Keep descriptors, contexts, dependency
  lists, strings and payloads alive and unchanged as appropriate while
  mounted. Give changed captures a new descriptor.
- Validation rejects duplicate handles and cyclic resource dependencies
  before any opens. A failed open must release its own partial work. The
  registry closes earlier new resources in reverse order and preserves the
  old configuration. During open, reads see the old publication. During
  retirement they see the new one. Recursive writes return `PK_BUSY`.
- Registry calls are single-threaded. Never copy a live registry. Hooks
  run synchronously and close hooks cannot report failure. Resource
  traversal is recursive, so dependency depth must fit the C stack.

## Persistent edits

Use `pk_create()` to allocate a store and start from
`pk_snapshot initial = {0}`. Pass a snapshot and a batch of positional
splices to `pk_commit`. Each offset refers to the draft after preceding
splices. A NULL batch rejects and a zero-length batch advances the revision.
Check the returned `status`. Rejections preserve the old rows, revision
and births. The `facets` and `owners` lists describe work for this batch.

Use `pk_at` to inspect rows including hidden handles, `pk_read` for effective
values and `pk_birth` for the first live revision of an owner or capture.
Owner entries (`owner = true`) declare membership by name in this API.
They never run resource callbacks. Use registry resources for hooks.

The store owns arena pages for all successful versions, including temporary
paths allocated during a commit. Fork by passing an older snapshot to
`pk_commit`. Destroying the store invalidates every such version. For
short-lived forks a separate store may borrow a baseline from a longer-lived
store. Destroy the fork store first. Entry structs are copied. Names, keys,
capture lists and pointed-to values remain borrowed for the lifetime of
all versions that reference them. Use immutable NUL-terminated strings.
The registry uses a fresh store per publication and frees the retired one.

For fixed-width point replacements, `pk_sequence_new` copies the input words.
`pk_replace` returns a new version or NULL on allocation failure or invalid
index. `pk_copy` writes the original width in words to a caller-owned buffer.
A persistent cursor promotes to an AVL tree on sustained long-distance
edits. This sequence is separate from the ordered transaction store.

## Implementation boundary

[Lean](../../language/CBackend.lean) emits ranks, selection and birth rules,
the transaction skeleton, lifecycle membership decisions and the cursor
promotion policy. C implements storage, resource planning, callback execution
and memory management. [Conformance tests](../../targets/c) exercise finite
histories. The C implementation itself has no machine-checked safety proof.
