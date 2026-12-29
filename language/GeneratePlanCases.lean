import Planning
import Lean

open Plankton.Planning

/-- Every three-node directed graph, including self edges, from one root or
all roots. Repeat with shared keys and with a preselected definition. -/
def main : IO Unit := do
  let mut rows := #[]
  for bits in [:512] do
    for roots in [[0], [2, 0, 1]] do
      for mode in [:3] do
        let g : Graph := {
          key := fun n => if mode != 0 && n == 2 then 1 else n
          shadowed := fun n => mode == 2 && n == 2
          kind := fun _ => .factory
          dependencies := fun n => (List.range 3).filter fun j => bits.testBit (3 * n + j)
          members := fun _ => [] }
        let expected ← match walk g 32 roots [] [] with
          | .ok done => pure (Lean.toJson (executable g done))
          | .error (.cycle _) => pure Lean.Json.null
          | .error .exhausted => throw (IO.userError "insufficient planning fuel")
        rows := rows.push (Lean.Json.mkObj [("bits", Lean.toJson bits), ("roots", Lean.toJson roots),
          ("mode", Lean.toJson mode), ("expected", expected)])
  IO.println (Lean.Json.arr rows).compress
