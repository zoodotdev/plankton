import SharedOwnership

namespace Plankton.OwnershipEquivalence
open SharedOwnership VersionScope

/-- Each active root supplies its identity and the factory identities in
its dependency closure. The planner has already resolved keys and cycles.
A publication includes all live roots, including any retained versions. -/
abbrev Publication := List (Nat × List Nat)

def reachable (token : Nat) (graph : Publication) : Bool :=
  graph.any fun root => root.2.contains token

def demand (token : Nat) : Publication → Holders
  | [] => []
  | (id, deps) :: rest =>
    if deps.contains token then id :: demand token rest else demand token rest

theorem demand_correct (token : Nat) (graph : Publication) :
    occupied (demand token graph) = reachable token graph := by
  induction graph with
  | nil => rfl
  | cons root rest ih =>
    rcases root with ⟨id,deps⟩
    by_cases h : token ∈ deps <;> simp [demand, reachable, occupied, h] at * <;> assumption

/-- Retain surviving holders and join new ones. No hooks run inside a batch. -/
def reconcile (old wanted : Holders) : Holders :=
  let retained := old.filter wanted.contains
  let added := wanted.filter fun i => !old.contains i
  added.foldl (fun hs i => move hs ⟨i,true⟩) retained

private theorem joined (added initial : Holders) (i : Nat) :
    i ∈ added.foldl (fun hs j => move hs ⟨j,true⟩) initial ↔
      i ∈ added ∨ i ∈ initial := by
  induction added generalizing initial with
  | nil => simp
  | cons j rest ih =>
    rw [List.foldl_cons, ih, membership, List.mem_cons]
    simp only
    grind

theorem reconcile_correct (old wanted : Holders) (i : Nat) :
    i ∈ reconcile old wanted ↔ i ∈ wanted := by
  rw [reconcile, joined]
  by_cases h : i ∈ old <;> simp [h]

theorem occupancy_correct (old wanted : Holders) :
    occupied (reconcile old wanted) = occupied wanted := by
  have h : reconcile old wanted = [] ↔ wanted = [] := by
    simp only [List.eq_nil_iff_forall_not_mem, reconcile_correct]
  unfold occupied
  congr 1
  apply Bool.eq_iff_iff.mpr
  simp [List.isEmpty_iff, h]

def pooled (token : Nat) (hs : Holders) : List Publication → List Action
  | [] => []
  | graph :: rest =>
    let next := reconcile hs (demand token graph)
    transition (occupied hs) (occupied next) :: pooled token next rest

/-- The two strategies agree at every publication, for any starting pool.
This includes retention, absence, handoffs and reacquisition. -/
theorem trace_equivalence (token : Nat) (history : List Publication) (hs : Holders) :
    pooled token hs history = trace (occupied hs) (history.map (reachable token)) := by
  induction history generalizing hs with
  | nil => rfl
  | cons graph rest ih =>
    simp only [pooled, List.map_cons, trace, ih, occupancy_correct, demand_correct]

/-- A platform may instead count references. Repeated demands change the
count, but only crossing zero is observable at publication. -/
def counted (token : Nat) (graph : Publication) : Bool :=
  decide (0 < graph.countP (fun root => root.2.contains token))

theorem counted_correct (token : Nat) (graph : Publication) :
    counted token graph = reachable token graph := by
  induction graph with
  | nil => rfl
  | cons root rest ih =>
    unfold counted reachable at *
    rw [List.countP_cons, List.any_cons]
    cases h : root.2.contains token <;> simp [ih]

theorem counted_equivalence (token : Nat) (history : List Publication) (hs : Holders) :
    trace (occupied hs) (history.map (counted token)) = pooled token hs history := by
  rw [trace_equivalence, show counted token = reachable token from funext (counted_correct token)]

-- A handoff is observable if cleanup is run between the two edits.
example : actions [1] [⟨1,false⟩,⟨2,true⟩] = [.stop,.start] := rfl
example : pooled 0 [1] [[(2,[0])]] = [.keep] := rfl

-- The same feed is reached by the courtyard, both boards, then the courtyard again.
example : pooled 0 [] [[(1,[0])], [(1,[0]),(2,[0])], [(1,[0])], []] =
    [.start,.keep,.keep,.stop] := rfl

end Plankton.OwnershipEquivalence
