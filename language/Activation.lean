import Publication

namespace Plankton.Publication.Activation

/-- A frozen catalog supplies all matches, including stopped providers.
The host decides interface compatibility and validates runtime generations. -/
structure Requirement where
  matchesAll : List Nat
  compatible : Bool

structure Job where
  row : Row
  current : Bool
  needs : List Requirement

def resolves (live : List Nat) (r : Requirement) : Bool :=
  match r.matchesAll with
  | [provider] => r.compatible && live.contains provider
  | _ => false

theorem unique_live (live : List Nat) (r : Requirement) :
    resolves live r = true ↔
      ∃ provider ∈ live, r.matchesAll = [provider] ∧ r.compatible = true := by
  unfold resolves
  cases h : r.matchesAll with
  | nil => simp
  | cons p ps =>
    cases ps with
    | nil =>
      simp only [Bool.and_eq_true, List.contains_iff_mem, List.cons.injEq]
      constructor
      · rintro ⟨ok, hp⟩
        exact ⟨p, hp, ⟨rfl, trivial⟩, ok⟩
      · rintro ⟨q, hq, ⟨rfl, _⟩, ok⟩
        exact ⟨ok, hq⟩
    | cons => simp

/-- Recheck the proposed order at queue execution. Only earlier candidates
can supply a requirement. Catalog membership alone does not confer access. -/
def check : List Nat → List Job → Bool
  | _, [] => true
  | live, j :: js =>
    j.current && j.needs.all (resolves live) && check (j.row.name :: live) js

theorem earlier (live : List Nat) (before after : List Job) (j : Job)
    (ok : check live (before ++ j :: after) = true) (r : Requirement) (h : r ∈ j.needs) :
    ∃ p, (p ∈ live ∨ ∃ prior ∈ before, prior.row.name = p) ∧
      r.matchesAll = [p] ∧ r.compatible = true := by
  induction before generalizing live with
  | nil =>
    simp [check, List.all_eq_true] at ok
    obtain ⟨p, hp, rest⟩ := (unique_live live r).mp (ok.1.2 r h)
    exact ⟨p, Or.inl hp, rest⟩
  | cons a as ih =>
    simp only [List.cons_append, check, Bool.and_eq_true] at ok
    obtain ⟨p, hp, rest⟩ := ih _ ok.2
    refine ⟨p, ?_, rest⟩
    rcases hp with hp | ⟨prior, mem, eq⟩
    · rcases List.mem_cons.mp hp with eq | mem
      · exact Or.inr ⟨a, by simp, eq.symm⟩
      · exact Or.inl mem
    · exact Or.inr ⟨prior, List.mem_cons_of_mem _ mem, eq⟩

/-- In particular, a provider disappearing while the draft waits in
the queue invalidates the check if no earlier candidate supplies it. -/
theorem missing_provider (live : List Nat) (before after : List Job) (j : Job)
    (r : Requirement) (needs : r ∈ j.needs) (p : Nat) (only : r.matchesAll = [p])
    (gone : p ∉ live) (absent : ∀ prior ∈ before, prior.row.name ≠ p) :
    check live (before ++ j :: after) = false := by
  cases h : check live (before ++ j :: after) with
  | false => rfl
  | true =>
    obtain ⟨q, hp, eq, _⟩ := earlier live before after j h r needs
    have : p = q := (List.cons.inj (only.symm.trans eq)).1
    subst q
    rcases hp with hp | ⟨prior, mem, eq⟩
    · exact False.elim (gone hp)
    · exact False.elim (absent prior mem eq)

/-- Reference activation one successful start at a time. A failing
sequence returns no final state and could have exposed its prefix. -/
def individual : List Nat → State → List Job → Option State
  | _, s, [] => some s
  | live, s, j :: js =>
    if j.current && j.needs.all (resolves live) then
      individual (j.row.name :: live) { s with rows := s.rows ++ [j.row] } js
    else none

def appendRows (s : State) (js : List Job) : State :=
  { s with rows := s.rows ++ js.map Job.row }

theorem exact_order (live : List Nat) (s : State) (js : List Job) :
    individual live s js = if check live js then some (appendRows s js) else none := by
  induction js generalizing live s with
  | nil => simp [individual, check, appendRows]
  | cons j js ih =>
    cases h : j.current && j.needs.all (resolves live) <;>
      simp [individual, check, h, ih, appendRows]

/-- The original withdrawal has already committed. The private VM list
contains only successfully prepared jobs, in acquisition order. -/
structure Result where
  publicState : State
  release : List Token

def finish (s : State) (live : List Nat) (js : List Job) (o : Outcome) : Result :=
  if check live js && decide (o ≠ .rejected) then
    ⟨appendRows s js, []⟩
  else
    ⟨s, (js.map fun j => j.row.token).reverse⟩

theorem rollback_draft (s : State) (live : List Nat) (js : List Job) (o : Outcome)
    (failed : check live js = false ∨ o = .rejected) :
    finish s live js o = ⟨s, (js.map fun j => j.row.token).reverse⟩ := by
  rcases failed with h | h <;> simp [finish, h]

theorem successful (s : State) (live : List Nat) (js : List Job) (o : Outcome)
    (ok : check live js = true) (committed : o ≠ .rejected) :
    individual live s js = some (finish s live js o).publicState ∧
    (finish s live js o).release = [] := by
  simp [finish, exact_order, ok, committed]

theorem preserves_revocation (s : State) (live : List Nat) (js : List Job) (o : Outcome)
    {t : Token} (h : t ∈ s.revoked) :
    ¬ (finish s live js o).publicState.callable t := by
  unfold finish
  split <;> simp [State.callable, appendRows, h]

end Plankton.Publication.Activation
