import Ordered

namespace Plankton.IndexIR
open Change

/-- The same projections feed construction and point deltas. Owners
count each demand (including repeated captures), while raw inputs are
ordered by stable lexicographic key, independently of priority and shadowing. -/
inductive Projection where
  | handle | bucket | membership

/-- Unchanged identities need no validation or writes on a valid tape. -/
def input (sameHandle : Bool) : List Projection :=
  if sameHandle then [.bucket] else [.handle, .bucket]
def demand : List Projection := [.membership]

inductive Edit where
  | erase | insert

def replace := [Edit.erase, .insert]

variable {α β : Type}

def handles : Entry α → List Nat
  | .owner _ => []
  | .contribution (i,_) => [i]

def members : Entry α → List String
  | .owner d => d.captures ++ [d.owner]
  | .contribution _ => []

def count [BEq β] (f : Entry α → List β) (k : β) (xs : List (Entry α)) :=
  (xs.flatMap f).count k

theorem handles_exact (xs : List (Entry α)) :
    xs.flatMap handles = (rows xs).map Prod.fst := by
  induction xs with
  | nil => rfl
  | cons x xs ih => cases x <;> simp [handles, rows] at * <;> exact ih

/-- After retracting one entry, checking just the incoming handle is
equivalent to validating the entire resulting tape. -/
theorem unique_exact (l r : List (Entry α)) (before after : Entry α)
    (valid : ((rows (l ++ before :: r)).map Prod.fst).Nodup) :
    ((rows (l ++ after :: r)).map Prod.fst).Nodup ↔
      ∀ id ∈ handles after, id ∉ (l ++ r).flatMap handles := by
  rw [← handles_exact] at valid ⊢
  simp only [List.flatMap_append, List.flatMap_cons] at *
  cases before <;> cases after <;>
    simp [handles, List.nodup_append, List.nodup_cons] at * <;> grind

theorem stable_handle (l r : List (Entry α)) (before after : Entry α)
    (same : handles before = handles after) :
    (rows (l ++ before :: r)).map Prod.fst = (rows (l ++ after :: r)).map Prod.fst := by
  simp [← handles_exact, same]

/-- Applying the two signed deltas gives the same multiplicity as a
fresh index, for both handle validation and capture liveness. -/
theorem count_exact [BEq β] (f : Entry α → List β) (k : β)
    (l r : List (Entry α)) (before after : Entry α) :
    replace.foldl (fun n op => match op with
      | .erase => n - (f before).count k
      | .insert => n + (f after).count k) (count f k (l ++ before :: r))
    = count f k (l ++ after :: r) := by
  simp [replace, count, List.count_append]
  omega

theorem live_exact (k : String) (xs : List (Entry α)) :
    0 < count members k xs ↔ k ∈ Laws.liveKeys (roots xs) := by
  rw [Laws.reachable]
  simp only [count, List.count_pos_iff, List.mem_flatMap, roots, List.mem_filterMap]
  constructor
  · rintro ⟨x,hx,h⟩
    cases x with
    | owner d => exact ⟨d, ⟨_,hx,rfl⟩, by simpa [members] using h⟩
    | contribution => contradiction
  · rintro ⟨d,⟨x,hx,he⟩,h⟩
    cases x with
    | contribution => contradiction
    | owner y =>
      have eq : y = d := Option.some.inj he
      subst y
      exact ⟨_, hx, by simpa [members] using h⟩

/-- Projecting in position order preserves *all* raw inputs, even when
removing the current winner exposes a previously hidden one. -/
theorem bucket_exact (k : String) (l r : List (Entry α)) (before after : Entry α) :
    let project := fun xs : List (Entry α) => xs.filterMap (atToken k)
    project (l ++ after :: r) = project l ++ project [after] ++ project r ∧
    project (l ++ before :: r) = project l ++ project [before] ++ project r := by
  simp [List.filterMap_append, List.filterMap_cons]
  cases atToken k before <;> cases atToken k after <;> simp

end Plankton.IndexIR
