import IndexedEngine
import MeasuredTree

namespace Plankton.Measured
open Change
variable {α : Type}

def store : Engine.Store α (Tree α) where
  start := tip []
  entries := entries
  represents := fun t xs => Valid t ∧ entries t = xs
  prepare := prepare
  inputs := inputs
  live := live
  unique := fun t xs => (Indexed.handles xs).all (fun i => count t i ≤ 1)
  init := ⟨.tip [] (by simp),rfl⟩
  flatten := fun h => h.2
  edits := by
    rintro t _ ⟨valid,rfl⟩ es
    obtain ⟨v,eq,dirty⟩ := prepare_exact valid es
    exact ⟨⟨v,eq⟩,dirty⟩
  values := by
    rintro t _ ⟨valid,rfl⟩
    exact inputs_exact valid
  owners := by
    rintro t _ ⟨valid,rfl⟩
    exact live_exact valid
  check := by
    rintro t old es ⟨valid,eq⟩
    simp only [List.all_eq_true, decide_eq_true_eq, count_exact valid, eq]
    exact Indexed.check_counts old es

abbrev Cache (α : Type) := Engine.Cache (store (α := α))
abbrev execute (c : Cache α) := Engine.execute c
abbrev interpret (c : Cache α) := Engine.interpret c
abbrev observe (c : Cache α) := Engine.observe c

theorem replay_exact (log : List (Batch α)) :
    observe (interpret {} log) = Change.observe (replay empty log) :=
  Engine.replay_exact store log

end Plankton.Measured
