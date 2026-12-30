import Lifecycle

namespace Plankton.CleanupOrder
open Planning Lifecycle

/-- Edges point from a consumer to the instance it captured. Identity
denotes one lifetime. A changed capture requires a fresh identity. -/
abbrev Edges := List (Nat × Nat)

inductive Needs (deps : Edges) : Nat → Nat → Prop where
  | direct {a b} : (a,b) ∈ deps → Needs deps a b
  | chain {a b c} : Needs deps a b → Needs deps b c → Needs deps a c

/-- The release planner supplies one occurrence of each instance and a
witness before each dependency. The full graph can include child edges. -/
structure Ordered (deps : Edges) (order : List Nat) : Prop where
  unique : order.Nodup
  prior : ∀ a b, (a,b) ∈ deps → b ∈ order →
    ∃ left right, order = left ++ b :: right ∧ a ∈ left

theorem fromPlanner {deps all : Edges} (included : deps ⊆ all)
    {fuel roots done} (ok : walk (releaseGraph all) fuel roots [] [] = .ok done) :
    Ordered deps (executable (releaseGraph all) done) := by
  constructor
  · simpa [releaseGraph] using (planned ok).unique
  · exact fun a b e => releaseBefore all a b (included e) ok

/-- The prefix ends immediately after some instance's cleanup. This same
invariant applies while the next instance is stopping or awaiting disposal. -/
def Safe (deps : Edges) (queue : List Nat) : Prop :=
  ∀ pre post, queue = pre ++ post →
    ∀ a b, Needs deps a b → b ∈ pre → a ∈ pre

private theorem directPrefix {deps order} (h : Ordered deps order)
    {pre post} (cut : order = pre ++ post) {a b} (edge : (a,b) ∈ deps)
    (released : b ∈ pre) : a ∈ pre := by
  obtain ⟨l,r,eq,mem⟩ := h.prior a b edge (by simp [cut,released])
  rcases List.append_eq_append_iff.mp (eq.symm.trans cut) with
    ⟨extra,hpre,_⟩ | ⟨extra,_,hpost⟩
  · simp [hpre, mem]
  · have disjoint := (List.nodup_append.mp (cut ▸ h.unique)).2.2
    exact False.elim (disjoint b released b (by simp [hpost]) rfl)

theorem Ordered.safe {deps order} (h : Ordered deps order) : Safe deps order := by
  intro pre post cut a b path
  induction path with
  | direct e => exact directPrefix h cut e
  | chain _ _ ab bc => exact fun m => ab (bc m)

/-- Retained consumers must keep their captured dependencies. This is a
condition on constructor edges, not on replaceable child lists. -/
def Closed (deps : Edges) (kept : List Nat) : Prop :=
  ∀ a b, (a,b) ∈ deps → a ∈ kept → b ∈ kept

theorem Closed.path {deps kept} (h : Closed deps kept) {a b}
    (p : Needs deps a b) : a ∈ kept → b ∈ kept := by
  induction p with
  | direct e => exact h _ _ e
  | chain _ _ ab bc => exact fun m => bc (ab m)

private theorem liftCut (p : Nat → Bool) (xs pre post : List Nat)
    (cut : xs.filter p = pre ++ post) :
    ∃ l r, xs = l ++ r ∧ l.filter p = pre := by
  induction xs generalizing pre with
  | nil =>
    simp at cut
    exact ⟨[],[],rfl,cut.1.symm⟩
  | cons x xs ih =>
    cases pre with
    | nil => exact ⟨[],x :: xs,rfl,rfl⟩
    | cons y ys =>
      cases hx : p x with
      | false =>
        simp [hx] at cut
        obtain ⟨l,r,eq,h⟩ := ih (y :: ys) cut
        exact ⟨x :: l,r,by simp [eq],by simp [hx,h]⟩
      | true =>
        simp [hx] at cut
        obtain ⟨l,r,eq,h⟩ := ih _ cut.2
        exact ⟨x :: l,r,by simp [eq],by simp [hx,h,← cut.1]⟩

def retiring (order kept : List Nat) := order.filter (fun k => !kept.contains k)

/-- A surviving consumer rules out retiring its dependency, even if every
other consumer is removed. Otherwise it must already have finished. -/
theorem filtered {deps order kept} (h : Safe deps order) (stable : Closed deps kept) :
    Safe deps (retiring order kept) := by
  intro pre post cut a b path released
  obtain ⟨l,r,eq,hpre⟩ := liftCut (fun k => !kept.contains k) order pre post cut
  rw [← hpre] at released ⊢
  simp at released ⊢
  exact ⟨h _ _ eq _ _ path released.1, fun ha => released.2 (stable.path path ha)⟩

/-- A prefix of successful constructions contains each dependency before
its consumer. Dynamic children can impose incompatible extra constraints.
Reversing the construction prefix still respects every capture. -/
structure Acquired (deps : Edges) (created : List Nat) : Prop where
  unique : created.Nodup
  ready : ∀ a b, (a,b) ∈ deps → a ∈ created →
    ∃ left right, created = left ++ a :: right ∧ b ∈ left

theorem Acquired.reverse {deps created} (h : Acquired deps created)
    (mounted : ∀ a b, (a,b) ∈ deps → a ∈ created) :
    Ordered deps created.reverse := by
  refine ⟨List.pairwise_reverse.mpr (List.Pairwise.imp (fun n => Ne.symm n) h.unique), ?_⟩
  intro a b edge _
  obtain ⟨l,r,e,mem⟩ := h.ready a b edge (mounted a b edge)
  obtain ⟨xs,ys,eq⟩ := List.mem_iff_append.mp mem
  refine ⟨r.reverse ++ a :: ys.reverse,xs.reverse,?_,by simp⟩
  simp [e,eq,List.reverse_append]

/-- Select the actual two release queues from the lifecycle schedule.
On success run the previous order minus retained instances. On failure run
only the provisional instances of the partially built draft. -/
def queue (success : Bool) (old draft : List Nat) :=
  if success then old.filter (fun k => applies true (draft.contains k) .retire)
  else draft.filter (fun k => applies (old.contains k) true .rollback)

theorem replacement {deps old draft} (h : Ordered deps old) (keep : Closed deps draft) :
    Safe deps (queue true old draft) := by
  simpa [queue, retiring, applies] using filtered h.safe keep

theorem rollback {deps old draft} (h : Ordered deps draft) (keep : Closed deps old) :
    Safe deps (queue false old draft) := by
  simpa [queue, retiring, applies] using filtered h.safe keep

theorem rollbackConflict {deps old created} (h : Acquired deps created)
    (mounted : ∀ a b, (a,b) ∈ deps → a ∈ created) (keep : Closed deps old) :
    Safe deps (queue false old created.reverse) :=
  rollback (h.reverse mounted) keep

theorem Ordered.transitive {deps order a b} (h : Ordered deps order)
    (path : Needs deps a b) (live : b ∈ order) :
    ∃ left right, order = left ++ b :: right ∧ a ∈ left := by
  induction path with
  | direct e => exact h.prior _ _ e live
  | chain ab _ _ ih =>
    obtain ⟨l,r,eq,m⟩ := ih live
    exact ⟨l,r,eq,h.safe l _ eq _ _ ab m⟩

/-- During the consumer's stop AND disposal, even an indirect dependency
is still retained or appears strictly later in this very cleanup queue. -/
theorem outlives {deps order kept pre post a b}
    (h : Ordered deps order) (live : Closed deps order) (stable : Closed deps kept)
    (path : Needs deps a b) (cut : retiring order kept = pre ++ a :: post) :
    b ∉ pre ∧ (b ∈ kept ∨ b ∈ post) := by
  have nd : (retiring order kept).Nodup := List.Pairwise.filter _ h.unique
  rw [cut] at nd
  have separate := (List.nodup_append.mp nd).2.2
  have ha : a ∈ retiring order kept := by simp [cut]
  have hb := live.path path (List.mem_filter.mp ha).1
  have earlier : b ∉ pre := fun m =>
    separate a (filtered h.safe stable pre _ cut a b path m) a (by simp) rfl
  obtain ⟨l,r,eq,m⟩ := h.transitive path hb
  have ne : a ≠ b := (List.nodup_append.mp (eq ▸ h.unique)).2.2 a m b (by simp)
  refine ⟨earlier, ?_⟩
  by_cases absent : b ∈ kept
  · exact Or.inl absent
  right
  have member : b ∈ retiring order kept := by simp [retiring,hb,absent]
  simpa [cut,earlier,Ne.symm ne] using member

/-- Read acquisition in the other direction: the constructor walks from
consumer to dependency. Valid also covers a completed prefix of a failed
construction, restricted to its successfully returned instances. -/
theorem acquiredFromPlanner {deps : Edges} {done}
    (h : Valid (releaseGraph (deps.map Prod.swap)) done) :
    Acquired deps (executable (releaseGraph (deps.map Prod.swap)) done) := by
  constructor
  · simpa [releaseGraph] using h.unique
  intro a b edge live
  have child : b ∈ (releaseGraph (deps.map Prod.swap)).children a := by
    change b ∈ (((deps.map Prod.swap).filter (·.2 == a)).map Prod.fst)
    exact List.mem_map.mpr ⟨(b,a), List.mem_filter.mpr
      ⟨List.mem_map.mpr ⟨(a,b),edge,rfl⟩,by simp⟩, rfl⟩
  simpa [releaseGraph] using h.earlier a b live child rfl (fun _ _ => rfl)

theorem Acquired.closed {deps created} (h : Acquired deps created) :
    Closed deps created := by
  intro a b edge live
  obtain ⟨l,r,eq,mem⟩ := h.ready a b edge live
  simp [eq,mem]

/-- The surviving graph can change arbitrarily outside the retained
captures. In particular, slots are free to replace their children. -/
theorem retainedClosed {deps next kept} (valid : Closed next kept)
    (unchanged : ∀ a b, (a,b) ∈ deps → a ∈ kept → (a,b) ∈ next) :
    Closed deps kept :=
  fun a b e live => valid a b (unchanged a b e live) live

/-- The same outlives guarantee applies to the old graph on commit and
the successfully constructed portion of the draft on rollback. -/
theorem settlement (success : Bool) {old draft deps pre post a b}
    (ordered : Ordered deps (if success then old else draft))
    (live : Closed deps (if success then old else draft))
    (stable : Closed deps (if success then draft else old))
    (path : Needs deps a b) (cut : queue success old draft = pre ++ a :: post) :
    b ∉ pre ∧ (b ∈ (if success then draft else old) ∨ b ∈ post) := by
  apply outlives ordered live stable path
  cases success <;> simpa [queue, retiring, applies] using cut

/-- The rollback fallback needs no successful disposal plan. -/
theorem unwind {deps created old pre post a b} (h : Acquired deps created)
    (mounted : ∀ x y, (x,y) ∈ deps → x ∈ created)
    (stable : Closed deps old) (path : Needs deps a b)
    (cut : queue false old created.reverse = pre ++ a :: post) :
    b ∉ pre ∧ (b ∈ old ∨ b ∈ post) := by
  have live : Closed deps created.reverse := by
    intro x y edge hx
    exact List.mem_reverse.mpr (h.closed x y edge (List.mem_reverse.mp hx))
  exact settlement false (old := old) (draft := created.reverse)
    (h.reverse mounted) live stable path cut

-- Without capture stability, keeping the consumer alone is unsafe.
example : ¬ Safe [(1,2)] (queue true [1,2] [1]) := by
  intro h
  have bad := h [2] [] rfl 1 2 (.direct (by simp)) (by simp)
  simp at bad

-- No release queue can satisfy both directions of a lifetime cycle.
example {order} (live : 1 ∈ order) : ¬ Ordered [(1,2),(2,1)] order := by
  intro h
  have cycle : Needs [(1,2),(2,1)] 1 1 := .chain (.direct (b := 2) (by simp)) (.direct (by simp))
  obtain ⟨l,r,eq,mem⟩ := h.transitive cycle live
  exact (List.nodup_append.mp (eq ▸ h.unique)).2.2 1 mem 1 (by simp) rfl

end Plankton.CleanupOrder
