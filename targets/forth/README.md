# Forth · Gforth Snapshots

Forth is the target language. **Gforth Snapshots** is the first platform.
It runs on one thread, returns an immutable snapshot from each transaction
and lets callers choose when to read it. There is no event loop. A Forth
host with a callback queue could make a different scheduling choice.

This target implements the adaptive tape and ordered transaction protocol.
It has no workspace emitter, subscription API or resource acquisition hooks.
Owner births model identity across changes. They do not acquire OS resources.

## Try it

Install Gforth (tested with 0.7.3 on a 64-bit host) using
`brew install gforth` or `sudo apt-get install gforth`. With Node, npm and
elan available, run from the repository root.

```sh
npm ci
npm run verify -- forth
npm run bench -- forth
cd language/.lake/tape/forth
gforth store.fs policy.fs order.fs adaptive.fs snapshots.fs commit.fs example.fs -e 'demo bye'
```

The [example](ordered/example.fs) uses two dictionary addresses as identities
for a panel collection and a binding key. Try leaving off `-e 'demo bye'`
and entering these lines at the Gforth prompt.

```forth
initial 1 Normal 10 push-panel
dup 2 High 20 push-panel
panel@ .    \ 20
panel@ .    \ 10
bye
```

Read left to right. The first line leaves a snapshot on the stack. `dup`
copies its address. The second contribution uses the same key at a higher
priority, so it wins in the new snapshot. Each `panel@ .` consumes the top
snapshot and prints its selected value. The older one still holds 10.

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

[Adaptive storage](ordered/adaptive.fs) starts with two stacks. Promotion
builds a balanced tree from the zipper. The [ordered store](ordered/store.fs)
uses path-copying treaps for row ranks and indexes. [Stable keys](ordered/order.fs)
survive replacements. [Buckets](ordered/snapshots.fs) copy a list prefix and
reselect the affected facet. Large individual buckets can still be expensive.
See [Q001](../../docs/questions/001-incremental-aggregation.md).

The runtime uses a fixed 128 MiB arena per process. Dropping an individual
snapshot does not reclaim nodes. The benchmark rewinds its scratch region
between samples once all results have been checked. A long-running host
would need a reclamation strategy. Handles, values and arithmetic must fit
in a signed cell. The harness exercises trusted, well-formed Lean inputs.
