# Plankton reference model

See the [native libraries](../README.md) for application development.
The Lean DSL below is a reference client for proofs and conformance tests.
[Workspace.lean](Workspace.lean) checks that both spellings yield the same program.

```lean
import PlanktonPrelude
open Plankton

def workspace := plankton% {
  Σ panels : Panel via Prelude.collect
  ★ editing : Document

  ⚙ paper : Document := openDoc()
    [self ↦ editing]

  ⚙ editor : View := attach(paper)
    ∿ paint(panels)
    [panels ← page]

  ⚙ outline : View := attach(paper)
    [panels ← headings @high #"side"]

  ≡ quiet [panels ← help #"side"]
  ≡ loud [quiet, outline]

  ⊔ sidebar [loud]
  ≡ app [editor, sidebar]
}

def asciiWorkspace := plankton% {
  facet panels : Panel via Prelude.collect
  service editing : Document

  factory paper : Document := openDoc() [self |- editing]
  factory editor : View := attach(paper) ~ paint(panels) [panels <- page]
  factory outline : View := attach(paper) [panels <- headings @high #"side"]

  group quiet [panels <- help #"side"]
  group loud [quiet, outline]
  slot sidebar [loud]
  group app [editor, sidebar]
}

example : asciiWorkspace = workspace := rfl
```

Read the editor line in time order. Acquire the paper, attach a view, then
start painting with a live observation of the published panels. The brackets
say what the editor adds to the world. Its own page is among the panels it
paints. That feedback loop works because painting starts after publication.

The sidebar has two scores, quiet and loud. Both include Help. The outline
outranks Help for the same panel key when present. Take the outline away,
edit the paper, then bring the outline back.

```text
Outline: Sketch | Editor: Sketch
Editor: Sketch | Help
Editor: Assembly | Help
Outline: Assembly | Editor: Assembly
```

The editor kept the paper alive. Only the outline needed a new view.

## How small is the algebra?

[The core](Plankton.lean) checks two declaration shapes. A contract describes
how to read bindings. A composition orders children and optionally owns a
mount. Children either reference a named extension or bind a source to a
contract. [The prelude](PlanktonPrelude/Forms.lean) gives these combinations
names and syntax. The same definitions work as patterns in the emitters.

| Surface form | Core value |
| --- | --- |
| `Σ` facet | `.contract input (.reduce combiner)` |
| `★` service | `.contract input .resolve` |
| `≡` group | `.compose none children` |
| `⊔` slot | `.compose (some .unit) children` |
| `⚙` factory | `.compose (some (.host exports make deps watch lease)) children` |
| Reference | `.use name` |
| `←` contribution | `.bind token (.read source rank key)` |
| `self ↦` provision | `.bind token .self` |

For example, the following equality holds by unfolding definitions alone.

```lean
import PlanktonPrelude
open Plankton

example : plankton% {
  ★ editing : Document
  ⚙ paper : Document := openDoc() [self ↦ editing]
  ⊔ sidebar [paper]
} = [
  ("editing", .contract "Document" .resolve),
  ("paper", .compose (some (.host "Document" "openDoc" [] none none))
    [.bind "editing" .self]),
  ("sidebar", .compose (some .unit) [.use "paper"])
] := rfl
```

[Algebra.lean](Algebra.lean) proves both directions of the translation
between the original five forms and the core. Round trips preserve entire
programs, including ordered references, keys, dependencies, leases and
watchers. This is a representation theorem. It does not establish a
minimum number of semantic operations or verify a foreign compiler.

Two distinctions survive the translation.

* **Cardinality.** [ServiceModel.viaFacet](RegistryLaws.lean) proves that
  collecting the effective values and applying `Prelude.resolve` agrees
  with every lawful service model. `first_insufficient` shows why taking
  the first value loses conflicts, even for two identical providers.
  The checker still requires an enclosing owner of the right type, and
  native service APIs still require the platform's service capability.
* **Identity.** Group composition concatenates planned demands in order.
  A slot acquires unit without a host call. Its identity survives child
  replacement, even with no remaining children. An empty group contributes
  no identity. The proof uses the registry model after dependency planning.

Use `import PlanktonPrelude` for `plankton%`. A direct `import Plankton`
exposes the core constructors and checker. The CLI's `json` output reflects
the new core tags. The surface spellings and native targets stay the same.

## Are the four observations independent?

[Independence.lean](Independence.lean) asks what can be recovered after
planning and sampling. A view is recoverable if a single pure function
of the available views gives the right answer for every scene. Two
scenes with identical available views and different answers rule out
**every** such decoder.

An occurrence has a unique handle independent of its position. Composition
exposes the ordered handles, owner demands and current revision. Binding
maps each handle to a token, rank, optional key and sampled value. Aggregation
returns the entire effective list at every token, before any final reducer.
Identity gives each owner's birth revision, or absence.

| Wanted from the other three | Result | Reason |
| --- | --- | --- |
| Aggregation | Recoverable | Join ordered handles to bindings, route by token, then apply the existing priority and key rules. Identity is unnecessary. |
| Composition | Independent | Swapping two contributions to different tokens preserves every per-token list and every binding. |
| Binding | Independent | Swap destinations of two equal values. Each token still sees the same value and the handle order stays fixed. |
| Identity | Independent | At revision three, a continuously mounted owner was born at one. An owner removed at two and restored at three was born at three. |

The assumptions matter. If binding hides rank, raising the second of two
contributions can reverse the result without changing the remaining views.
The theorem `rank_required` proves this loss of information. Recovery assumes
Plankton's fixed selection rules and access to sampled values. It does not
derive the act of sampling a host source.

Two changes to the available information give constructive results.

* **Record traversal.** Contribute a copy of each occurrence record to one
  private facet, always at normal rank with no key. Keep the original rank
  and key inside the payload. `trace_exact` proves that every lawful facet
  preserves this sequence exactly. The sequence recovers order and binding
  even for records hidden by ordinary key selection.
* **Remember membership.** For each committed revision, retain the birth
  stamp of a live key, clear it on absence and assign the current revision
  on entry. `replay_exact` proves this fold agrees with every lawful registry
  in the unit-payload model. It can run incrementally. Failed drafts do not
  advance the committed history.

The theorem `recover_all` combines the private facet with the history of
owner demands. This construction assumes the planner can record occurrences
and demands before information is discarded. It does not recover source
nesting, recreate resources or perform cleanup. No instrumentation is
enabled in the runtime. Run `lake build Independence` to check the proofs.

## Facet-local order and ownership

[Local.lean](Local.lean) defines an executable model after planning and
sampling. It builds without the positional interpreter. A publication holds
one sequence of raw occurrences per facet, an ownership graph, a revision
and each live resource’s birth revision. All facets publish together.

Consider two ways to interleave the same contributions.

| First entry | Second entry | Read panels | Read commands |
| --- | --- | --- | --- |
| panels ← Help | commands ← Search | Help | Search |
| commands ← Search | panels ← Help | Help | Search |

Both have the same local state. Deleting item zero **from panels** removes
Help in either case. Deleting **global item zero** removes Help in the first
case and Search in the second. The position needs a coordinate system.

### Editing without a global sequence

[LocalTests.lean](LocalTests.lean) mounts two panels with the same binding
key. Headings wins by precedence. Removing it reveals Help, preserves the
commands facet and keeps the document alive through the editor’s capture.

```lean
def removeOutline : Patch String where
  names := ["panels"]
  edits _ := [⟨1,1,[]⟩]
  owners := some (graph [editor])
```

Offsets count raw occurrences within a named facet, including hidden inputs.
An omitted graph keeps the previous demands. A supplied graph replaces them.
Each demand contains its owner and the transitive captures already computed
by the planner. The graph identifies permutations of the demand list while
preserving multiplicity. The order of the captures within a demand is left
intact. Liveness uses membership, so retaining one capture preserves a birth.

Handles remain globally unique. A batch can move a handle between facets
because validation runs on the final draft. A duplicate still present at
commit rolls back every edit, including changes to ownership. Host failure
also rolls back. An empty successful publication advances the revision.

### Where equivalence holds

[LocalEquivalence.lean](LocalEquivalence.lean) compares revisions, handle
lookups, ordered facet values and birth revisions at every key. Its state
relation also preserves raw buckets and the ownership graph.

| Lean result | Guarantee |
| --- | --- |
| `Related.step`, `replay_exact` | Projecting positional edits against their evolving source preserves observations for every finite history and prefix. |
| `Related.simulate`, `simulate_exact` | Each local batch has a positional realization. The reverse construction can replace the entire draft and preserves batch count. |
| `Equivalent.future` | Given equal raw buckets, graph, revision and births, no future local history can distinguish directory enumeration or unused empty buckets. |
| `incremental_exact` | The shared observations agree with the existing incremental Lean interpreter. |
| `global_order_unrecoverable`, `global_delete_unrecoverable` | The two-entry example rules out recovering global handle order or even predicting one facet’s value after a global deletion. |

The positional adapter needs the original interleaving to translate offsets.
The existing `Change.observe` also exposes ordered composition. That stronger
interface and the four generated runtimes retain their positional model.
These results make no claim about callback ordering, host cleanup order or
performance. The local interpreter scans the finite directory to validate
handles. Run `lake build LocalTests` from this directory to check the proofs
and executable examples.

## Unified replacement theorem

[Plankton.Unified.unified](Unified.lean) starts with a history of replacement
child lists at one owner. Pick any prefix and the next edit. Given a successful
fixed prefix plan, the following hold for that edit, including the first one.

1. Checkpoint replay and full planning produce the same ordered definitions
   or planning error throughout the history.
2. The incremental cache and facet-local interpreter agree with reference
   replay on revision, lookup by handle (including hidden contributions),
   effective lists and resource birth revisions.
3. A successful publication advances the whole draft at once. Rejection
   preserves the previous reference state, including its revision.
4. The lifecycle queue releases each disappearing instance exactly once.
   On commit it draws from the old set. On abort it draws from the provisional
   set. A transitive dependency of a queued consumer is either still live
   after settlement or strictly later in that queue.

The key invariant is `World.aligned`. A resource id belongs to the mounted
plan exactly when its birth is present. This ties the disposal statement to
what a registry client can observe. For example, if two tools capture the
same connection, replacing one with the other in a single publication
preserves the connection's birth. An intervening empty publication releases
it and the next acquisition gets a new birth.

### Model boundary

A `Site` fixes the graph, selection environment, active path, pending frames,
fuel and pure mappings for one replacement site. Changing the owner or
continuation starts a new history. Definitions emit sampled contributions
and request resource ids independently. A second planner walk expands
resource roots through explicit constructor captures. Every acquired id
becomes one live demand, including transitive dependencies. This preserves
occupancy without tracking which root supplied each path. Changing captures
requires a fresh id. Equal resource ids mean shared ownership even when
the requesting definitions differ.

Planning failures happen before construction. A host rejection or duplicate
handle unwinds a fully planned draft. The model omits failures halfway
through construction, exceptions in disposers and external effects.
Both paths use the same resource planner and publication policy. Each
accepted draft uses a full-width splice, so this proof gives no bound on
work avoided. It does not verify a native backend or prove that a host
supplies the intended captures.

Run `lake build UnifiedTests` here for the theorem and
[executable examples](UnifiedTests.lean).

## One algebra of change

[Change.lean](Change.lean) models an ordered sequence after dependency
planning and sampling. Entries are either owner demands (including captured
keys) or contribution occurrences (handle, token, priority, key and value).
Both use the same edit.

```lean
structure Splice (α : Type) where
  offset : Nat
  remove : Nat
  insert : List α
```

A splice keeps the prefix, replaces a run and keeps the suffix. Positions
are zero-based and refer to the draft after preceding edits. Counts clamp
at the end. Concatenation composes edit lists with the empty list as
identity. A batch attempts to publish one draft. A log concatenates batches
while retaining their publication boundaries.

The model checks handle uniqueness at publication. Repeated owner demands
are allowed. A rejected draft or a reported acquisition error leaves the
previous state intact. An empty successful batch still advances the revision.
An empty log does nothing.

### Why keep the boundary?

Run `lake env lean --run ChangeExample.lean` after `lake build`.
[The example](ChangeExample.lean) removes an outline and its high-priority
panel in one splice. The editor still captures the document. Its lower-ranked
Help panel becomes visible without rebinding.

| History after mounting | Revision | Panel | Document birth | Outline birth |
| --- | --- | --- | --- | --- |
| Remove | 2 | Help | 1 | Absent |
| Remove, fail to restore | 2 | Help | 1 | Absent |
| Remove, commit, restore, commit | 3 | Headings | 1 | 3 |
| Remove and restore together, commit, empty commit | 3 | Headings | 1 | 1 |

The last two rows have equal final entries and equal revision numbers.
Only the separate removal publishes a gap. `same_draft` permits replacing
edits within a batch when the final draft and host outcome agree.
`boundary_matters` gives a counterexample to applying that rule across commits.

### What the proofs cover

* `project_edits_exact` projects any sequence of edits through a filter and
  map. For a particular token, count the matching entries before the edit
  and in the deleted run, then keep only matching insertions.
  `facet_exact` proves that publishing those updated inputs through any
  lawful facet agrees with recomputing the aggregate. Keep shadowed inputs
  until selection. A cache of winners alone would lose the Help panel.
* `registry_exact` translates arbitrary logs into successful or failed
  registry drafts. Every lawful registry over sampled rows produces the
  same revision, birth function and ordered rows.
* `encode_exact` realizes any sequence of valid snapshots using full-width
  splices. `scene_exact` recovers composition, binding, aggregation and
  identity for every scene in the independence model. Many edit histories
  can have the same observations.

This is a Lean reference model. It assumes planned demands, sampled
contributions and an outcome from the host. It does not run acquisition,
compensate effects or choose callback timing. The projection algorithm
scans prefixes and the inverse translation favors simplicity over short
diffs. No runtime stores this log.

## Incremental interpretation

[Incremental.lean](Incremental.lean) executes the same change logs with two
materialized hash maps. `Cache.read` returns a facet's ordered effective
values. `Cache.birth` returns an owner's birth revision. Neither read
replays history or scans the tape.

```lean
import Incremental
open Plankton.Change Plankton.Incremental

def exampleBatch : Batch String := .ok [
  ⟨0, 0, [.owner ⟨"editor", ["paper"]⟩,
          .contribution (0, "panels", ⟨.normal, none, "Help"⟩)]⟩
]

#guard (interpret init [exampleBatch]).read "panels" == ["Help"]
```

For each splice, record the inserted entries and the entries removed from
the evolving draft. At commit, check the final handles, then deduplicate
the affected facet tokens, owner keys and captures. Refresh each affected
bucket once, even if several edits touched it. A deleted winner can expose
an earlier contribution because the underlying tape retains all inputs.
A rejected batch keeps both maps and the revision. An empty successful
batch increments the revision without scanning the tape.

### Equivalence

* `untouched` proves any projection that ignores all inserted and removed
  entries has the same ordered inputs before and after the edits.
* `execute_exact` proves a single batch preserves cache validity and
  matches the reference step, including owner stamps and rollback.
* `replay_exact` proves equality of composition, binding, aggregation and
  identity for every finite log starting empty, hence for every prefix.
  It quantifies over all tokens and keys, including absent ones.

[IncrementalTests.lean](IncrementalTests.lean) exercises shadowing,
duplicate handles, acquisition failure, cross-token moves, changed captures
and empty commits. Run `lake build` to check the proofs and tests, then
`lake env lean --run IncrementalBench.lean` to reproduce the comparison.

### Work avoided

[The benchmark](IncrementalBench.lean) starts with 64 live owners and 64
facets of four inputs each. It measures 64 commits per case, excluding
initialization. The eager path has a fixed, precomputed list of every key
and uses the same bucket and membership implementations. It refreshes
4,096 facet buckets and 4,096 owner stamps per case.

| Edit per commit | Incremental facet refreshes | Incremental owner refreshes |
| --- | ---: | ---: |
| Replace one contribution | 64 | 0 |
| Replace all four inputs of one facet | 64 | 0 |
| Swap adjacent owners | 0 | 128 |
| Empty commit | 0 | 0 |
| Replace the entire tape | 4,096 | 4,096 |

The runner alternates the order of the two paths, checks final results and
reports median elapsed microseconds over five trials. Refresh counts measure
cache writes, including deletions. They exclude splice traversal and draft
validation. Nonempty batches still check handle uniqueness across the tape.
Facet changes scan the draft once to group inputs for affected tokens.
Owner changes recompute live membership before updating affected stamps.
Full replacements can cost more than eager evaluation because they also
track changes. This interpreter runs in Lean after planning and sampling.
Host effects and the generated runtimes are unchanged.

## Persistent indexes for local edits

[Indexed.lean](Indexed.lean) accepts the same batches as the scanning
interpreter. Each publication is an immutable value. Keep an earlier value
to read it again or start an independent branch.

```lean
import Indexed
open Plankton.Change Plankton.Indexed

def firstVersion : Cache String := interpret {} [
  .ok [⟨0, 0, [.contribution (0, "panels", ⟨.normal, none, "Help"⟩)]⟩]]
def secondVersion := (execute firstVersion (.ok [⟨0, 1, []⟩])).1

#guard firstVersion.read "panels" == ["Help"]
#guard secondVersion.read "panels" == []
```

[IndexedCursor.lean](IndexedCursor.lean) splits the tape at the last edit.
The left stack is reversed. The right stack begins at the next entry.
Every stack depth carries three persistent tree maps and a size.

| Index | How the interpreter combines the two sides |
| --- | --- |
| Token → ordered raw inputs | Reverse the left bucket, append the right bucket, then apply precedence and binding keys. |
| Handle → occurrence count | Add the two counts and check touched handles at the end of the batch. |
| Owner or captured key → membership | A demand on either side keeps the key live. Retain the old birth stamp until both sides release it. |

Moving one position pops a stack and pushes onto the other. A pop restores
the earlier maps. A push updates only the paths for the entry's keys.
A splice drops the removed entries and pushes the insertion onto the right.
A length change requires no renumbering of subsequent entries. The published
facet values and birth stamps also use persistent tree maps.

### What is proved

`unique_exact` proves the local handle check equivalent to checking the
entire final tape. `Engine.execute_exact` proves equality of worklists and agreement
of both caches with the scanning interpreter after each batch.
`Plankton.Indexed.replay_exact` composes that result with the scanning
interpreter's proof of full replay equivalence for arbitrary finite logs.
The proof covers all four observations. It makes no timing or space bound.
[IndexedTests.lean](IndexedTests.lean) exercises branching, duplicate handles
across the split, capture changes, shadowing, oversized offsets and rollback.

### Where locality matters

For an edit near the cursor, work depends on entries crossed, removed or
inserted, their captured keys, tree operations and the sizes of affected
facet buckets. There is no unconditional full-tape pass. A jump across the
tape still moves each intervening entry. A change to one very large facet
still reselects the whole bucket. Deduplicating the touched keys can also
cost more than linear time for large batches. Storing summaries at every
stack depth uses extra memory, even with structural sharing. Explicitly
materializing the full tape with `entries` traverses it.

Run `lake build` and `lake env lean --run IndexedBench.lean`. The
[benchmark](IndexedBench.lean) retains a starting version with the cursor
in the middle. It times 24 commits per trial, excludes setup and result
checks, alternates execution order and reports the median of three trials.
Each block contains an owner and four contributions. It checks the final
ordered rows, facet results, revisions and birth stamps against the scanning
interpreter. The second sweep holds the graph at 1,280 entries and varies
the number of adjacent blocks replaced. These are Lean model measurements.
The TypeScript, Rust and Elm runtimes still use their existing storage.

## Measured sequences for distant edits

The [publication engine](IndexedEngine.lean) accepts a storage implementation
with proofs of its edit, lookup and validation laws. All three persistent
stores accept the same batches and share the same code for refreshing
facets, updating births and rejecting failed drafts.

| Store | Best fit | Cost to watch |
| --- | --- | --- |
| [`Indexed`](Indexed.lean) | Edits clustered around a cursor | Each intervening entry moves on a long seek. |
| [`Measured`](Measured.lean) | Repeated edits at distant positions | Per-key searches, mask collisions and subtree rebuilding. |
| [`Adaptive`](Adaptive.lean) | Initially local edits that become scattered | Promotion costs a full traversal and persists for that branch. |

[The sequence tree](MeasuredTree.lean) stores entry count and a 1,024-bit
membership summary at each branch. Neither child can outweigh its sibling
by more than three to one. A positional edit descends by subtree size,
sharing unaffected branches. A deletion can cross both children. If a
weight bound breaks, the affected subtree is rebuilt from halves. Thus
the positional path has logarithmic depth, but rebuilding can reach the
root. A negative membership test skips a subtree. A positive test still
requires exact checks at the leaves. Dense masks, large replacements and
frequently repeated keys can make queries expensive.

### When to switch

Each branch starts on the cursor. [Complexity.lean](Complexity.lean)
counts structural work in three units that the policy weights equally.

- `seek_exact` counts one transfer per entry crossed, exactly the absolute
  distance to the clamped target. An end-to-end seek crosses all n entries.
- `logarithmic` bounds the number of internal branches on any path by
  `L = 3 * (floor(log₂ n) + 1)` for positive n. The empty tree has height
  zero. At most three quarters of the weight survives each descent, so
  three descents more than halve it. `point_exact` proves that the tree
  produced by an in-bounds one-for-one splice equals a single path of
  links ending in a new leaf. Subtree sizes stay constant.
- `startup_exact` counts the nodes in a freshly built tree, exactly
  `max 1 (2*n - 1)`. This is the promotion threshold.

For a single in-bounds replacement with travel d above L, the cursor
earns d − L credit. Any other accepted batch resets credit. The edit
that reaches the threshold runs on the tree. Rejection discards the
draft, including any speculative conversion. Promotion lasts for the
rest of that branch. Earlier versions keep their own position and credit.

At 96 entries, three alternating moves of 95 earn 222 steps against
191 nodes. `Adaptive.decision_sound` proves that given the prior streak,
the switch predicate implies that building the tree and following the
paths **would have fit** within the cursor transfers over that streak,
including the proposed edit. The proof allows any valid tree for each
sequence. Past transfers have already been spent. A sudden return to
local edits can still make conversion a loss.

The model omits list materialization and splitting during construction,
index updates within a transfer, mask searches, allocation and dirty-key
processing. A multi-entry deletion can cross branches and a resize can
trigger a subtree rebuild. The point bound does not price those batches.

### Proofs and measurements

`Measured.splice_exact` proves the balance invariant, sequence order and
removed slice survive an edit. `Measured.search_exact` proves that pruning
preserves every match, even with collisions. `Measured.replay_exact` and
`Adaptive.replay_exact` use the shared engine proof to establish agreement
with full recomputation on every finite log. The structural bounds above
do not guarantee elapsed time, memory usage or future locality.

Run `lake build` and `lake env lean --run IndexedBench.lean --tree`.
[The tests](MeasuredTests.lean) cover cross-boundary deletion, collisions,
repeated growth on one side, speculative promotion and persistent branches.
The comparison rotates the timing order and reports median microseconds
over nine runs of 24 commits. It checks the final contributions, owner
demands, revisions, facet values and birth stamps across stores. Setup
includes a seek to the middle that leaves promotion credit at zero. Setup and verification are outside the timer. Any conversion
during the workload is timed. The original scanning comparison remains
available by omitting `--tree`.

### Carrying the optimization into generated runtimes

An application describes an ordered edit. The compiler can specialize a
single in-bounds replacement to a fixed-width store. Cursor position,
credit and tree layout are private to each version. Two versions can
have the same values and different costs for their next edit.

[GenerateTape](GenerateTape.lean) packages a reusable store with a generated
decision function in `.lake/tape/`. Run from this directory.

```sh
lake build GenerateTape
lake env lean --run GenerateTape.lean ts
lake env lean --run GenerateTape.lean rust
lake env lean --run GenerateTape.lean elm
lake env lean --run GenerateTape.lean forth
sh check-tape.sh
```

| Target | Construct | Replace | Sharing |
| --- | --- | --- | --- |
| [TypeScript](../libraries/typescript/src/ordered/tape.ts) | `Tape.from(xs)` | `t.replace(i, x)` | Linked objects |
| [Rust](../libraries/rust/src/ordered/tape.rs) | `Tape::new(xs)` | `t.replace(i, x)` | Single-threaded `Rc` |
| [Elm](../libraries/elm/src/Plankton/Tape.elm) | `Tape.fromList xs` | `Tape.replace i x t` | Lists and union values |
| [Forth](../libraries/forth/adaptive.fs) | `n numbered` | `t i x replace-one` | Arena nodes |

A successful edit returns a new version. Out-of-range edits return
`null`, `None`, `Nothing` or zero in Forth. Check the index before specializing a
general splice, since the general interpreter can append past the end.
A cursor moves one stack cell per crossed entry. Promotion builds a
balanced tree once. Subsequent replacements copy one path and share
siblings. Fixed width lets every fork recover its split from the parent
width. Reading all `values` costs a traversal. Payloads are shared and
should be treated as immutable.

[TapePolicy](TapePolicy.lean) interprets the same arithmetic with natural
numbers and with three source emitters. Lean checks the credit,
construction threshold and choice against the reference definitions.
Each backend supplies integer logarithm and natural subtraction.
Use widths within the target's integer range (in particular, positive
signed 32-bit widths for Elm's integer division). The proofs cover
natural arithmetic. Native code, integer limits and allocation remain
outside the proofs. [The check](check-tape.sh) compares contents and
credit or promotion against `Adaptive.execute` after editing and forking
retained versions. It also checks invalid indices on each target.

### Ordered changes across targets

[GenerateTape](GenerateTape.lean) also emits an incremental interpreter
alongside each store. Its input is the ordered sequence **after planning
and sampling**. No new application syntax is needed. A contribution
carries a unique occurrence handle, facet token, rank, optional binding
key and sampled value. An owner carries a key and the keys it captures.
A successful batch is a list of `{ offset, remove, insert }` splices.
Each splice counts from zero in the draft left by its predecessor.

| Target | Module | Initial state | Successful batch | Host failure |
| --- | --- | --- | --- | --- |
| TypeScript | `changes.ts` | `empty<T>()` | `execute(old, edits)` | `null` |
| Rust | `changes.rs` | `Cache::<T>::empty()` | `execute(&old, Ok(&edits))` | `Err(message)` |
| Elm | `Changes.elm` | `Changes.empty` | `Changes.execute old (Just edits)` | `Nothing` |

Each call returns the next cache and the distinct facet and owner keys
refreshed at commit. A rejected batch returns the prior publication and
empty work. An accepted empty batch increments only the revision. Read
the revision to distinguish those outcomes. Use natural offsets, removal
counts and handles. Rust payloads must implement `Clone`. TypeScript
callers should treat the entries and their payloads as immutable.

For example, this TypeScript batch moves a contribution to the front
without changing its handle. The duplicate in the intermediate draft
is legal. The removal uses index 2 because insertion shifted the row.

```ts
import { empty, execute } from './changes'

const row = { handle: 7, token: 'tools', rank: 'Normal', value: 'Cut' } as const
const [old] = execute(empty<string>(), [{
  offset: 0, remove: 0, insert: [{ owner: 'editor', captures: ['paper'] }, row]
}])
const [next, work] = execute(old, [
  { offset: 0, remove: 0, insert: [row] },
  { offset: 2, remove: 1, insert: [] }
])
// next.facets.get('tools') contains 'Cut'. work.facets contains 'tools' once.
// next.births.get('paper') is still 1. work.owners is empty.
```

[Ordered](Ordered.lean) gives the splice equations and transaction one
interpretation in Lean. [OrderedCode](OrderedCode.lean) instantiates them
for source generation. The generated fold accumulates removed entries
before inserted entries for each edit, checks the final draft, then
publishes the two refreshed maps together. Priority order and keyed
selection decisions come from `Laws`. Births follow final membership,
so removing and restoring an owner within one transaction preserves
identity.

- `fold_exact` proves equality of both the final sequence and the ordered
  invalidation list with `Incremental.prepare`.
- `transaction_exact` proves equality of the entire Lean cache and work
  with `Incremental.execute`. `replay_exact` transfers the result to full
  recomputation for arbitrary finite logs.
- `birth_exact` proves that the generated decision table agrees with
  `Change.advance` for every owner key.
- [ChangeCases](ChangeCases.lean) generates target inputs and expected
  observations. The native runners compare revisions, worklists, ordered
  handles, facet values and birth stamps after each transaction.

### Stable order in generated stores

Offsets are coordinates in the current draft. Each row also has a
persistent order key. Insert an entry between keys `[1]` and `[2]` and
the new key is `[1,1]`. Insert again between `[1]` and `[1,1]` and
the new key is `[1,0,16384]`. The original rows keep their keys,
including every row whose offset just changed.

The allocator uses lexicographic lists of digits from 0 through 32767.
A real key is nonempty and ends in a positive digit. At a shared prefix
the allocator descends into the remaining gap. A saturated digit can
always be extended. The empty list denotes an open boundary. Order keys
are internal to a version. Independent branches can allocate the same
key and a deletion can free a key for reuse. Contribution handles still
identify occurrences across moves.

[OrderedCode](OrderedCode.lean) emits a left fold over the draft. The
native step finds each offset by subtree size, retracts removed rows,
then assigns keys to inserted rows in source order. A one-for-one
replacement at an existing position keeps the displaced key. The next
splice sees the resulting tree. No step flattens the tape or renumbers
a suffix. Empty commits share all roots.

[IndexIR](IndexIR.lean) drives the projections for each row.

| Projection | Stored information | Use |
| --- | --- | --- |
| Handle | Occurrence counts and number of duplicated handles | Accept a draft exactly when no duplicates remain. Skip both writes for an unchanged handle. |
| Bucket | Token → stable key → raw entry | Recompute only affected tokens in source order, including hidden inputs. |
| Membership | Owner or capture key → reference count | Preserve the birth until the last demand disappears, including repeated captures. |

The count of duplicated handles changes only on crossings between one
and two occurrences. A move may temporarily have two or more copies.
Rejection discards the draft and its private index roots. Retained
versions share the untouched subtrees.

The ordered cache now uses a rank-indexed AVL tree for all workloads.
The standalone fixed-width adaptive `Tape` above remains available.
The cache's internal `tape` field has changed type. In TypeScript use
`Array.from(cache.tape.values())` for an array. Rust returns borrowed
entries from `values()`. Elm uses `Ranked.values`. The application splice
format, facet reads, births and revision semantics are unchanged.

- [TypeScript](../libraries/typescript/src/ordered/avl.ts) and [Rust](../libraries/rust/src/ordered/avl.rs) use persistent AVL
  maps with cached subtree counts. [Elm](../libraries/elm/src/Plankton/Ranked.elm) uses a ranked
  tree for the tape and Dict for its other indexes.
- [StableOrder](StableOrder.lean) proves allocation between neighbors,
  preservation of the surrounding keys, equality of the erased draft
  and dirty stream, and the count update for arbitrary splices.
  `execute_exact` includes rejected drafts. `replay_exact` gives the same
  observations as full recomputation on every finite log.
- The native tree rotations, key encodings and source printers are
  tested separately. The conformance check compares every order key
  as well as observations, including forks from retained versions,
  repeated insertions into a narrowing gap and a temporary triplicate.

Each affected entry requires a bounded number of tree operations plus
updates for its captures. Rank lookup takes logarithmic tree depth.
Key comparisons and copying depend on digit length. Repeated insertion
into a narrow gap can grow the keys without bound. Dirty facets still
reduce all their raw inputs. There is no general logarithmic bound on
the entire transaction.

### Measuring inserts and deletes

Run `sh bench-tape.sh` with the prerequisites for `check-tape.sh`.
The suite uses compiled Lean, optimized Rust, bundled TypeScript on
Node and optimized Elm on Node. Each sample starts from a retained,
already mounted version with four contributions and one owner per block.
Front and middle alternate insertion and deletion of one contribution
at the same offset. Nearby and jump replace one value in alternating
blocks. Grow inserts 128 entries with distinct tokens at offset 1,
repeatedly narrowing the same gap. Shrink removes 128 entries from
the front, crossing both contributions and owners. Logs are prebuilt.
Each runner checks revisions, final values
and the starting version. Elm times the synchronous port call including
the checks and verifies the reply count on exit.

One local run, median microseconds for 128 commits over nine samples
after two warmups. Lower is faster.

| Entries | Pattern | Lean adaptive | Rust | TypeScript | Elm |
| ---: | --- | ---: | ---: | ---: | ---: |
| 320 | Front | 131 | 335 | 301 | 608 |
| 320 | Middle | 178 | 303 | 339 | 564 |
| 320 | Grow | 159 | 384 | 306 | 521 |
| 320 | Shrink | 75 | 198 | 170 | 439 |
| 1,280 | Front | 152 | 301 | 285 | 609 |
| 1,280 | Middle | 357 | 286 | 281 | 567 |
| 1,280 | Grow | 178 | 348 | 290 | 478 |
| 1,280 | Shrink | 81 | 193 | 162 | 398 |
| 5,120 | Front | 165 | 282 | 276 | 552 |
| 5,120 | Middle | 1,261 | 291 | 285 | 607 |
| 5,120 | Grow | 197 | 330 | 306 | 677 |
| 5,120 | Shrink | 90 | 204 | 188 | 451 |
| 5,120 | Nearby | 464 | 306 | 330 | 601 |
| 5,120 | Jump | 18,449 | 325 | 281 | 548 |

Running the same front workload at 1,280 entries against the earlier
rebuilding stores at `0c5312f5f3` took 159,614 µs in Rust, 93,988 µs
in TypeScript and 127,693 µs in Elm. Lean's adaptive reference uses a
cursor and measured tree, so these numbers compare different strategies.
The measurements exclude mounting and memory use. Alternating insert
and delete reuses the gap. Even the growth run covers only 128 edits.
Longer runs and large shared facets can have different costs.

These modules are the common change path for the three generated tape
runtimes. The workspace graph hosts and the shipped registry still have
their own planning, sampling, publication and cleanup. A host adopting
this path must supply stable handles and ordered edits, retain the prior
cache until commit and publish the resulting dirty keys to its observers.

## What belongs in the prelude?

[PlanktonPrelude.lean](PlanktonPrelude.lean) is an explicit Lean import.
The language decides which contributions survive key selection and in
what order. A reducer consumes that ordered list. The prelude defines
reusable reducers without knowing anything about documents or panels.

```lean
import PlanktonPrelude
open Plankton

def second := Prelude.after .dropFirst Prelude.first

def readings := plankton% {
  Σ ordered : Reading via Prelude.collect
  Σ winner : Reading via Prelude.first
  Σ runnerUp : Reading via second
  Σ total : Reading via Prelude.count
  Σ summary : Reading → Summary via summarize
}
```

Only `summarize` needs a host combiner in this example. The short form
takes a Lean expression of type `Reduction`. The long form binds a host
symbol with an explicit output type. A host operation named `collect`
keeps its original meaning in `Σ labels : Label → Labels via collect`.

| Prelude operation | Inferred result for input `T` | Empty input |
| --- | --- | --- |
| `collect` | `List<T>` in effective order | Empty list |
| `reverse` | `List<T>` in reverse order | Empty list |
| `rest` | `List<T>` after dropping the first item | Empty list |
| `first` | `Option<T>` for the highest-ranked surviving input | None |
| `last` | `Option<T>` for the last surviving input | None |
| `count` | `Nat` | Zero |
| `nonempty` | `Bool` | False |

The [core](Plankton.lean) represents a portable reducer as a sequence of
list transformations followed by a typed projection. `Prelude.after`
prepares the input before applying a reducer. For example, `last` is
`after .reverse first`. A new composition such as `second` requires no new
backend code. New primitives need a Lean interpretation and a lowering
for each target. Arbitrary Lean functions cannot be exported this way.

The [TypeScript](TypeScript.lean), [Rust](Rust.lean) and [Elm](Elm.lean)
emitters compile these operations directly. Optional values become a
tagged `none` or `some` object, `Option` or `Maybe`, respectively. Counts use
the native collection length type. The workspace now needs six host
operations and the shared workspace needs seven. Neither requests a
`combine` port. Both still require the runtime's facet capability.

Lean proves laws for all payload types, including the equivalence of
`last` and `List.getLast?`. [GeneratePrelude.lean](GeneratePrelude.lean)
evaluates the seven reducers and an application-defined composition on
five input lists. The platform check compiles and runs 40 comparisons per
language, including empty, zero-valued and duplicate inputs.

## Opt-in standard library

Choose the smallest import that covers the program. Each row includes
its dependencies. The two messaging modules are independent.

| Lean import | Adds | Depends on |
| --- | --- | --- |
| `Plankton` | Core declarations, reduction representation and checking | Lean |
| `PlanktonPrelude.Forms` | Derived forms, syntax and shared owner inference | `Plankton` |
| `PlanktonPrelude` | Seven reducers, `after`, service resolution and reducer laws | `PlanktonPrelude.Forms` |
| [`PlanktonStdLib.CommandRegistry`](PlanktonStdLib/CommandRegistry.lean) | `StdLib.commandRegistry`, `StdLib.dispatch` and dispatch laws | `PlanktonPrelude` |
| [`PlanktonStdLib.EventBus`](PlanktonStdLib/EventBus.lean) | `StdLib.eventBus`, `StdLib.publish` and publication laws | `PlanktonPrelude` |
| [`PlanktonStdLib`](PlanktonStdLib.lean) | Both messaging modules | The two imports above |

The standard library is a separate Lake library in this package.
Run `lake build PlanktonStdLib` to build it independently of the code
generators and platforms. [Workspace.lean](Workspace.lean) imports only
the prelude.

### Commands and events

A command picks one handler. An event reaches every effective listener.
[GenerateMessaging.lean](GenerateMessaging.lean) uses both with a removable plugin.

```lean
import PlanktonStdLib
open Plankton

def messaging := StdLib.commandRegistry [("save", "Command"), ("undo", "Command")] ++
  StdLib.eventBus [("changed", "Listener")] ++ plankton% {
    ≡ defaults [save ← localSave, changed ← audit]
    ≡ plugin [save ← cloudSave @high, undo ← revert, changed ← refresh @high]
    ⊔ plugins [plugin]
    ≡ app [defaults, plugins]
  }
```

Each pair names a facet and its application-defined handler type. For
example, `save` expands to `Σ save : Command via Prelude.first`, and
`changed` expands to `Σ changed : Listener via Prelude.collect`.
Names are fixed at compilation and share the program's namespace.
Different commands can use different types. Plugins can change handlers
at runtime. A palette that discovers new command IDs at runtime would
need an additional index.

Sources return functions. Keep the actual save inside the returned
function because reading a facet can evaluate even a losing source.
Priority orders contributions, ties follow traversal order, and a shared
binding key suppresses later contributions with that key. The example
leaves listeners unkeyed so both run.

| Mounted extensions | Save A | Undo A | Publish revision 7 twice |
| --- | --- | --- | --- |
| Defaults and plugin | cloud-A | undo-A | refresh-7 audit-7 refresh-7 audit-7 |
| Defaults only | local-A | missing | audit-7 audit-7 |
| Nothing | missing | missing | No deliveries |

The host reads the current facet once per call. Replacing a plugin
changes membership for the next call. No graph update is needed to send
the same event again. There is no queue, replay, or background subscription.
The [TypeScript](messaging/run.ts), [Rust](messaging/run.rs), and
[Elm](messaging/Messaging.elm) examples invoke the functions and collect
their results. Application code controls effects and error handling.

Lean proves that the two builders require only facets. The example adds
precedence and a replaceable slot. Lean checks its platform requirements
and links the five source signatures on all three targets.
`StdLib.dispatch` and `StdLib.publish` model pure application of the
selected functions. Run `sh check-platforms.sh` to compare the three
executions with Lean through mount, removal, restoration and unmount.

## Scorecard

Unicode and ASCII spellings can mix freely. [Workspace.lean](Workspace.lean)
includes both complete versions and a Lean proof that they produce the same
program. The words `facet`, `service`, `factory`, `slot` and `group` become
keywords when the Plankton scope is open.

| Form | ASCII | Meaning |
| --- | --- | --- |
| `Σ f : I via Prelude.collect` | `facet f : I via Prelude.collect` | A portable reduction. Infer the output from the reducer. |
| `Σ f : I → O via c` | `facet f : I -> O via c` | A Facet. Apply `c` to the whole ordered sequence of inputs, including the empty sequence. |
| `★ s : T` | `service s : T` | A Service. Exactly one provider makes it ready. Missing and conflicting providers remain observable. |
| `⚙ x : T := make(a,b) []` | `factory x : T := make(a,b) []` | A Factory exporting T. Capture the exports of a and b in that order. Each registry shares the same mounted x across references. |
| `∿ hook(f,s)` | `~ hook(f,s)` | Observe published inputs while the owner is mounted. |
| `∿! hook(f,s)` | `~! hook(f,s)` | Require a subscription that returns cleanup. |
| `⊔ x [a,b]` | `slot x [a,b]` | A Slot. Replacing its children retains x. |
| `≡ x [a,b]` | `group x [a,b]` | A group. Nest freely without acquiring anything for the brackets themselves. |
| `f ← read` | `f <- read` | A deferred Facet source. Receive the enclosing Factory's exports, or no arguments in a group or Slot. |
| `self ↦ s` | `self \|- s` | Provide the enclosing Factory's exports as a Service. |

Inside brackets, a bare name reuses a previously named Factory, Slot or group.
Append `@high #"key"` to a contribution to set precedence and a Facet-local
key. Both are optional. Precedence runs from highest through high, default
(omitted), low and lowest. Stable order first, then first per key wins.

A declaration defines a reusable extension. The host selects which groups to
configure and when to replace children. Two references to a group reuse
its bindings. Writing two arrows creates two bindings.

## Try it

From this directory with Lean via elan and the repository's npm dependencies
installed, run `sh check.sh`. It builds Lean, checks the generated modules for
drift, type-checks all seven TypeScript hosts and compares their workspace frames.
The [workspace](Workspace.lean) includes positive and negative grammar examples.

```sh
lake build
lake env lean --run Main.lean json
lake env lean --run Main.lean diagram
lake env lean --run Main.lean ts
```

After editing the example, refresh all seven TypeScript outputs and the reusable
snapshot driver, then check the result.

```sh
sh generate-typescript.sh
sh check.sh
```

## The language and the TypeScript runtime

This directory contains the Lean implementation of the **Plankton language**.
The sibling [plankton package](../libraries/typescript) supplies the TypeScript runtime
that Zoo Design Studio uses today. The [generated module](generated.ts)
uses that runtime through [the Preact adapter](preact.ts).

The package uses a [generated policy module](../libraries/typescript/src/policy.generated.ts)
with no runtime imports. [GeneratePolicy.lean](GeneratePolicy.lean) specializes
three decisions from the reference models.

* `ordered` fills one bucket per rank in [priorityOrder](Laws.lean). Traversal
  order breaks ties. This runs before any source is read.
* `acceptKey` specializes `select` for absent, fresh and repeated keys.
  `selectionStep` proves those cases suffice for every input and suffix.
  Each facet supplies its own Set per transaction, so object and symbol keys
  keep their JavaScript identity.
* `resolveProviders` evaluates [cardinality](RegistryLaws.lean) on symbolic
  providers. A conflict carries the first two providers and the entire
  remaining sequence, including their origins.

Lean checks the model and the specialization lemma. The translation to
JavaScript arrays, Sets and provider records is tested by the conformance
suite. The package supplies the runtime for signals, guarded service handles
and effects. The lifecycle rules below coordinate those effects.

Run `sh generate-policy.sh` here to regenerate the checked-in module.
`sh check.sh` checks for drift. Building Zoo Design Studio needs no Lean
toolchain.

### Dependency planning

[Planning.lean](Planning.lean) models definitions and keys separately. A group
has indexed children, a factory has named dependencies and a binding has no
edges. The planner records groups as completed so a shared group expands
once. Only factories and bindings appear in the executable order.

[GeneratePlanner.lean](GeneratePlanner.lean) compiles the same visit decision
tree and node layouts into the [TypeScript traversal](../libraries/typescript/src/planner.generated.ts).
The emitter implements recursion with native Maps and Sets, preserving the
original objects and structured occurrence paths. The [public facade](../libraries/typescript/src/planner.ts)
owns the error class and signature. The registry still resolves dynamically
acquired children, verifies captured factory identity and manages lifetimes.

A dependency already completed in this plan needs no recursive visit.
`registeredSkip` proves that the guard tree skips such a key outside the
active path, even if another definition won. TypeScript and Rust check
completion before allocating a dependency path. Elm checks ancestry as
well, since a mounted parent can still be visiting its children. Unknown
dependencies still require discovery. Registering a factory here means
encountering it in a draft, so applications can supply roots in any order.

For any successful reference traversal, Lean proves the following.

* `sound` preserves prior completions, keeps active keys separate, and covers
  every non-shadowed root by key. `planned` specializes it to a fresh plan.
* `Valid.unique` gives duplicate-free executable keys. `Valid.earlier` places
  each non-shadowed dependency key before its consumer provided that key
  cannot denote a group. Another definition with that key may have won.
* `Valid.closed` and `Valid.acyclic` show that dependency edges between
  selected keys stay within the plan and admit no infinite descending chain.
  `backEdge` shows that visiting a live active key with fuel reports a cycle.

The reference evaluator distinguishes fuel exhaustion from a cycle. The
proofs do not establish a sufficient fuel bound or termination of the native
recursion. The TypeScript lowering and path diagnostics remain tested.
`sh check.sh` compares exact orders or cycle errors on all 512 three-node
directed graphs, each with two root arrangements and three identity modes
(distinct keys, shared key, preselected winner). The [fixture generator](GeneratePlanCases.lean)
supplies 3,072 cases for Preact. [The same runner](conformance/planner.ts)
also compares constructor order or cycle rejection for all 1,024 distinct-key
cases on Snapshots and the resource table. Both use object identity. Regenerate the
package planner with `sh generate-planner.sh`.

### Lifetimes and observation

[Lifecycle.lean](Lifecycle.lean) describes what happens to each key in the
published and draft maps. [GenerateLifecycle.lean](GenerateLifecycle.lean)
specializes those decisions into the [TypeScript runtime](../libraries/typescript/src/lifecycle.generated.ts).

| Old | Draft | Successful acquisition | Failed acquisition |
| --- | --- | --- | --- |
| Present | Present | Retain, rejecting changed captures before publication | Keep old owner |
| Present | Absent | Stop and dispose | Keep old owner |
| Absent | Present | Start after retirement finishes | Dispose without starting |

A replacement changes the selected owner's children. Each acquired key
represents its own lifetime even if two factories return the same object.
The registry records a provisional owner before reading its exports or
children so a throwing getter still triggers cleanup.

* `startIff`, `retireIff` and `rollbackOnlyNew` characterize membership in
  the schedule. Publication precedes retirement, which finishes before
  startup. A publication or cleanup error cannot undo the committed graph.
* `releaseBefore` applies the planner's ordering proof to lifetime edges.
  A consumer releases before its dependency and a child before its owner.
  [CleanupOrder.lean](CleanupOrder.lean) extends this to transitive
  dependencies, retained instances and rollback.
* `readableIff` excludes acquisition, including reads of cached observations.
  `sameRevision` proves that two modeled cells expose the same completed
  transition assuming observers see only batch boundaries. Preact implements
  tracking, caching and delivery. The proof does not cover its scheduler.

The registry supplies factory calls, staged writes, state storage and error
aggregation. The generated driver awaits release and resets the phase in the
same async function. An extra async wrapper can let a queued configuration
observe a registry still settling after its final cleanup.

#### Cleanup across resources

Suppose a board captures a feed, and the feed captures a grid connection.
The board may still use the connection during cleanup. Each row below
shows the order in which the registry finishes an instance's cleanup.

| Operation | Cleanup queue | Still live |
| --- | --- | --- |
| Remove all three | Board, feed, grid | None |
| Replace the board with a new consumer of the same feed | Old board | Feed and grid |
| Fail after constructing a provisional board and feed against an existing grid | Provisional board, provisional feed | Grid and the entire old graph |

[CleanupOrder.lean](CleanupOrder.lean) treats each identity as one acquired
instance. A capture points from consumer to dependency. The following
results concern arbitrary finite chains of these edges.

- `fromPlanner` connects the planner's successful walk to the disposal
  order. `Ordered.safe` proves that any prefix containing a dependency
  already contains all its consumers, including indirect ones.
- `retainedClosed` explains why the filter can skip retained instances.
  A retained consumer must keep the same captured dependencies, and the
  surviving graph must include them. Child lists may change independently.
- `settlement` uses the lifecycle stage predicates. At any consumer in
  either filtered queue, each dependency is absent from the completed
  prefix and is either retained or strictly later in the queue.
- `unwind` proves the same property for a failed draft using reverse
  acquisition order. Successfully returned instances must have been
  acquired after their dependencies. A constructor that throws before
  returning remains responsible for its own partial work.

Lean also checks two counterexamples. Keeping a consumer while dropping a
capture breaks the guarantee. Declaring the same instance as both a child
and a dependency creates opposing constraints that no order can satisfy.
TypeScript and Rust reject a lifetime cycle before publication. During
rollback they unwind the draft in reverse acquisition order if its full
lifetime graph is cyclic. This prioritizes constructor dependencies over
child ordering for that draft.

The model assumes the host finishes each instance's cleanup before moving
to the next. The managed registries await stop and disposal in sequence.
The proof concerns scheduling. It cannot ensure that a callback succeeds,
that a foreign runtime implements the model, or that an unrelated external
handle stays valid. Elm emits starts in acquisition order and cleanup in
reverse acquisition order. Elm and Gforth reject invalid drafts before
any effects run. Gforth hooks must complete synchronously without throwing.

[ResourceOrder.lean](ResourceOrder.lean) specializes the lifecycle schedule
to snapshot passes. `sameHooks` proves that the managed membership predicates
select the same starts and stops as the ownership transition table. Elm
keeps the previous registration list filtered to retained keys and appends
fresh keys in construction order. Reordering roots leaves surviving instance
IDs in place. Removing and later remounting a key gives it a fresh position.
This removes sorting by instance ID at the cost of storing a list and
checking retained keys against the new dictionary on publication.

TypeScript and Rust register each instance after its dependencies and before
visiting its dynamic children. For a draft ordered `[grid, board, display]`,
where the board captures the grid and constructs the display, reversing
the draft already supplies `[display, board, grid]`. The generated code
checks child keys against the registration prefix including the owner.
If no child is in that prefix, it skips building the release graph and
running the second traversal. `scanAligned` and `fastOrder` prove that
the scan suffices for both edge kinds given a dependency-first draft.
The proof concerns the order of mounted instances. Native group traversal
and key selection still need conformance tests.

A draft ordered `[display, grid, board]` can also be valid if the board
adopts an existing display. Reversing would stop the board too early.
The managed runtimes repair cleanup locally. They mark earlier children
during the scan, then propagate marks to their consumers and owned children
in registration order. A board adopting a display also has to wait for a
consumer of that display. A draft ordered
`[display, consumer, unrelated, board]` therefore cleans up in the order
`[consumer, display, board, unrelated]`. Unaffected roots go directly into
the output. The repair still scans the draft and writes the whole result.
Only graph allocation and recursive planning are limited to affected edges.

[Repair.lean](Repair.lean) proves more than validity of the resulting order.
Given a dependency-first registration of mounted keys, the initial marks
cover every prerequisite that would run too late. `sweepClosed` proves
that one forward pass closes this set. `repaired` applies the same edge
selection rules as the generators. With stable marks and sufficient fuel
for the full reference walk, both walks produce the same completion list
or report the same cycle key. Native membership checks, group expansion,
direct emission of unaffected roots and error formatting remain tested
implementation details. The [TypeScript comparison](../libraries/typescript/src/repair.test.ts)
enumerates all 4,096 combinations of earlier captures and child edges on
three mounted keys, including cycles.

Run `node targets/typescript/bench-repair.mjs d80361b` from the repository
root with that trusted baseline commit available locally. It compares the
generated TypeScript schedulers on 2,048 instances, checks identical order
and reports median microseconds per plan across 21 timed batches. The
benchmark excludes acquisition and user callbacks.

A failed draft with contradictory edges still unwinds in reverse
acquisition order to protect captures. Elm preserves its existing
dependency ordering without imposing managed child ownership.

Rust and TypeScript cache the roots surrounding one replaceable factory.
The first eligible edit indexes the registry. Subsequent edits revisit the
owner and its entire branch, including retained children. Surrounding
factories keep their resources and inspection rows. Reading the complete
factory list can still take linear time. Treat factory declarations as
immutable throughout registration.

This fast path requires a direct unkeyed owner without declared dependencies.
Surrounding roots must be distinct unkeyed leaves. They can depend on
earlier surrounding factories. A different owner or unsupported layout
can require a full scan. If the branch reaches a surrounding factory,
the runtime rejoins the draft in root order before publishing it.

For keyed factories, nested slots and groups, TypeScript saves a traversal
checkpoint on the first replacement. It remembers selected definitions,
the active ancestor paths and where to resume in each enclosing group.
Repeated edits to that owner reuse the earlier rows and plan its children
again. The later rows can be reused when the changed branch gives the
same answers for every key consulted by the rest of the traversal.
These checks include discarded definitions and entries preselected by an
enclosing plan. When an answer changes, traversal resumes with the next
sibling and can establish a new checkpoint after publication.

Bindings still install in traversal order, including custom callbacks.
The registry still builds a new mounted map, stages all facet sources and
checks cleanup order. Work and retained metadata can both be linear in
registry size. A successful configure or owner switch retires the previous
checkpoint. Treat group contents and factory definitions as immutable.
Use replacement to change children.

[Acquisition.lean](Acquisition.lean) proves that a successful traversal of
a closed middle region between two prepared sequences gives exactly the
full planner's completion list with sufficient fuel. The preload lemma
also preserves errors inside the region. These results concern the resolved
graph.

### Dynamic checkpoint reuse

[Checkpoint.lean](Checkpoint.lean) models the rest of a traversal as a
sequence of questions. For each key, which definition won selection? Has
it already run? Each answer can change which question comes next. Even a
definition that loses selection can affect the result.

`Query.replay` proves that agreement on the **previous** lookup path
preserves both the result and the entire path. There is no need to predict
the new path. Equal answers lead to the same next question at every step.

The original TypeScript strategy used keys alone. The `guarded` theorem
justifies two checks against the keys consulted by the remaining traversal.

1. **When saving**, the old branch must have emitted no consulted key.
   Otherwise removing it could expose a suppressed definition.
2. **When reusing**, the replacement must emit no consulted key.
   Otherwise a new winner or an already visited entry could change the result.

[Executable examples](CheckpointTests.lean) show why both checks matter.
Removing one winner even exposes a cycle. They also show why these tests
are conservative. Changing children from `[1]` to `[1, 6]` preserves the
answer for key 1 and the remaining traversal never asks about 6.
`agrees_replay` permits reuse here.

The [TypeScript registry](../libraries/typescript/src/registry.ts) now
records the selected definition for each key that the edited branch emits
and the remaining traversal consults. With the prefix fixed, these are
exactly the consulted keys whose seen status the branch changes. A key
already selected by an enclosing plan may still become seen for the first
time in the branch.

On replacement, each consulted key emitted by the new branch must have
the same recorded winner by object identity. Each key emits at most once,
so comparing the match count to the saved count catches removals too.
This scans only the new branch and allocates no winner map for disjoint
branches. The comparison uses the planner's selection because a mounted
instance can survive a change of definition under the same key.

`plan_eq_walk` connects the instrumented planner to the existing planner.
`resume_equivalent` proves that for any finite sequence of replacement
child lists at one checkpoint, the cached algorithm produces the same
ordered rows or modeled error (cycle or fuel exhaustion) at each step as
running the prefix, replacement and pending siblings again.
`failure_keeps_cache` proves that a failed edit preserves the prior cache.

The comparison assumes a successful, stable prefix including preselected
winners, the same owner, ancestor paths and pending siblings, and fixed
definitions and child lists outside the edit. Only emitted keys can change
the answers visible to later siblings. A new configuration or owner starts
a fresh history. Lean does not verify that TypeScript captures these frames,
records every lookup, or implements the modeled identities correctly.
Native adoption, callback effects and disposal remain outside this proof.

TypeScript and Rust now share unchanged cleanup order across publications.
[PersistentCleanup.lean](PersistentCleanup.lean) models an edit as two
unchanged ends and a replaced middle. Each page contains at most 64 keys
in reverse cleanup order. The registry checks for earlier children during
acquisition. Aligned drafts use the registration sequence directly. Other
drafts run the repair above, then store its reversed result. Publication
installs the new pages only after successful preparation. Rollback keeps
the previous pages and unwinds the provisional graph independently.

`Match.transition` proves exact reconstruction for any matching page cuts,
including matches after insertions or deletions. Filtering the old middle
against all next keys gives the same retirement order as filtering the
entire old plan. The dual result holds for starts when the new pages are
in acquisition order. Repaired drafts use the original acquisition order
for starts. `plannedRetire` connects this result to the full release walk
under its existing hypotheses. The native matcher and its alignment check
are tested separately.

`candidates` bounds retirement candidates by 64 times the number of old
pages between the cuts. Widely separated edits can include a large
unchanged middle. Matching keys takes linear time in the visited
region. Full acquisition visits the entire registry. The page directory costs one reference per
page. Matching pages share key storage across versions, and removed keys
are looked up in the old mounted table. There is no retained history
chain. See [measurement details](../docs/targets.md#registry-replacement).

Gforth allocates fresh tokens and accepts only earlier dependencies in the
same registry. `Registered.ready` proves this yields a dependency-first
order. `Complete.add` preserves the cache invariant and `Complete.demand`
proves that expanding registered roots includes every dependency.
`replacement` then proves that at every cleanup prefix, each released
resource’s direct and indirect consumers from the old graph have already
been released. The proof models lists by membership for demand. Native
pointer handling, duplicate elimination and callback behavior remain
implementation obligations. The [Gforth diamond test](../targets/forth/ordered/check.fs)
checks sharing, branch changes, invalid drafts and cross-registry rejection.

Run `sh generate-lifecycle.sh` to regenerate. `sh check.sh` compares
[128 Lean traces](GenerateLifetimes.lean) with the [TypeScript registry](conformance/lifecycle.ts).
The cases cover all pairs of subsets of three independent children under
one slot, in opposite traversal orders, with success or failure. They check
the event order and the values seen by a two-facet observer. The package
tests separately exercise shared dependencies, cycles and cleanup errors.

### Compatibility

There are three different compatibility questions here.

* **API** — do the names and types required by each caller exist?
* **Behavior** — what does a caller observe on attach, publication and removal?
* **ABI** — if separately compiled code shares a binary boundary, do calling
  conventions, representation and layout agree?

The linker checks logical signatures. The suites below test selected
behaviors. The backends compile separate programs and share no binary ABI.
A consumer that needs an immediate first value cannot infer that from
`∿!` alone. A program can link successfully on two platforms and receive
different callback sequences.

## What crosses the language boundary?

[Lean syntax](PlanktonPrelude/Forms.lean) expands into ordinary lists and tagged values.
Programs can use Lean functions and list concatenation before `Plankton.check`.
Names must be unique and references point backward, ruling out constructor
cycles. The checker distinguishes tokens, dependencies and children, and
matches the declared service and export names. Plankton links logical operation
signatures against an application adapter. The target compiler checks calls
to the host implementation.

[TypeScript](TypeScript.lean) maps type and operation names to the selected
host module. For [Preact](host.ts), constructors return a resource with `exports` and optional
`dispose`. The backend delegates acquisition, rollback, publication, reactive
reads and cleanup to [Plankton](../libraries/typescript/README.md). [Mermaid](Diagram.lean)
reads the same graph. Thick arrows capture dependencies, dotted arrows carry
observations, and plain arrows show installation or contribution.

```mermaid
flowchart LR
  p_panels["Σ panels"]
  p_editing["★ editing"]
  p_paper["⚙ paper"]
  p_paper -->|provides| p_editing
  p_editor["⚙ editor"]
  p_editor ==>|needs| p_paper
  p_panels -.->|paint| p_editor
  p_editor -->|page| p_panels
  p_outline["⚙ outline"]
  p_outline ==>|needs| p_paper
  p_outline -->|headings| p_panels
  p_quiet["≡ quiet"]
  p_quiet -->|help| p_panels
  p_loud["≡ loud"]
  p_loud --> p_quiet
  p_loud --> p_outline
  p_sidebar["⊔ sidebar"]
  p_sidebar --> p_loud
  p_app["≡ app"]
  p_app --> p_editor
  p_app --> p_sidebar
```

## A small lifecycle instruction set

[Instructions.lean](Instructions.lean) compiles the existing lifecycle
schedule into instructions indexed by the platform's resource model.
A backend supplies a renderer for each legal instruction. Lean specializes
the host calls during generation, so applications need no bytecode interpreter.

| Operation | Input and result | Managed | Snapshot |
| --- | --- | --- | --- |
| `create` | Construct one new owner from captured dependencies, returning a value or failure | Yes | Yes |
| `publish` | Make the complete draft visible as one revision | Yes | Yes |
| `release` | Stop and dispose a list of owners in computed order | Yes | — |
| `start` | Activate new owners and retain their cleanup handles | Yes | — |

A successful resident replacement creates any new owners, publishes the draft,
releases retired owners and starts the new ones. If preparation fails, the
release operand instead selects provisional owners. The failing constructor
is responsible for resources it never returned. The snapshot mode discards
a failed draft. Its instruction type cannot express start or release.
A scoped profile compiles graph construction in snapshot mode and runs a
separate managed scope when the host publishes a completed version.

The compiler emits the creation site once and calls it as traversal discovers
new keys. Publication is synchronous. Rust can keep pending settlement work
in a future, and Preact can publish the batch before awaiting cleanup.

### How small is small?

* `least` and `indispensable` establish the least set of operation names
  covering both continuations. `witnessed` proves that every operation in
  that set occurs in a one-key trace. For example, removing a key witnesses
  release, while a freshly published owner witnesses start.
* `compileExact` preserves the order of emitted fragments on both paths.
  `balanced` pairs each returned provisional owner with release on failure.
* `historySpec` proves that the visible value after any finite history is the
  latest successful draft, or the initial value if there was no success.
  `historyAgreement` derives equality across modes given the same drafts and
  outcomes. Callbacks may run at different times.

These are minimal vocabularies **for this decomposition**. They count
release once regardless of its operand. Other designs could fuse operations.
Storage, traversal, host functions, reading a published snapshot and native
scheduling are outside this instruction count. The proofs concern modeled
traces and emitted fragment order. They do not establish the semantics of
arbitrary foreign handlers.

## Eleven platforms, three languages

The [Rust](Rust.lean) and [Elm](Elm.lean) emitters consume the same checked
declarations as the seven TypeScript backends. Run the suite from this directory with Rust,
rustfmt, Node, Lean and Elm 0.19.1 installed. The comparison script copies the registry
sources in [targets](../targets) into `.lake` and generates the runtime
policies before compiling the example and conformance runners.

| Target | Platform | Source | Application host |
| --- | --- | --- | --- |
| TypeScript | Preact Signals | [Plankton](../libraries/typescript) | [host.ts](host.ts) and [demo.ts](demo.ts) |
| TypeScript | Tiny Pulse | [Standalone runtime and adapter](tiny/platform.ts) | [Host](tiny/host.ts) and [demo](tiny/demo.ts) |
| TypeScript | Tracked resources | [Signals Core and local owners](tracked/platform.ts) | [Host](host.ts) and [demo](tracked/demo.ts) |
| TypeScript | Sampled resources | [Local owners](sampled/platform.ts) | [Host](sampled/host.ts) and [demo](sampled/demo.ts) |
| TypeScript | TypeScript Snapshots | [Snapshot runtime](snapshot/runtime.ts) | [Host](snapshot/host.ts) and [driver](snapshot/demo.ts) |
| TypeScript | Scoped signals | [Version scope](scoped/platform.ts) | [Host](scoped/host.ts) and [demo](scoped/demo.ts) |
| TypeScript | Scoped refresh | [Version scope](refresh/platform.ts) | [Host](refresh/host.ts) and [demo](refresh/demo.ts) |
| Rust | Rust Scoped | [Session generator](NativeScopes.lean) | [native-scoped.rs](conformance/native-scoped.rs) |
| Elm | Elm Scoped | [Session generator](NativeScopes.lean) | [Host.elm](platforms/Host.elm) and [ScopedWorkspace.elm](platforms/ScopedWorkspace.elm) |
| Rust | Rust Signals | [Rust registry](../libraries/rust) | [workspace.rs](platforms/workspace.rs) |
| Elm | Elm Snapshots | [Elm registry](../libraries/elm) | [Host.elm](platforms/Host.elm), generated Runtime.elm and [DocumentWorkspace.elm](platforms/DocumentWorkspace.elm) |

```sh
(cd .. && npm ci)

sh check-platforms.sh
lake env lean --run Main.lean ts-tiny
lake env lean --run Main.lean ts-tracked
lake env lean --run Main.lean ts-sampled
lake env lean --run Main.lean ts-scoped --subscription
lake env lean --run Main.lean ts-refresh --subscription
lake env lean --run Main.lean ts-snapshot
lake env lean --run Main.lean rust
lake env lean --run Main.lean elm
lake env lean --run Main.lean interface
lake env lean --run Main.lean platforms
lake env lean --run Main.lean requirements
```

The original nine platforms run the ordinary workspace and compare four
frames byte for byte. The four scoped platforms also run the shared workspace
and compare its complete 18-event trace.
Inspect the emitted modules at `.lake/rust/examples/generated.inc` and
`.lake/elm/examples/Generated.elm`.

### Who calls whom?

Borrowing from [Roc platforms](https://www.roc-lang.org/docs/stable/langref/platforms/),
the host owns the entry point and decides when to call application code.
Plankton supplies the graph and named extensions. The host supplies these
operations, [inferred from their uses](Interface.lean).

```text
acquire  openDoc() → Document
acquire  attach(Document) → View
observe  paint(View, Live<List<Panel>>)
source   page(View) → Panel
source   headings(View) → Panel
source   help() → Panel
```

### Inferring runtime requirements

A **target** selects the output language. A **platform** describes what the
runtime and its integration guarantee. A **backend** pairs the two. For
example, this small platform supports a factory that samples a Facet.

```lean
import Platforms
open Plankton

example : preactBackend.target = snapshotBackend.target := rfl

def readings := plankton% {
  Σ samples : Reading → Total via sum
  ⚙ meter : Meter := connect() ∿! log(samples) []
}

example : Supports preactBackend.platform readings := by decide +kernel
example : Supports tinyBackend.platform readings := by decide +kernel
example : ¬ Supports snapshotBackend.platform readings := by decide +kernel
```

Preact Signals, Tiny Pulse, Tracked resources and all four scoped platforms meet the explicit subscription demand.
Change `∿!` to `∿` and any of the seven TypeScript platforms
can supply the required capabilities. [The test](Portability.lean) holds the
application adapter fixed as well.

[Inference](Platform.lean) scans every declaration because the host can mount
any named extension. Use `lake env lean --run Main.lean requirements` to see
which declaration introduces each requirement.

| Source | Capabilities |
| --- | --- |
| `Σ` or a contribution | Facet aggregation |
| `★` or a provider | Service resolution |
| `⚙` | Shared owner lifetimes, plus dependency capture for a nonempty argument list |
| `⊔` | Shared owner lifetimes and slot replacement |
| `@high` and other explicit priorities | Precedence |
| `#"side"` | Binding keys |
| `∿` | Observation after publication |
| Scoped platform binding | Shared resources across scopes |
| `∿!` | Observation after publication and subscription cleanup |
| `≡` | Only what its contents need |

A signal, a reference-counted handle and an instance ID can all implement
shared ownership. The graph cannot tell which representation the runtime
uses. Hidden effects in host code also cannot be inferred from a function's
name. Use `∿!` when a watcher requires a subscription. The CLI flag
`--subscription` strengthens all existing watchers in the input program.

### Adding a TypeScript platform

A [profile](Profiles.lean) combines storage, ownership and scheduling.
Here are two choices for the same immutable storage.

```lean
import TypeScriptPlatforms
open Plankton

def automatic : Profile where
  name := "Scoped signals"
  storage := .versions .everyWrite
  ownership := .scoped
  schedule := .tracked

def onDemand : Profile where
  name := "Snapshots"
  storage := .versions .everyWrite
  ownership := .unowned
  schedule := .sample

def files := TypeScript.generatePlatform automatic
def applicationRuntime := TypeScript.runtime automatic
```

Run `lake env lean --run Main.lean matrix` for all combinations and diagnostics.
The current adapters admit these choices.

| Storage | Ownership | Tracked signals | Explicit refresh | On-demand sample |
| --- | --- | --- | --- | --- |
| Package registry | Resident | Preact Signals | — | — |
| Resource table | Resident | [Tracked resources](tracked/demo.ts) | [Tiny Pulse](tiny/demo.ts) | [Sampled resources](sampled/demo.ts) |
| Immutable versions | Unowned | — | — | TypeScript Snapshots |
| Immutable versions | Scoped | [Scoped signals](scoped/demo.ts) | [Scoped refresh](refresh/demo.ts) | — |

Mutable registries own their resident resources. Only the resource table
exposes direct graph access. Versions have no resident effects. A caller
can add a scope to own subscriptions. Scopes require quiet retirement because
a removed watcher's inputs can be absent from the next version. Only the
resource table also supports a final notification before retirement.

Lean fills the proof field of a literal profile by decision. For dynamic
choices, `compose` returns a checked profile or a diagnostic. `compose_iff`
characterizes success by storage and scheduler ownership requirements and
direct access. `residentChoices` and `versionChoices` cover all capture,
versioning and refresh-error policies. `Profile.supports_iff` proves that for
any program and valid profile, capability support depends on the subscription
and sharing requirements. The scheduler must supply requested subscriptions
and the ownership policy must support any requested sharing.

### Who owns a subscription across versions?

```ts
const original = configure(p_app)
const renamed = original.update(p_paper, { title: 'Assembly' })
const live = new Scope()
const pinned = new Scope()
pinned.publish(original)
live.publish(original)
live.publish(renamed)
live.close()
pinned.close()
```

Creating a version starts no effects. Each scope keeps its own cleanup map
keyed by the watcher's immutable owner token. Changing the document keeps
the editor token, so its subscription sees the new document without restart.
Changing the editor's own token retires its previous subscription before
starting another. Rewinding can start a fresh subscription for a previously
retired token. Closing one scope leaves the other running. Historical reads
still work after both close. The host must close each scope explicitly.
Snapshot values must remain immutable and constructors must be safe to abandon.

[VersionScope.lean](VersionScope.lean) projects a history onto the presence
of a single watched token in a single scope. For every finite history,
`balance` proves that starts minus stops equals the last membership bit
when starting empty. `closed` gives equal counts on close. `resume` proves
that processing chunks with the last membership bit preserves the full
action sequence. The [generator](TypeScriptSnapshots.lean) specializes
the same transition table into stop and start guards.

The proof assumes successful synchronous starts and models cleanup calls.
It cannot guarantee that a host actually releases an external resource.
A throwing start owns cleanup of anything it acquired before returning.
The runtime removes a handle before invoking it and reports exceptions
after trying sibling cleanups. [Tests](conformance/scopes.ts) compare each
backend with 324 subscription histories and 729 six-step histories of
absence and two token identities while a second scope stays pinned.

### Ownership at publication

The [solar example](../examples/typescript/main.ts) declares a
single registry. Its two consumers depend on a single feed. Removing a
consumer and adding another in one transaction must keep the feed live.

[OwnershipEquivalence.lean](OwnershipEquivalence.lean) describes each
publication as the active roots and the factory identities reachable
from each one. For any fixed factory identity it compares three strategies.

1. **Reachability** checks whether any active root reaches the factory.
2. **Pooled ownership** retains surviving holders, adds new holders and
   observes whether the resulting holder set is empty.
3. **Reference counting** counts the roots that need the resource and tests
   whether that count is positive.

`reconcile_correct` proves that the resulting set has exactly the requested
members. `trace_equivalence` proves equality of the full start, keep, stop
and idle traces for any finite publication history and any matching initial
occupancy. `counted_equivalence` proves that the count-based trace also
agrees, even with repeated references. This compares individual resources. It assumes correct dependency
closures and stable identities. It leaves cross-resource ordering, host
failures and the correctness of the native emitters to separate checks.

The atomic boundary matters. If the courtyard alone holds the feed and the
bike co-op takes over, publishing the removal before the addition yields
`stop, start`. Publishing the complete replacement yields `keep`. A platform
with several live versions must include roots from **all** of them. Looking
only at the newest version would release resources that another view needs.

TypeScript and Rust already plan reachable factories and run ordinary
startup and disposal hooks. [GenerateOwnership.lean](GenerateOwnership.lean)
lowers the transition table for the snapshot platforms. Elm compares the
mounted resource keys of successive registries and returns effects only for
successful configurations. Gforth uses the resulting ownership counts in the
published snapshot. Its current registry adapter rebuilds the row list per
configuration. The lower-level ordered editor remains incremental.

### Resource bindings in the scoped platform

The [reference client](Workspace.lean) declares dependencies and observations.

```lean
plankton% {
  Σ panels : Panel via Prelude.collect
  ⚙ paper : Document := openDoc() []
  ⚙ editor : View := attach(paper) ∿! paint(panels)
    [panels ← page]
  ⚙ outline : View := attach(paper)
    [panels ← headings @high]
  ⊔ sidebar [outline]
  ≡ app [editor, sidebar]
}
```

`scopedFixture` binds the host's `connect` operation to `openDoc` and
`display` to `attach` for the versioned platform tests. Those bindings
are internal metadata. The client syntax has no lease annotation.
[WorkspaceHosts.lean](WorkspaceHosts.lean) checks the resulting host ports.
The [TypeScript](leases.ts), [Rust](conformance/native-scoped.rs) and
[Elm](platforms/Host.elm) hosts log the effects.

The two constructor rules produce three pool bindings and two host signatures.
The two views use the same `display(View) → Cleanup` operation on distinct
owner tokens. `connect(Document) → Cleanup` follows the paper. The editor's
`paint` watcher runs separately in every open view. The example
[host](leases.ts) logs acquisitions and releases. Real hosts implement
their own effects and return synchronous cleanup functions.

```sh
lake env lean --run Main.lean interface --shared
lake env lean --run Main.lean requirements --shared
lake env lean --run Main.lean platforms --shared
lake env lean --run Main.lean ts-scoped --shared
lake env lean --run Main.lean ts-refresh --shared
lake env lean --run Main.lean rust-scoped --shared
lake env lean --run Main.lean elm-scoped --shared
```

[Signals](scoped/shared.generated.ts) and [refresh](refresh/shared.generated.ts)
export the same application entry points. Use them directly from the driver.

```ts
import { configure, createSession, p_app, p_sidebar, replace } from './shared.generated'

const original = configure(p_app)
const session = createSession()
try {
  const left = session.open(original)
  const right = session.open(replace(original, p_sidebar, []))
  left.close()                 // The right view still holds the paper.
  right.publish(original)     // The outline returns.
} finally {
  session.close()             // Drain all remaining views.
}
```

The host chooses the session boundary, which versions to open and when to
close them. The generated session creates the pool, registers the hooks,
allocates a scope per view and tracks open views for shutdown. Closing a
view or session twice is safe. Closed views cannot publish again. A failed
open unwinds its scope. Closing a session attempts all remaining views
before reporting cleanup errors. [Session tests](conformance/sessions.ts)
exercise both drivers. Unmarked programs emit no session factory.

[Lean](PlanktonPrelude/Forms.lean) proves exact membership in the inferred pool
(`sharedOwners_iff`). [Linking](Link.lean) proves that every binding has the
right host signature (`Linked.providesLease`). [Capability inference](Platform.lean)
requires sharing exactly when the pool plan is nonempty (`sharing_inferred`).
For any marked program, `Profile.supports_shared` characterizes support
among the current TypeScript profiles as scoped ownership. Linking still
checks host signatures and requested application exports.

### Generating native scoped sessions

[NativeScopes.lean](NativeScopes.lean) consumes the same checked program,
inferred leases and subscription declarations as the TypeScript targets.
It generates the Rust and Elm session code. Each publication compares
membership before and after the move with membership in other views.
Those three bits select a row in an eight-entry decision table compiled
from [SharedOwnership.lean](SharedOwnership.lean). `boundaryCorrect` proves
that the start and stop decisions agree with changes in overall occupancy.
`lookupCorrect` verifies the index used by both generated lookups.

A single Lean phase list orders shared acquisitions, watcher cleanup,
last-holder releases, watcher startup and delivery. Both native runtimes
scan other views for holders. A subscription uses a view-local key, so
another view never suppresses its startup. The cleanup saved at acquisition
runs even if a different view releases the last reference.

| Native detail | Rust Scoped | Elm Scoped |
| --- | --- | --- |
| Graph | The Rust registry assembles a version from typed factories and deferred contributions. Retained exports are reused through generated accessors. | The Elm registry supplies immutable configure, replace and update. |
| Identity | Owner name and allocation identity of a retained `Rc`. Keep the slot selection when constructing an edited version. | Owner name and a revision stamp. Thread the session's revision supply through every branch. |
| Cleanup | The session removes and invokes a stored `FnOnce`. Dropping the session also drains it. | The session threads a dictionary of cleanup functions through pure updates and returns ordered events for the host. |

The native prototypes deliver a prepared frame on publication of a different
version. They assume pure frame construction, synchronous infallible lease
hooks and explicit session boundaries. This exercise covers published
versions, with no automatic tracking of unrelated external writes. The
TypeScript failure and rollback tests do not establish native error handling.
The original Rust Signals and Elm Snapshots adapters keep their original
contracts and reject cross-scope resource bindings.

Run `sh check-platforms.sh` first. Then `sh check-shared.sh` reruns the
focused comparison against its prepared dependencies and fixtures.
Inspect `.lake/shared.rs`, `.lake/elm/examples/Scoped.elm` and the
`.lake/shared-{ts,rust,elm}.txt` traces. The [TypeScript driver](conformance/native-trace.ts)
compares both TypeScript hosts before the script compares Rust and Elm.
Each native runner also checks the document acquisitions and releases
at every step of 7,776 Lean histories. These are finite tests of the
generated code. The Lean theorems concern the model and decision table.

### When does the last view release a resource?

The generated sessions use the lower-level `Pool` and `lease` API. Sharing is by
**pool and immutable owner token**. Two versions can share one token.
Updating the paper to a new token gives it a separate lifetime, even when
the values compare equal. Publishing an old version after the last release
reacquires its resource. Holding a historical graph alone keeps no lease.
An ordinary `new Scope()` stays isolated. Close every scope explicitly.

[SharedOwnership.lean](SharedOwnership.lean) models one token at a time.
Each step records the moving scope and whether its next graph holds that
token. The model permits arbitrary finite interleavings of any number of
scopes. `afterHistory` recovers each scope's membership from its own moves.
`cleanup_iff` proves that cleanup occurs exactly when the moving scope
previously held the token, now drops it, and no other scope held it.
`balance` proves that acquisitions minus cleanups equals one if any holder
remains and zero otherwise, starting empty. `joinCorrect` and `leaveCorrect`
relate the guards used by the TypeScript generator to the model.

The runtime stages acquisitions before retiring old watchers and resources.
Failed acquisition rolls back the new leases and preserves the old view.
An acquisition that throws before returning cleanup must unwind its own
effects. The pool removes the final handle before calling cleanup and
collects exceptions while releasing siblings. Publication is synchronous
and reentrant changes to the same pool are rejected.

[Shared-resource tests](conformance/shared.ts) compare both generated
runtimes against all 7,776 five-step histories of two scopes independently
choosing either token or closing, followed by closing both. They also check
three holders, different panels on one paper, independent pools, failed
acquisition and throwing cleanup. Lean proves the model's decisions.
The tests exercise their translation and the host callbacks.

### Generated runtimes

Tracked resources use Signals Core to track host reads and a revision signal
to invalidate queries on graph publication. The host installs the effect.
Sampled resources keep disposal and rollback, omit subscription startup,
and evaluate the watcher only on `graph.sample(owner)`. They expose the
current graph only. For historical reads, use versions.

[GeneratePlatforms.lean](GeneratePlatforms.lean) writes the modules selected
by each profile. Run `sh generate-typescript.sh` to regenerate or add
`--check` to verify them. [TypeScript.build](TypeScript.lean) checks the link
and emits application declarations. Hosts supply constructors, callbacks
and entry points. [Trace tests](conformance/composed.ts) compare the two resource variants against 324 Lean histories. [Variant tests](conformance/profiles.ts)
cover additional policies. These tests provide finite evidence about the
generated TypeScript. The proofs concern the Lean model.

The package can pass the captured export to the watcher (`.captured`) or
read it again after publication (`.atStartup`). Versions can advance on
`.everyWrite` or reuse the old graph when `Object.is` holds (`.onChange`).

All seven adapters are generated. The signals adapter defers reading exports
and children until the registry has registered the returned resource for
rollback. A failed getter or child builder therefore runs disposal. If a
constructor itself throws before returning a resource, it owns its cleanup.

| Generated platform entry point | Runtime dependency | Minified bytes | Gzip bytes |
| --- | --- | ---: | ---: |
| [Preact](preact.ts) plus Registry | Plankton package and Preact Signals | 13,931 | 5,421 |
| [Scoped signals](scoped/platform.ts) | Signals Core | 9,375 | 3,462 |
| [Scoped refresh](refresh/platform.ts) | None | 5,210 | 2,001 |
| [Snapshots](snapshot/platform.ts) | None | 2,405 | 1,086 |
| [Tiny Pulse](tiny/platform.ts) | None | 2,942 | 1,337 |
| [Tracked resources](tracked/platform.ts) | Signals Core | 7,287 | 2,845 |
| [Sampled resources](sampled/platform.ts) | None | 2,685 | 1,271 |

`node tiny/measure.cjs` bundles the platform exports and the registry needed
to run them, excluding application code. Snapshots now emits a local copy of
the same [policy](snapshot/policy.generated.ts) used by the package. Preact
continues to use the package's handwritten registry and signal integration.

At `4c47ece56f`, the Preact adapter (47 lines), snapshot adapter (55) and
snapshot storage (125) were handwritten TypeScript. All 227 lines are now
covered by generation. The measured Lean sources grew from 828 to 1,562
lines, including backend templates. The platform author's definitions contain
no TypeScript. The [backend](TypeScriptPlatforms.lean) and
[snapshot implementation](TypeScriptSnapshots.lean) still do.

For a different runtime with a compatible API, the seven operations are
the interface to implement.

| Export | Responsibility |
| --- | --- |
| `facet`, `service`, `slot` | Define contracts and a replaceable owner. |
| `owner<T>()` | Bind dependencies, construction, owned extensions and an optional watcher. |
| `provide` | Offer the owning value to a service. |
| `source` | Adapt an owned read to the runtime's representation of the owner. |
| `contribute` | Register a deferred read with precedence and an optional key. |

The [Preact adapter](preact.ts) re-exports four of the seven operations
directly from the package. It injects captured exports and passes signals
to watchers at startup. The [snapshot adapter](snapshot/platform.ts) injects
owner handles and samples a specific graph version. Snapshot modules also
export `configure` and `replace`, and their owners supply `sample`. The
[generated snapshot driver](snapshot/driver.generated.ts) implements traversal
and publication once for the runtime, independently of any workspace.

Compare [Preact output](generated.ts) and [snapshot output](snapshot/generated.ts).
The application declarations are identical. Only the platform import and
snapshot driver exports differ. TypeScript checks the adapter functions
at their call sites. Lean checks the declared capabilities and logical ports.
The adapter size excludes storage, scheduling, cleanup, and application code.

The [snapshot demo](snapshot/demo.ts) retains all four versions and samples
them after the final edit. The original document still says Sketch. The new
one says Assembly. TypeScript Snapshots has no Preact dependency. Host values
and declarations must be immutable, and constructors must be safe to abandon.
The runtime cannot undo external effects. Run `sh check.sh` to compare all seven
TypeScript platforms without building the Rust and Elm prototypes.

### How much of the runtime generator is shared?

[TypeScriptRuntime.lean](TypeScriptRuntime.lean) generates a dependency walk
for all seven TypeScript platforms. Each supplies TypeScript expressions for identifying
factories and bindings, following edges and handling a completed node.
Preact records a plan with paths and selected keys. Snapshots and the resource table
can acquire during traversal, so they also share `Store.emit` for reuse,
replacement and traversal of children discovered during construction.

All seven compile through `compileDriver`. Its mode index requires managed
drivers to supply startup and release handlers and rules out those handlers
for snapshots. Resident drivers share the release graph, disposal traversal,
and membership checks. Sampling omits the startup loop. Preact batches signal writes and awaits
cleanup. Tiny Pulse updates a synchronous listener set. Snapshots publishes
by returning an immutable graph.

### Storage, iteration and effects

[RuntimeIR.lean](RuntimeIR.lean) describes the body of a runtime operation.
The machine still chooses when to publish, retire, start and roll back. Its
handlers now produce `Script Code`. [TypeScriptIR.lean](TypeScriptIR.lean)
renders those trees as TypeScript. For example, Tiny Pulse collects every
listener failure so that later listeners still get a turn.

```lean
import RuntimeIR
open Plankton.RuntimeIR

def notify := Code.loop (.each "update" "this.listeners")
  (.handle (invoke "update()") (.append "errors" "error"))
```

The same nodes describe maps, weak maps, sets, buffers, ordered traversal,
reverse key traversal, conditional execution, exception handlers and cleanup.
The renderer distinguishes waiting for a release from returning its awaited
result. On rollback, Preact waits before running the final phase transition.

`block_suspends` proves that a block contains an explicit wait exactly when
one of its statements does. Lean checks the snapshot configuration and Tiny
Pulse commit for absence of explicit waits, and the Preact success and
rollback paths for their presence. This is a structural check, including
unreachable branches. Native expressions are opaque strings. The analysis
cannot detect a promise hidden inside a host call or prove the renderer correct.

Run `node tiny/measure.cjs` here to measure the current sources.
Historical measurements below predate the repository split.

| Handwritten Lean, including templates | Before IR | With IR |
| --- | ---: | ---: |
| IR and TypeScript renderer | 0 | 106 |
| Shared runtime compiler | 191 | 178 |
| [Policy module](GeneratePolicy.lean) used by Preact and Snapshots | 29 | 29 |
| Preact [planner](GeneratePlanner.lean) and [lifecycle](GenerateLifecycle.lean) | 192 | 183 |
| Snapshots | 38 | 42 |
| Tiny Pulse emitter at each revision | 145 | 139 |
| **Total** | **595** | **677** |

The count includes comments and blank lines and excludes the reference
models, application emitter, adapters, generated outputs and fixtures.
The original Tiny Pulse emitter was 207 lines before the shared traversal
work. Moving control flow into the IR adds 82 lines overall in this step.

The measurement counts literal occurrences of `if (`, `for (`, `.forEach(`
and `try {` in quoted text, allowing whitespace. These fell from 59 to 6,
all six in the renderer. Non-whitespace characters in string literals fell
from 10,103 to 8,860 (12.3%). That broader proxy includes diagnostics,
identifiers and interpolation markers. Native type declarations, module
boundaries, class definitions and host expressions still account for
substantial quoted text.

### Tiny Pulse from scratch

The complete [platform definition](TinyPulse.lean) fits in a Lean record.
The name is the only text a platform author supplies.

```lean
import Profiles
open Plankton

def tinyPulseSpec : Profile where
  name := "Tiny Pulse"
  storage := .resources .live
  ownership := .resident
  schedule := .refresh .quiet .failFast
```

[The storage model](Synchronous.lean) derives the owner mounting steps. [The backend](TypeScriptSync.lean) accepts any
such record through `TypeScript.generatePlatform`. It returns the source of both
`platform.ts` and `runtime.generated.ts`. Use `TypeScript.runtime tinyPulseSpec`
for the same profile when compiling an application. The [workspace](tiny/generated.ts)
uses the ordinary TypeScript emitter. The [host](tiny/host.ts) still supplies
application-specific constructors and callbacks.

| Lean choice | Tiny Pulse | Alternative |
| --- | --- | --- |
| Exports | `.live` reads the current export when a consumer mounts | `.captured` retains the initial export by reference |
| Removal | `.quiet` retires removed watchers before notification | `.republish` notifies them once before retirement |
| Explicit refresh | `.failFast` propagates the first exception | `.collect` attempts all listeners and throws an aggregate error |

[The alternate profile](conformance/Variants.lean) flips all three settings.
[One test](conformance/sync.ts) runs against both generated modules. It also
checks that a throwing export getter disposes the new owner exactly once and
keeps the previous graph visible. Lean proves that both mounting sequences
register cleanup before capture or child construction (`stagedBeforeReads`)
and that their lowered IR contains no explicit waits (`mountSynchronous`).

The [adapter](tiny/platform.ts) and [runtime](tiny/runtime.generated.ts)
are now fully generated, including the 70 adapter lines previously written
by hand. That moves type declarations, generic inference and callback glue
into a reusable TypeScript backend. The same resource backend supports tracked reads and sampling.

| Handwritten source in the synchronous experiment | Before | At `4c47ece56f` |
| --- | ---: | ---: |
| Lean platform definition file | Inline in Platforms.lean | 13 |
| Synchronous model and proofs | 0 | 53 |
| TypeScript backend and generation command in Lean | 139 | 214 + 10 |
| TypeScript platform adapter | 70 | 0 |

At that revision the measurement counted 828 Lean lines across the runtime generators and
platform definition, up from 677. The old count excluded the inline platform
declaration and the 70 handwritten adapter lines. Quoted characters rose
from 8,860 to 10,538, including TypeScript templates now in the backend.
Neither count includes the host, application emitter, or test fixtures.

| Runtime decision | Lean source |
| --- | --- |
| Stable rank numbers and key selection | [Shared TypeScript lowering](TypeScriptRuntime.lean) of `priorityOrder` and `keep` |
| Missing, ready or conflicting service | `ServiceModel.resolve` from the platform declaration |
| Acquisition and disposal walks | [Planning](Planning.lean) visitor guards, item layouts and [lifetime precedence](Lifecycle.lean) |
| Replacement, release filters and cleanup | `replaceChildren`, `filterBy` and `cleanup` |
| Successful publication and failed construction | [Machine.compile](Instructions.lean) with managed instructions |
| Notify survivors after retirement | The platform's quiet removal policy and eager initial delivery |

The [generation command](GeneratePlatforms.lean) selects the profile and
output directory. The [conformance runner](tiny/check.ts) tests the emitted
implementation against the model laws.

Run `sh generate-typescript.sh` to regenerate and add `--check` to compare
against the committed files. Each registry owns its own instances.
Configuration builds a draft, retains reachable owners by identity and
discards new resources on construction failure. Once published, the registry
retires removed owners, updates surviving listeners and starts new watchers.
Errors from cleanup or callbacks are reported after publication.

The [demo](tiny/demo.ts) mutates an ordinary object and calls `graph.refresh()`.
Every active subscriber reads again, even if its inputs stayed the same.
This trades automatic dependency tracking for a synchronous host-controlled
update. Callbacks must avoid reentrant edits and return their cleanup
synchronously. This prototype covers the generated interface only. The
existing package has a wider API and more extensive planner tests.

Run `node tiny/measure.cjs` here. The [measurement](tiny/measure.cjs)
retains all runtime exports, checks the bundle inputs and rejects external
imports. With esbuild 0.27.7 targeting ES2022 and gzip level 9, the runtime
and adapter occupy 312 lines (8,751 source bytes), 2,942 bytes minified or
1,337 bytes gzipped. Adding the generated workspace and host brings the
bundle to 3,668 bytes minified or 1,644 bytes gzipped. Both exclude the
demo, tests and build tools.

### What Lean proves

The [eleven current platforms](Platforms.lean) share eight capabilities.
Subscription with cleanup and sharing across scopes vary. For **any**
program, Lean proves the following equivalence.

```lean
import Platforms
open Plankton

example (p : Program) :
    Portable p ↔ (¬ ∃ e ∈ p, e.2.hasSubscription = true) ∧ sharedOwners p = [] :=
  portable_syntax p
```

The theorem derives this result from the syntax and the declared guarantees.
It says nothing about name resolution or host implementations. Two more
general results hold for arbitrary profiles. A stronger platform preserves
support (`Supports.upgrade`), and a platform supports concatenated fragments
exactly when it supports both separately (`supports_append`). The combined
graph must still pass name and dependency checks.

| Workspace | Preact Signals | TypeScript Snapshots | Rust Signals | Elm Snapshots | Tiny Pulse | Tracked | Sampled | All four scoped platforms |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Original `∿ paint(panels)` | Links | Links | Links | Links | Links | Links | Links | Links |
| Stronger `∿! paint(panels)` | Links | Rejected | Links | Rejected | Links | Links | Rejected | Links |
| Scoped workspace fixture | Rejected | Rejected | Rejected | Rejected | Rejected | Rejected | Rejected | Links |

Try `lake env lean --run Main.lean elm --subscription`. The linker reports
`editor needs subscriptions with cleanup` before emission. No target language
is singled out by the check.

### The application adapter

An [adapter](WorkspaceHosts.lean) describes the two-way contract between a
particular application and its driver. The resident subscribing drivers and Rust share one declaration.
The scoped drivers also require the paper owner for immutable updates.
Sampled resources also require the editor watcher. The Elm driver also looks up the outline owner and calls the
editor watcher directly. The TypeScript snapshot driver requests the paper
owner for immutable updates and samples the editor watcher.

```lean
import Link
open Plankton
open scoped Plankton.Syntax

def adapter : Adapter := adapter% {
  requires [≡ app, ≡ quiet, ≡ loud, ⊔ sidebar, ★ editing : Document]
  offers [
    acquire openDoc() → Document,
    acquire attach(Document) → View,
    source page(View) → Panel,
    source headings(View) → Panel,
    source help() → Panel,
    observe paint(View, List<Panel>)
  ]
}
```

Read `requires` from the driver's perspective. It mounts `app`, swaps
`quiet` and `loud` in `sidebar`, and edits through `editing`. Changing the Slot
to a group breaks this contract even on a platform with every capability.

In `offers`, a custom `combine` consumes a sequence of the named element type.
An `acquire` lists captured exports in order. A `lease connect(Document)`
accepts one exported document and returns cleanup. A `source` takes either its owner
or no arguments. An `observe` takes the owner followed by live inputs. Use
`List<Panel>` and `Option<Panel>` for collection and selection results, or
`Resolution<Storage>` for an observed Service with capability `Storage`.

[Linking](Link.lean) checks both the platform and the adapter. The resulting
value carries proofs for that particular backend and graph.

```lean
import WorkspaceHosts
import Rust
open Plankton

def compileRust (graph : Checked) : Except String String := do
  let linked ← link graph rustBackend Workspace.adapter
  return Rust.generate linked
```

Lean checks that each inferred operation resolves to a unique signature and
each required export has the requested kind and type where applicable.
Declaring a Service does not imply a mounted provider. The workspace proofs
use `decide +kernel` to check both watcher modes on each backend.

### From platform claims to executable laws

The ten capabilities come from five families of models. Facets carry
ordering and key selection. The registry carries ownership, dependencies,
replacement and observation. Services, subscriptions and cross-scope sharing
each have their own model. See the [platform declarations](Platforms.lean) and the
[capabilities derived from each model](Platform.lean).

```lean
import Platform
open Plankton

def signals := platform% "Example" using .managed [
  .facets Laws.snapshot,
  .services Laws.cardinality,
  .registry Laws.atomic,
  .subscription (Laws.managed .eager .republish)
]
```

Lean checks the reference models. The foreign implementation's correspondence
to a model is still a claim. The generated tests check that claim on finite
examples. Changing a policy changes the expected callbacks and leaves the
native driver untouched.

#### Facet laws

For any payload type, the specification orders contributions in five
priority buckets, preserving declaration order within a bucket. It then
takes the first occurrence of each key and every unkeyed contribution.
A model must read an empty list before publication and the effective values
of the latest publication afterward.

* `uniqueKeys`, `firstWins` and `unkeyedSurvive` establish the selection rules.
* `lastPublication` proves that a previous publication cannot affect the
  result of any pure combiner after a replacement.

The [generator](Conformance.lean) enumerates lists of length zero through
three over five ranks and three key choices (absent, a, b). Three additional
cases exercise duplicate unkeyed values, all ranks in reverse order and a
final reset. Each runner publishes 3,619 configurations on one registry.
The identity combiner exposes the entire sequence to the test.

#### Service and registry laws

[RegistryLaws.lean](RegistryLaws.lean) starts with **effective** providers
and **planned** resource occurrences. Each occurrence names its owner and
the transitive dependencies it captures. A group concatenates occurrences
without allocating its own resource. Registry identity is a key paired with
the revision at which the resource was acquired.

| Capability | Law checked in Lean |
| --- | --- |
| Service | No providers means missing. One is ready. Two or more conflict, even if their values are equal. |
| Precedence | Filtering the ordered list for any one rank gives the original subsequence in traversal order. |
| Binding keys | Selection keeps the first contribution per key after ordering and preserves unkeyed occurrences. |
| Owners | A reachable key appears once in the acquisition plan. Its birth revision survives while reachable. A gap requires a fresh identity given a valid starting revision. |
| Dependencies | A surviving consumer pins the captured identity even if every other occurrence disappears. |
| Replacement | Changing children preserves the owner and its captures. The next published graph excludes exactly the keys no longer reachable. |
| Observation | Projections from one completed transition see the same snapshot. Failed acquisition preserves the complete previous snapshot. |

The registry specification models the result of planning. It assumes cycle
rejection, consistent definitions per key and correct dependency closure.
The separate [cleanup proof](CleanupOrder.lean) covers release scheduling
in the model. Native planner correctness, transient callbacks during
publication and reversal of arbitrary side effects remain outside it.

The [generator](Conformance.lean) runs every three-action history over seven
actions. Each starts with an empty slot. Actions install zero, one or both
consumers in either order, repeat the same consumer, or try to install a
consumer followed by a failing factory. The 343 histories give 1,372 steps
including resets. The two consumers share one resource and each contributes
a view and a service provider. Repeating a consumer mounts it once. Mounting
both yields a conflict. A rejected replacement must leave the previous
resolution, ordered views and resource birth revisions readable.

The original five drivers compare these postconditions with the Lean fixtures.
Preact and Rust also count live resources through disposal. Elm checks
the slot instance ID and resource reachability, using the previous immutable
registry when replacement fails.

#### Subscription laws

The step law models one owner, one source, and distinct synchronous writes.
It distinguishes mounting alongside a fresh binding from attaching to an
already published binding. Removal leaves the source reachable so a leaked
callback can still be observed.

| Event | Preact Signals | Rust Signals | Tiny Pulse |
| --- | --- | --- | --- |
| Mount with fresh binding | Initial value | Initial value | Initial value |
| Attach to unchanged binding | Current value | Wait for invalidation | Current value |
| Active write | New value | New value | New value on refresh |
| Remove active owner, retain binding | Current value, then cleanup | Cleanup | Cleanup |
| Write while absent | Silent | Silent | Silent |

These observations concern a Facet returning a fresh list of values. They
do not predict notification counts for every possible combiner or batch.

* `SubscriptionModel.balance` proves that after any finite history, successful
  starts plus any initially active owner equal cleanups plus any remaining
  active owner. `cleanupOnce` checks a repeated removal.
* `silentWhileRemoved` proves silence for any number of writes after removal.
* `agree` proves equal outputs for models with matching policies and initial
  values. `differentAttach` and `differentRemoval` exhibit counterexamples
  when policies differ.

The generator enumerates 324 five-event histories, allowing mount and attach
only while absent. Every history ends with two extra probes, removal and a
write. [Tiny Pulse](tiny/check.ts) checks the ordered callbacks on each step.
The [TypeScript](conformance/run.ts) and [Rust](conformance/run.rs)
drivers check the ordered callback list after every event and reject reads
during acquisition. Positive integers represent values and zero represents
cleanup. The [Elm driver](conformance/CheckLaws.elm) checks the sampled
state of a mounted owner, treating mount and attach alike. It never installs
a subscription. A separate negative test checks that the Elm backend rejects
the stronger requirement.

Run `sh check-platforms.sh` to build, generate and replay all cases. The Rust
test binary uses a [separate manifest](conformance/Cargo.toml) and the
extracted Rust package in `.lake/rust`. For just the fixtures, run
`lake build` and `lake env lean --run GenerateCases.lean`. Inspect
`.lake/TypeScript.json`, `.lake/TypeScriptSnapshots.json`, `.lake/Tiny.json`, `.lake/Rust.json` and `.lake/Elm.json`.

The [comparison](conformance/compare.cjs) checks identical Facet expectations
and state projections. For Preact and Rust, 292 of 324 histories produce
different callback sequences. Both signal platforms satisfy the modeled
cleanup requirement. An application that needs immediate delivery on attach
or silence during removal must account for those differences.

### Generating the Rust and Elm runtimes

Run `npm run generate` from the repository root to refresh the
[Rust](../libraries/rust) and [Elm](../libraries/elm) libraries using
[GenerateNative.lean](GenerateNative.lean) and the ordered interpreter emitter.
For integration tests, `sh generate-native.sh` from this directory stages
both libraries and test clients in disposable copies under `.lake`.

| Rule | Rust output under `libraries/rust/src` | Elm output under `libraries/elm` |
| --- | --- | --- |
| Priority, first key wins, service cardinality | `policy.rs` | `src/Plankton/Policy.elm` with ranks emitted by Elm.lean |
| Skip, cycle or expand | `visit.rs` | `src/Plankton.elm` visitor |
| Construction, retention, child replacement | `lifecycle.rs` | `src/Plankton.elm` acquisition and replacement |
| Publication and rollback | `lifecycle.rs` computes the key differences and schedules hooks | `src/Plankton.elm` returns a complete registry or an error |

The runtime models specify decisions. The emitter supplies language-specific
traversal, pattern matching and data access. Rust keeps its typed constructors,
reference counts, active paths, disposal graph traversal, notification queue
and cancellation-safe pending future. Elm keeps its instance ID allocator,
immutable dictionaries, constructor calls and state lookup. Elm has no external
resource hooks to release. The generator checks that the schedule projects to
one snapshot publication on success and none on failure.

Rust treats a dependency on an active key as a cycle even if the reference
uses a distinct factory object. Only a non-active losing definition counts
as shadowed in that adapter. Elm identifies definitions by string key and
walks dependencies and dynamic children in one traversal. TypeScript's
separate dry-run planner has a different preselection boundary.

The [128 lifetime fixtures](GenerateLifetimes.lean) exercise identical changes
to a slot on the original five platforms. Preact observes the paired facets during
publication. Tiny Pulse updates retained listeners after retirement and
before startup. Rust delivers a change after settlement and skips an unchanged
sequence of bindings. Both snapshot platforms check the visible sequence and surviving instance
IDs in the returned snapshot. The tests check each platform's delivery
contract independently. The Lean proofs cover the reference models, with
native lowering, callback delivery and effect execution tested separately.

### Runtime behavior

| Plankton operation | Preact | TypeScript Snapshots | Rust | Elm | Tiny Pulse |
| --- | --- | --- | --- | --- | --- |
| Capture paper | Inject exports | Capture an owner handle | Share an `Rc` | Capture an instance ID and read current state | Inject exports |
| Contribute a page | Track signal reads | Read a retained snapshot | Source adapter registers `depending_on` | Project from the current registry | Read on demand |
| Select sidebar panel | Generated priority and key decisions | Same generated rules as Preact | Generated priority and key decisions | Sort by rank and position, then keep the first source per key | Stable rank sort and first key wins |
| Resolve editing | Service facade | Resolve values in this version | Service handle | Resolve provider IDs to missing, ready or conflict | Count providers |
| Paint | Start a reactive effect | Sample any retained version | Subscribe and drop the guard on cleanup | Sample a mounted watcher after each publication | Subscribe eagerly and refresh explicitly |

The strongest common reading of `∿` demonstrated here is that painting sees
published inputs and stops when its owner disappears. Elm has no subscription
lifecycle in this registry. Sampling after every update can repaint unchanged
values. It does not implement exactly-once startup, cancellation or disposal
for effects such as opening a socket.

The prototype uses declaration identity, fixed initial children and
whole-export service providers. Reconfiguration, native operation names and
host state representations remain platform responsibilities. Elm uses a
shared state union and instance IDs, so it checks fewer type relationships
than Rust. Its registry also visits each binding occurrence independently
when a group appears twice. The example exercises a shared Factory and
keyed precedence, not general equivalence of the five registries.
