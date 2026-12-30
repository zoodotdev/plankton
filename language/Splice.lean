import Std

namespace Plankton.Change

variable {α β : Type}

/-- Positions count entries in the draft produced by preceding edits.
Take and drop saturate at the end, so inserting beyond the end appends. -/
structure Splice (α : Type) where
  offset : Nat
  remove : Nat
  insert : List α

def edit (xs : List α) (e : Splice α) :=
  xs.take e.offset ++ (e.insert ++ (xs.drop e.offset).drop e.remove)

def applyEdits (xs : List α) (es : List (Splice α)) := es.foldl edit xs

theorem append_edits (xs : List α) (a b : List (Splice α)) :
    applyEdits xs (a ++ b) = applyEdits (applyEdits xs a) b := List.foldl_append

/-- A consumer of a filtered view needs only the projected splice.
The offset and deletion count are measured in surviving entries. -/
def project (f : α → Option β) (xs : List α) (e : Splice α) : Splice β :=
  ⟨((xs.take e.offset).filterMap f).length,
   (((xs.drop e.offset).take e.remove).filterMap f).length,
   e.insert.filterMap f⟩

theorem project_exact (f : α → Option β) (xs : List α) (e : Splice α) :
    edit (xs.filterMap f) (project f xs e) = (edit xs e).filterMap f := by
  have split : xs.filterMap f = (xs.take e.offset).filterMap f ++
      (((xs.drop e.offset).take e.remove).filterMap f ++
        ((xs.drop e.offset).drop e.remove).filterMap f) := by
    rw [← List.filterMap_append, List.take_append_drop, ← List.filterMap_append,
        List.take_append_drop]
  unfold edit project
  rw [split]
  simp only [List.take_left, List.drop_left, List.filterMap_append]

def projectEdits (f : α → Option β) (xs : List α) :
    List (Splice α) → List (Splice β)
  | [] => []
  | e :: es => project f xs e :: projectEdits f (edit xs e) es

theorem project_edits_exact (f : α → Option β) (xs : List α) (es : List (Splice α)) :
    applyEdits (xs.filterMap f) (projectEdits f xs es) =
      (applyEdits xs es).filterMap f := by
  induction es generalizing xs with
  | nil => rfl
  | cons e es ih =>
    simp only [projectEdits, applyEdits, List.foldl_cons, project_exact]
    exact ih (edit xs e)

end Plankton.Change
