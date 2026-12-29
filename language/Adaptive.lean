import Complexity
import Indexed
import Measured

namespace Plankton.Adaptive
open Change
variable {α : Type}

/-- Each cursor branch tracks the structural savings of its current
streak. Rejection discards the draft, including its credit or promotion. -/
inductive Position (α : Type) where
  | cursor (pos : Indexed.Cursor α) (credit : Nat)
  | tree (pos : Measured.Tree α)

/-- Only single, in-bounds point replacements have the fixed-width
path bound. Other batches reset the comparison. -/
def nextCredit (c : Indexed.Cursor α) (credit : Nat) : List (Splice (Entry α)) → Nat
  | [⟨i,1,[_]⟩] =>
    if i < Cost.width c then Cost.advance (Cost.width c) credit (Cost.distance c i)
    else 0
  | _ => 0

/-- The actual switch predicate can only fire on a qualifying point.
Given the prior streak, even a different valid tree of the same sequence
at each step fits the retrospective structural budget. -/
theorem decision_sound {c : Indexed.Cursor α} {t : Measured.Tree α} {k d b : Nat}
    (v : Measured.Valid t) (same : Indexed.Represents c (Measured.entries t))
    (prev : Cost.Streak α (Cost.width c) k d b) (es : List (Splice (Entry α)))
    (paid : Cost.startup (Cost.width c) ≤ nextCredit c k es) :
    ∃ i x, es = [⟨i,1,[x]⟩] ∧ i < Measured.size t ∧
      Cost.startup (Cost.width c) + (b + (Cost.point t i x).2) ≤
        d + (Cost.seekCount c i).2 := by
  have w : Measured.size t = Cost.width c := by
    rw [Measured.size_exact v]
    obtain ⟨l,r,rfl,h⟩ := same
    simp [h, Cost.width]
  have positive : 0 < Cost.startup (Cost.width c) := by unfold Cost.startup; omega
  unfold nextCredit at paid
  split at paid
  · rename_i i x
    split at paid
    · have inside : i < Measured.size t := by omega
      have far : Cost.limit (Cost.width c) < Cost.distance c i := by
        unfold Cost.advance at paid
        split at paid <;> omega
      exact ⟨i,x,rfl,inside,Cost.promotion (.step prev v same w i x inside far) paid⟩
    · omega
  · omega

def entries : Position α → List (Entry α)
  | .cursor c _ => Indexed.entries c
  | .tree t => Measured.entries t

def Represents : Position α → List (Entry α) → Prop
  | .cursor c _ => Indexed.store.represents c
  | .tree t => Measured.store.represents t

private def treeEdit (t : Measured.Tree α) (es : List (Splice (Entry α))) :=
  let (next, dirty) := Measured.prepare t es
  (Position.tree next, dirty)

def prepare (p : Position α) (es : List (Splice (Entry α))) :=
  match p with
  | .tree t => treeEdit t es
  | .cursor c previous =>
    let credit := nextCredit c previous es
    if Cost.startup (Cost.width c) ≤ credit then treeEdit (Measured.build (Indexed.entries c)) es
    else
      let (next, dirty) := Indexed.prepare c es
      (.cursor next credit, dirty)

private theorem tree_exact {t : Measured.Tree α} {xs : List (Entry α)}
    (h : Measured.store.represents t xs) (es : List (Splice (Entry α))) :
    Represents (treeEdit t es).1 (Incremental.prepare xs es).1 ∧
      (treeEdit t es).2 = (Incremental.prepare xs es).2 :=
  Measured.store.edits h es

def store : Engine.Store α (Position α) where
  start := .cursor {} 0
  entries := entries
  represents := Represents
  prepare := prepare
  inputs
    | .cursor c _ => Indexed.inputs c
    | .tree t => Measured.inputs t
  live
    | .cursor c _ => Indexed.live c
    | .tree t => Measured.live t
  unique
    | .cursor c _ => Indexed.unique c
    | .tree t => Measured.store.unique t
  init := Indexed.store.init
  flatten := by
    rintro (c | t) xs h
    · exact Indexed.store.flatten h
    · exact Measured.store.flatten h
  edits := by
    rintro (⟨c,previous⟩ | t) xs h es
    · simp only [prepare]
      split
      · have same : Indexed.entries c = xs := Indexed.store.flatten h
        subst xs
        exact tree_exact (Measured.build_exact _) es
      · exact Indexed.store.edits h es
    · exact tree_exact h es
  values := by
    rintro (c | t) xs h k
    · exact Indexed.store.values h k
    · exact Measured.store.values h k
  owners := by
    rintro (c | t) xs h k
    · exact Indexed.store.owners h k
    · exact Measured.store.owners h k
  check := by
    rintro (c | t) old es h
    · exact Indexed.store.check old es h
    · exact Measured.store.check old es h

abbrev Cache (α : Type) := Engine.Cache (store (α := α))
abbrev execute (c : Cache α) := Engine.execute c
abbrev interpret (c : Cache α) := Engine.interpret c
abbrev observe (c : Cache α) := Engine.observe c

theorem replay_exact (log : List (Batch α)) :
    observe (interpret {} log) = Change.observe (replay empty log) :=
  Engine.replay_exact store log

end Plankton.Adaptive
