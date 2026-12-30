import Checkpoint

namespace Plankton.Acquisition.Checkpoint.Tests
open Planning

-- Definition 9 competes with 1. Group 4 reveals 1 and its dependency 2.
-- Definition 8 has a constructor cycle. The two pending siblings belong
-- to different enclosing plans, and have both won selection already.
private def graph : Graph where
  key x := if x == 9 then 1 else x
  shadowed _ := false
  kind x := if x == 4 then .group else .factory
  dependencies x := if x == 1 then [2] else if x == 8 then [8] else []
  members x := if x == 4 then [1] else []

private def children (x : Nat) := if x == 3 then [4] else []
private def base : Env := fun k => reserve graph [3, 5] k {}
private def tailPlan := resume graph children 10 [⟨[7], [3]⟩, ⟨[], [5]⟩]
private def after (rows : List Nat) := tailPlan.run (extend graph base rows)

-- Dropping the storage guard would resurrect a stale result on removal.
-- Comparing only emitted keys would also miss the suppressed definition.
example : after [9] = ([3, 4, 1, 5], .ok [3, 5]) := by rfl
example : misses graph [9] (after [9]).1 = false := by rfl
example : misses graph [] (after [9]).1 = true := by rfl
example : after [] = ([3, 4, 1, 2, 2, 1, 5], .ok [3, 2, 1, 5]) := by rfl

-- Conversely, adding the competitor passes the old check but fails reuse.
example : misses graph [] (after []).1 = true := by rfl
example : misses graph [9] (after []).1 = false := by rfl

-- A pending entry can have become seen even without a new plan lookup.
example : (after [5]).2 = .ok [3, 2, 1] := by rfl
example : misses graph [5] (after []).1 = false := by rfl

-- A cycle in the newly acquired children leaves the saved suffix valid.
private def edit (xs : List Nat) := acquire graph children 10 [7] (.visit xs)
private def warm := (step graph base tailPlan none (edit [6])).2
example : warm.isSome = true := by rfl
example : step graph base tailPlan warm (edit [8]) = (.error (.cycle 8), warm) := by rfl
example : (step graph base tailPlan warm (edit [9])).2 = none := by rfl
example : history graph base tailPlan none [edit [6], edit [8], edit [9], edit []] =
    [.ok [6, 3, 2, 1, 5], .error (.cycle 8), .ok [9, 3, 5], .ok [3, 2, 1, 5]] := by rfl

-- Different branches sharing a read can still give it the same answer.
-- Both select definition 1, and the suffix never asks about 6.
example : misses graph [1] (after [1]).1 = false := by rfl

example : agrees (extend graph base [1]) (extend graph base [1, 6]) (after [1]).1 = true := by
  rfl
example : after [1, 6] = after [1] := by rfl

-- Removing definition 9 can even expose a previously hidden cycle.
private def cyclic := { graph with dependencies := fun x => if x == 1 then [1] else [] }
private def hidden := acquire cyclic children 10 [] (.visit [4])
example : hidden.run (extend cyclic base [9]) = ([4, 1], .ok []) := by rfl
example : (hidden.run base).2 = .error (.cycle 1) := by rfl

end Plankton.Acquisition.Checkpoint.Tests
