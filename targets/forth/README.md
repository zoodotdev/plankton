# Forth · Gforth Snapshots

Forth is the target language. **Gforth Snapshots** is the first platform.
It runs on one thread, returns an immutable snapshot from each transaction
and lets callers choose when to read it. There is no event loop. A Forth
host with a callback queue could make a different scheduling choice.

This target implements the adaptive tape and ordered transaction protocol.
Owner births model identity across changes. Publishing a snapshot to a
[lease scope](../../libraries/forth/README.md) also runs the synchronous
resource hooks of explicitly leased factories. There is no workspace
emitter or live subscription API.

## Try it

Install Gforth (tested with 0.7.3 on a 64-bit host) using
`brew install gforth` or `sudo apt-get install gforth`. Run the [native application](../../examples/forth/main.fs)
from the repository root with `gforth examples/forth/main.fs`. It loads
[plankton.fs](../../libraries/forth/plankton.fs) directly.

For the Lean conformance and performance checks, follow the
[contributor setup](../../CONTRIBUTING.md), then run `npm run verify -- forth`
and `npm run bench -- forth`.

## Implementation

[Lean](../../language/Forth.lean) lowers the shared transaction program,
travel budget, precedence, key selection, birth rules and ordering constants
to Forth. It also encodes the same input corpus as the other targets.
The generated `cases.fs` contains inputs only. Gforth computes the frames.

| Word | Stack effect | Role |
| --- | --- | --- |
| `numbered` | `width -- version` | Create a positional tape |
| `replace-one` | `version index value -- version-or-zero` | Replace or report out of bounds |
| `initial` | `-- snapshot` | Empty ordered state |
| `input` | `handle token rank key value -- row` | Contribute a cell, zero means no key |
| `owner` | `identity captures -- row` | Declare membership |
| `cons` | `tail head -- list` | Prepend to a list, zero means empty |
| `splice` | `offset count rows -- edit` | Build one change |
| `commit` | `snapshot edits -- snapshot` | Publish once or reject the batch |

[Adaptive storage](../../libraries/forth/adaptive.fs) starts with two stacks. Promotion
builds a balanced tree from the zipper. The [ordered store](../../libraries/forth/store.fs)
uses path-copying treaps for row ranks and indexes. [Stable keys](../../libraries/forth/order.fs)
survive replacements. [Buckets](../../libraries/forth/snapshots.fs) copy a list prefix and
reselect the affected facet. Large individual buckets can still be expensive.
See [Q001](../../docs/questions/001-incremental-aggregation.md).

The runtime uses a fixed 128 MiB arena per process. Dropping an individual
snapshot does not reclaim nodes. The benchmark rewinds its scratch region
between samples once all results have been checked. A long-running host
would need a reclamation strategy. Handles, values and arithmetic must fit
in a signed cell. The harness exercises trusted, well-formed Lean inputs.
