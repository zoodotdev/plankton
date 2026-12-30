# Ordered contributions, ownership and incremental reconciliation

A focused review of prior work against Plankton revision `adcfd39`, 30 December 2026.

**The broad combination already exists.** [OSGi Declarative Services, §112](https://docs.osgi.org/specification/osgi.cmpn/8.1.0/service.component.html) specifies ranked service selection, component lifetimes and dynamic rebinding together. Several research systems prove stronger results than Plankton on particular parts of this problem.

**The narrower question remains open.** No source examined here establishes the same correspondence between a globally ordered registry, independent facet sequences plus resource demands, and an incremental interpreter, observing both hidden bindings and resource generations across edits. The closest mathematical precedent for discarding global order is classical trace theory. The interesting design choice is which observations and edits the registry promises to preserve.

**Follow-up.** The [unified replacement theorem](../language/README.md#unified-replacement-theorem)
now connects the models for a fixed replacement site with explicit resource
captures. The review below describes the earlier revision. Native effect
traces and partial construction failures remain outside the new theorem.

## A test for a close precedent

Consider two editor extensions. Both contribute an Escape handler with the same selection key. They have distinct occurrence handles. The drawing tool has higher priority than the default handler. Both roots demand the same input connection.

| Publication | Effective Escape handler | Lookup by default handle | Connection birth |
| --- | --- | --- | --- |
| 1. Mount both | Drawing tool | Default | 1 |
| 2. Withdraw drawing tool | Default | Default | 1 |
| 3. Replace the default with a new tool demanding the connection in one batch | New tool | Absent | 1 |
| Attempt to publish a duplicate occurrence handle | New tool | Absent | 1 |
| 4. Remove the last root | None | Absent | Absent |
| 5. Restore the default | Default | Default | 5 |

This is a worked example of the [post-planning model](../language/Local.lean). The failed attempt leaves revision 3 intact. Splitting the handoff in row 3 into two publications with an empty interval would give the connection a new birth. The final selected handler could look identical. A test that observes only the selected handler would miss that difference.

Three questions distinguish close matches from systems that use similar vocabulary.

1. **Order.** Does the system define how simultaneous contributions compete, including what a withdrawal reveals? A topological order for starting components answers a different question.
2. **Ownership.** Can independent roots keep one resource generation alive across an atomic handoff? A stable lookup name alone gives no such guarantee.
3. **Reconciliation.** Does a result equate an updated representation with a reference execution for arbitrary permitted histories? Which observations does the equality include? Eventual convergence and safe intermediate states are useful, distinct guarantees.

For an exact match, a result or composable set of results must connect all three for the same changes. Equivalent terminology or a different representation would qualify. A reference replay can carry history. Rebuilding from the final configuration alone cannot recover a birth revision.

## What Lean actually connects

| Result | Scope and assumptions |
| --- | --- |
| [Local.replay_exact](../language/LocalEquivalence.lean#L237) | Starting empty, translate each global edit using the prior global state. Local replay preserves revision, lookup by occurrence handle, each facet’s effective list and resource births. Arbitrary finite logs include failed batches. |
| [Local.simulate_exact](../language/LocalEquivalence.lean#L299) | Each local history has a global witness of equal length with the same final observation. The witness need not reconstruct the original interleaving. |
| [Equivalent.future](../language/LocalEquivalence.lean#L347) | Equal revisions, births, owner multisets and all ordered buckets suffice for equal observations after every common local continuation. This is a sufficient relation. Minimality remains open. |
| [Local.incremental_exact](../language/LocalEquivalence.lean#L354) and [Incremental.replay_exact](../language/Incremental.lean#L278) | Local replay agrees with the existing incremental interpreter, including its cached facet reads. That interpreter still keeps the global sequence for handle lookup. The theorem supplies no runtime bound for a local implementation. |

The planner has already expanded transitive resource demands. [Graph](../language/Local.lean#L14) quotients lists of root demands by permutation, retaining multiplicity. A patch can replace that whole graph alongside facet edits. The model takes the two as inputs. **It does not infer the intended owners from the winning contributions.** A hidden contribution and a live resource can coexist. This is where the relationship between ordering and lifetime is weaker than the phrase “ownership graph” might suggest.

Three adjacent proofs help locate the remaining gap.

- [Ownership equivalence](../language/OwnershipEquivalence.lean#L65) compares per-token occupancy histories from reachability, holder reconciliation and nonzero counts over resolved publications. Counting roots presupposes resolved demands. The result does not justify reference counting arbitrary cyclic graphs.
- [Settlement and unwind](../language/CleanupOrder.lean#L193) protect dependencies during commit and rollback. Given the ordering and closure hypotheses, a dependency of a retiring resource either survives or occurs later in the cleanup queue. The replay observation above omits disposer calls and their effects.
- [Checkpoint reuse](../language/Checkpoint.lean#L341) relates guarded reuse to rebuilding in a query model. Agreement on answers actually consulted, including winners and prior visits, protects the replayed computation. External reads outside that model require separate justification.

These results concern separate models. They leave room for a proof connecting a single native edit through planning, publication and actual cleanup. Native conformance tests supply finite evidence.

## Closest operational precedents

| Source and evidence | What overlaps | What remains to establish for the example |
| --- | --- | --- |
| [OSGi Declarative Services, §112, especially Table 112.1](https://docs.osgi.org/specification/osgi.cmpn/8.1.0/service.component.html) · specification | Service ranking, reference cardinality, activation, deactivation and dynamic changes. A greedy unary reference can switch to a better service. A reluctant one can keep its binding. | Fix the policy first. Then relate rebinding to ordered keyed lists, hidden handles and generation continuity across a whole batch. The specification does not supply that replay proof. |
| [CodeMirror configuration](https://github.com/codemirror/website/blob/main/site/examples/config/index.md) · API documentation | Nested extensions flatten into precedence buckets, facets receive ordered inputs and compartments support local replacement. This is the closest match for the contribution API. | Explain the lifetime of an independently shared connection when a compartment is replaced. Facet order alone cannot decide it. |
| [ZIO layer memoization](https://zio.dev/reference/di/dependency-memoization/) · API documentation | A dependency shared by multiple branches can be built once within a provision graph. Fresh layers opt out. | Extend the sharing claim to consecutive graph versions and explain what counts as a continuous handoff. |
| [Abstract Delta Modeling](https://ir.cwi.nl/pub/16892) · formal algebra | Ordering and conflict resolution among changes in software product lines. | Distinguish ordering the operations that construct a product from retaining competing occurrences that can reappear after withdrawal. |

## Closest formal precedents

### Forgetting global order

[Cori and Perrin’s partial commutations](https://www.numdam.org/item/ITA_1985__19_1_21_0/) and the [Lean trace library](https://www.cslib.io/cslib-frontier/CslibFrontier/Computability/Languages/Trace/Basic.html) give the strongest reason to narrow any originality claim. See `Trace.ofList_eq_iff_filter_pair` and `Trace.injective_cliqueCoverFilter` in the latter.

Treat each contribution occurrence as a letter tagged with its facet. Allow adjacent letters from different facets to commute. Every swap preserves the subsequence for each facet. Conversely, choose a common order for the finitely many facets and stably group both words by adjacent independent swaps. If all facet subsequences agree, the grouped words coincide. This derives the static contribution projection directly from a familiar construction. It is an argument about the representation, separate from the Lean development in this repository.

There is a simple test for an edit on this representation. Every global representative of the same local state must yield the same projected result. With A and B on different facets, both AB and BA project to the same buckets. Deleting global position zero leaves B in one case and A in the other. Thus global positional deletion cannot be implemented from those buckets alone. Plankton proves [both loss of order and the deletion counterexample](../language/LocalEquivalence.lean#L392). Translating a global command while its source is still available avoids this ambiguity.

[Incremental Relational Lenses](https://arxiv.org/abs/1807.01948) studies propagating changes to views back to a source. It suggests asking what extra state a reverse translation may use. Plankton’s existential simulation allows any suitable representative. [Firsov and Jeltsch](https://firsov.ee/incremental/) study incremental computation on sequences, relevant to maintaining each bucket once the command has a local meaning.

### Reconfiguration, failure and lifetime

[Boyer, Gruber and Pous](https://perso.ens-lyon.fr/damien.pous/rrca/) provide the closest mechanized lifecycle comparison. Their Coq development proves consistency of component reconfiguration and supports rollback or roll-forward even when recovery itself encounters failures. This goes further than Plankton’s cleanup queue theorem on failures. Their ordering problem concerns legal intermediate configurations during reconfiguration. The Escape example also needs a rule for which simultaneously mounted contribution wins.

[Concerto](https://simon-robillard.net/content/chardet2020concerto.pdf) formalizes concurrent component reconfiguration under dependency constraints. [Concerto-D](https://arxiv.org/abs/2412.08233) explores decentralized execution with a Maude model. These are relevant if independent parts of a publication start executing concurrently. A sequential observation at a publication boundary hides intermediate scheduling decisions.

[A Semantics for the Essence of React](https://drops.dagstuhl.de/entities/document/10.4230/LIPIcs.ECOOP.2020.12) treats reconciliation and lifecycle behavior in a component tree. For the example, the critical extra case is a connection with owners in two branches whose lifetime can outlast either branch. [Anvil](https://www.usenix.org/conference/osdi24/presentation/sun-xudong) verifies eventual stable reconciliation for Kubernetes controllers. An eventually correct final state still permits a transient loss of the connection that the birth observation detects.

### Reuse and from-scratch consistency

[A Consistent Semantics of Self-Adjusting Computation](https://arxiv.org/abs/1106.0478) gives a mechanized account of change propagation and memoization with mutation. [Incremental Computation with Names](https://arxiv.org/abs/1503.07792) connects named reuse in a demand graph with from-scratch consistency. [Self-Adjusting Stack Machines](https://arxiv.org/abs/1108.3265) treats imperative execution. These works establish the general proof pattern of comparing incremental execution with fresh evaluation. Applying it here requires specifying whether a new connection with the same value is distinguishable from the old one.

[Hammer and Acar](https://matthewhammer.org/ismm08/) explicitly study memory reclamation in self-adjusting computation. Reclaiming unreachable computation storage and calling an external disposer while its dependencies are still usable require different observations. A model that equates outputs while abstracting from allocations may deliberately identify executions that Plankton distinguishes.

[Build Systems à la Carte](https://simon.peytonjones.org/assets/pdfs/build-systems-jfp.pdf) describes verifying traces of previous dependency reads. [Forward Build Systems, Formally](https://ndmitchell.com/downloads/paper-forward_build_systems_formally-17_jan_2022.pdf) studies correctness against sequential execution with dynamic dependencies. These give close precedents for the checkpoint guard. A build-style account would have to include selection answers, failed lookups and lifetime observations among the dependencies or results to cover the full example.

## What would strengthen or falsify the claim?

A useful next theorem would start from a single edit to unexpanded roots. Run a full planner and a guarded incremental planner. At every prefix compare effective lists, all bindings and resource generations. Require every disposal to respect dependency order and every aborted draft to preserve the prior publication. Allow different cleanup orders for independent resources. This would connect the existing models while avoiding an unnecessary total order on effects.

A prior theorem that implies those observations under an explicit encoding would supersede the narrow claim, even if it never mentions plugins. A good first test is encoding the five publications above in a ranked component calculus and checking whether the handoff is atomic and whether hidden bindings remain observable. See also [retained children](questions/002-branch-acquisition.md) and [withdrawing dependent plugins](questions/003-plugin-publication.md).

## Review method and limits

The [search log](related-work-search.md) records 46 general web queries and three arXiv full-text queries. Searches covered extension systems, component deployment, reactive systems, self-adjusting computation, build systems, ordered views, trace theory and reconciliation. Titles and summaries guided follow-up to papers, specifications, proof documentation and official examples. Multiple versions of a work were treated as one line of evidence. The comparison retains sources that clarify a semantic rule, proof obligation or counterexample. Product similarities without a described mechanism were excluded.

This is a structured narrative review. Coverage depends on indexing, terminology and available text. There was no exhaustive citation traversal, independent second screening or rerun of external proof artifacts. Documentation establishes intended behavior only. An empty spot in the comparison means the corresponding guarantee was not established by the cited evidence. It cannot establish priority.
