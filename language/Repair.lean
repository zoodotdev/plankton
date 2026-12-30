import CleanupOrder

namespace Plankton.Repair
open Planning Lifecycle

/-- When processing a consumer, its captured dependencies have final marks.
When processing an owner, any earlier child has been marked by the first scan. -/
def includeEdge (kind : Link) (target source : Bool) : Bool :=
  match kind with
  | .dependency => target
  | .child => target || source

/-- Specialize the same decision table to both managed languages. -/
def condition (kind : Link) (target source : String) : String :=
  match includeEdge kind false true, includeEdge kind true false with
  | true, true => target ++ " || " ++ source
  | false, true => target
  | true, false => source
  | false, false => "false"

/-- Keep prerequisites of displaced nodes, and edges that pull a node
forward. A recursively scheduled key must have its entire list available. -/
abbrev Keep := Nat → Nat → Bool

def localGraph (edges : CleanupOrder.Edges) (keep : Keep) : Graph :=
  { releaseGraph edges with
    dependencies := fun x => ((releaseGraph edges).children x).filter (keep x) }

def ClosedRepair (edges : CleanupOrder.Edges) (keep : Keep) : Prop :=
  ∀ x y, y ∈ (releaseGraph edges).children x → keep x y = true → ∀ z ∈ (releaseGraph edges).children y, keep y z = true

/-- An omitted prerequisite must already have been visited at its root.
The native loops visit roots in reverse registration order. -/
def Earlier (edges : CleanupOrder.Edges) (keep : Keep) (roots : List Nat) : Prop :=
  ∀ l x r, roots = l ++ x :: r →
    ∀ y ∈ (releaseGraph edges).children x, keep x y = false → y ∈ l

private def Ready (edges : CleanupOrder.Edges) (keep : Keep) (take : Nat → Bool)
    (roots done : List Nat) : Prop :=
  ∀ l x r, roots = l ++ x :: r →
    if take x then
      ∀ y ∈ (releaseGraph edges).children x, keep x y = false → y ∈ done ∨ y ∈ l
    else x ∈ done

private theorem tailReady {edges keep take x xs done next}
    (h : Ready edges keep take (x :: xs) done)
    (more : ∀ n ∈ done, n ∈ next) (mem : x ∈ next) :
    Ready edges keep take xs next := by
  intro l a r eq
  have hr := h (x :: l) a r (by simp [eq])
  split at hr <;> rename_i cond
  · simp only [cond,ite_true]
    intro b hb miss
    rcases hr b hb miss with old | prior
    · exact .inl (more _ old)
    rcases List.mem_cons.mp prior with rfl | prev
    · exact .inl mem
    exact .inr prev
  · simp only [cond]
    exact more _ hr

private theorem step (g : Graph) (hk : g.key = id) (hs : g.shadowed = fun _ => false)
    (n x : Nat) (xs active done : List Nat) :
    walk g (n+1) (x :: xs) active done =
      if x ∈ active then .error (.cycle x)
      else if x ∈ done then walk g n xs active done
      else match walk g n (g.children x) (x :: active) done with
        | .error e => .error e
        | .ok mid => walk g n xs active (x :: mid) := by
  by_cases a : x ∈ active <;> by_cases d : x ∈ done <;> simp [walk,hk,hs,a,d]
  cases walk g n (g.children x) (x :: active) done <;> rfl

private theorem localChildren (edges : CleanupOrder.Edges) (keep : Keep) (x : Nat) :
    (localGraph edges keep).children x = ((releaseGraph edges).children x).filter (keep x) := rfl

private theorem sameWalk {edges keep} (closed : ClosedRepair edges keep) (fuel : Nat)
    (roots active done : List Nat) (take : Nat → Bool)
    (ready : Ready edges keep take roots done)
    (valid : Valid (releaseGraph edges) done)
    (sep : ∀ k ∈ active, k ∉ done)
    (budget : Nat) (enough : fuel ≤ budget)
    (finished : walk (releaseGraph edges) fuel roots active done ≠ .error .exhausted) :
    walk (localGraph edges keep) budget (roots.filter take) active done =
      walk (releaseGraph edges) fuel roots active done := by
  induction fuel generalizing roots active done take budget with
  | zero =>
    cases roots with
    | nil => simp [walk]
    | cons => exact False.elim (finished rfl)
  | succ n ih =>
    cases roots with
    | nil => simp [walk]
    | cons x xs =>
      cases budget with
      | zero => omega
      | succ b =>
        have le : n ≤ b := by omega
        have head := ready [] x xs rfl
        rw [step (releaseGraph edges) rfl rfl] at finished ⊢
        cases t : take x with
        | false =>
          simp [t] at head
          have free : x ∉ active := fun h => sep x h head
          simp [t,free,head] at finished ⊢
          exact ih xs active done take (tailReady ready (fun _ h => h) head)
            valid sep (b+1) (by omega) finished
        | true =>
          simp only [List.filter_cons,t,ite_true]
          rw [step (localGraph edges keep) rfl rfl, localChildren]
          by_cases loop : x ∈ active
          · simp [loop]
          by_cases old : x ∈ done
          · simp [loop,old] at finished ⊢
            exact ih xs active done take (tailReady ready (fun _ h => h) old) valid sep b le finished
          simp only [loop,old,ite_false] at finished ⊢
          have path : ∀ k ∈ x :: active, k ∉ done := by
            intro k hk
            rcases List.mem_cons.mp hk with rfl | inside
            · exact old
            exact sep _ inside
          have sub : Ready edges keep (keep x) ((releaseGraph edges).children x) done := by
            intro l y r eq
            split <;> rename_i hy
            · intro z hz miss
              simp [closed x y (by simp [eq]) hy z hz] at miss
            · simp [t] at head
              exact head y (by simp [eq]) (by simpa using hy)
          have ended : walk (releaseGraph edges) n ((releaseGraph edges).children x)
              (x :: active) done ≠ .error .exhausted := by
            intro err
            simp [err] at finished
          rw [ih _ _ _ _ sub valid path b le ended]
          cases child : walk (releaseGraph edges) n ((releaseGraph edges).children x)
              (x :: active) done with
          | error e => rfl
          | ok mid =>
            have prog := sound _ _ _ _ _ _ valid (by simpa [releaseGraph] using path) child
            have more : ∀ k ∈ done, k ∈ mid := by simpa [releaseGraph] using prog.preserves
            have apart : ∀ k ∈ x :: active, k ∉ mid := by simpa [releaseGraph] using prog.separate
            have v : Valid (releaseGraph edges) (x :: mid) :=
              .finish prog.valid rfl (by simpa [releaseGraph] using apart x (by simp)) prog.covers
            apply ih xs active (x :: mid) take
              (tailReady ready (fun k m => List.mem_cons_of_mem _ (more k m)) (by simp)) v _ b le
            · simpa [child] using finished
            · intro k hk
              have ne : k ≠ x := fun e => loop (e ▸ hk)
              simp [ne,apart k (by simp [hk])]

/-- Exact completion list or identical cycle key, including tie breaks.
Exhaustion is a limit of the reference interpreter only. -/
theorem equivalent {edges keep roots fuel} (closed : ClosedRepair edges keep)
    (earlier : Earlier edges keep roots)
    (finished : walk (releaseGraph edges) fuel roots [] [] ≠ .error .exhausted) :
    walk (localGraph edges keep) fuel roots [] [] =
    walk (releaseGraph edges) fuel roots [] [] := by
  have initial : Ready edges keep (fun _ => true) roots [] := by
    intro l x r eq
    simp
    exact earlier l x r eq
  have all : roots.filter (fun _ => true) = roots := List.filter_eq_self.mpr (by simp)
  simpa only [all] using sameWalk closed fuel roots [] [] _ initial .empty (by simp) fuel (by omega) finished

/-- Roots are in cleanup order. Seed every child in the registration
prefix through its owner. Captures can never point this way. -/
def Seeded (edges : CleanupOrder.Edges) (roots seeds : List Nat) : Prop :=
  ∀ l x r, roots = l ++ x :: r →
    ∀ y ∈ (releaseGraph edges).children x, y ∈ x :: r → y ∈ seeds

/-- Process the tail first (registration order). The reference has a full
adjacency list. Native code checks a consumer when its captures are read. -/
def sweep (edges : CleanupOrder.Edges) (seeds : List Nat) : List Nat → List Nat
  | [] => seeds
  | x :: xs =>
    let acc := sweep edges seeds xs
    if x ∈ acc then (releaseGraph edges).children x ++ acc else acc

private theorem includesSeeds (edges : CleanupOrder.Edges) (roots seeds : List Nat) :
    seeds ⊆ sweep edges seeds roots := by
  induction roots with
  | nil => exact List.Subset.refl _
  | cons x xs ih =>
    intro a ha
    simp only [sweep]
    split
    · exact List.mem_append.mpr (.inr (ih ha))
    exact ih ha

/-- A single pass suffices. Anything propagated to a key already processed
was in the seed set before the pass began. -/
theorem sweepClosed {edges roots seeds} (seed : Seeded edges roots seeds) :
    ∀ x ∈ roots, x ∈ sweep edges seeds roots →
      ∀ y ∈ (releaseGraph edges).children x, y ∈ sweep edges seeds roots := by
  induction roots with
  | nil => simp
  | cons a rest ih =>
    have tailSeed : Seeded edges rest seeds := by
      intro l x r eq
      exact seed (a :: l) x r (by simp [eq])
    intro x hx mark y edge
    simp only [sweep] at mark ⊢
    split at mark <;> rename_i test
    · simp only [test,ite_true]
      apply List.mem_append.mpr
      rcases List.mem_cons.mp hx with rfl | later
      · exact .inl edge
      apply Or.inr
      apply ih tailSeed x later _ y edge
      rcases List.mem_append.mp mark with new | prev
      · exact includesSeeds edges rest seeds (seed [] a rest rfl x new (by simp [later]))
      exact prev
    · simp only [test]
      rcases List.mem_cons.mp hx with rfl | later
      · exact False.elim (test mark)
      exact ih tailSeed x later mark y edge

/-- A child may already be marked when encountered. Delayed marks are
allowed if they include all seeds and never exceed the final repair set. -/
def select (kind : Nat → Nat → Link) (marks : List Nat) (seen : Keep) : Keep :=
  fun x y => includeEdge (kind x y) (marks.contains x) (seen x y)

theorem repaired {edges roots seeds fuel} (seed : Seeded edges roots seeds)
    (mounted : ∀ x y, y ∈ (releaseGraph edges).children x → x ∈ roots ∧ y ∈ roots)
    (kind : Nat → Nat → Link) (seen : Keep)
    (initial : ∀ l x r, roots = l ++ x :: r →
      ∀ y ∈ (releaseGraph edges).children x, y ∈ x :: r →
        kind x y = .child ∧ seen x y = true)
    (stable : ∀ x y, seen x y = true → y ∈ sweep edges seeds roots)
    (finished : walk (releaseGraph edges) fuel roots [] [] ≠ .error .exhausted) :
    walk (localGraph edges (select kind (sweep edges seeds roots) seen)) fuel roots [] [] =
    walk (releaseGraph edges) fuel roots [] [] := by
  apply equivalent _ _ finished
  · intro x y edge kept z hz
    have hy : y ∈ sweep edges seeds roots := by
      cases e : kind x y <;> simp [select, includeEdge, e] at kept
      · exact sweepClosed seed x (mounted x y edge).1 kept y edge
      exact kept.elim (fun h => sweepClosed seed x (mounted x y edge).1 h y edge) (stable x y)
    cases e : kind y z <;> simp [select, includeEdge,e,hy]
  · intro l x r eq y edge missed
    have mem := (mounted x y edge).2
    rw [eq] at mem
    rcases List.mem_append.mp mem with prev | later
    · exact prev
    obtain ⟨type,flag⟩ := initial l x r eq y edge later
    simp [select,includeEdge,type,flag] at missed

end Plankton.Repair
