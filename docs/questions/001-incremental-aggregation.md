# Q001 · Can a facet update its aggregate incrementally?

**Open** · Ordered changes and facet evaluation

A stable ordering identity keeps an insertion from renumbering its neighbors.
The index also identifies the affected facets. A single hot facet can still
have thousands of selected contributions. Rebuilding that facet’s input list
and applying its combiner can dominate an otherwise local edit.

## What would make this safe?

Can an author opt into a summary with an empty value, a function from one
input to a summary, an associative ordered merge, and a final projection?
Tree rotations may change parentheses. They must preserve order. An arbitrary
list combiner should keep full recomputation as its semantics and fallback.

- Can Lean prove that projecting the cached summary gives the same result as
  combining the fully selected list after every accepted batch and every fork?
  Include precedence ties, keyed shadowing, revealing the next winner after a
  deletion, and rejected batches that must leave the old version unchanged.
- Where should the summary live if selection changes a winner far from the
  splice? Can an update touch only changed winners and their ancestor paths?
- Which costs are unavoidable for collection, where reading all output values
  already takes linear time? Separate updating a version from materializing it.

## First experiment

Compare count, an order-sensitive rolling summary, and ordinary collection on
one hot facet versus many small facets with the same total rows. Replay the
same insertions, deletions and forks in Lean, TypeScript, Rust and Elm. Check
each output against full recomputation, then report visited inputs, merges,
retained memory and read time alongside commit time. Keep the existing
[ordered benchmark](../../CONTRIBUTING.md) as a control.

No language or platform change has been chosen.
