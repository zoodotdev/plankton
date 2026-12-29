import IndexedEngine

namespace Plankton.Indexed
open Change
variable {α : Type}

def entries (z : Cursor α) :=
  (z.left.map Prod.fst).reverse ++ z.right.map Prod.fst

private theorem flatten (xs : List (Entry α)) : (build xs).map Prod.fst = xs := by
  induction xs with
  | nil => rfl
  | cons x xs ih => exact congrArg (x :: ·) ih

def store : Engine.Store α (Cursor α) where
  start := {}
  entries := entries
  represents := Represents
  prepare := prepare
  inputs := inputs
  live := live
  unique := unique
  init := ⟨[],[],rfl,rfl⟩
  flatten := by
    rintro _ _ ⟨l,r,rfl,rfl⟩
    simp [entries, flatten]
  edits := prepare_exact
  values := inputs_exact
  owners := live_exact
  check := unique_exact

abbrev Cache (α : Type) := Engine.Cache (store (α := α))
abbrev execute (c : Cache α) := Engine.execute c
abbrev interpret (c : Cache α) := Engine.interpret c
abbrev observe (c : Cache α) := Engine.observe c

theorem replay_exact (log : List (Batch α)) :
    observe (interpret {} log) = Change.observe (replay empty log) :=
  Engine.replay_exact store log

end Plankton.Indexed
