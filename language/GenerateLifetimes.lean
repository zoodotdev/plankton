import Lifecycle
import Lean

open Plankton.Lifecycle

private inductive Timing | publication | beforeStart | afterSettlement deriving BEq

/-- Flat independent children of one persistent slot. Each contributes to
two observed facets. A failing attempt throws after creating its children. -/
private def trace (old draft : List Nat) (success : Bool) (timing : Timing) : List String :=
  let selected := fun stage k => applies (old.contains k) (draft.contains k) stage
  let created := draft.filter fun k => acquire (old.contains k) false == .create
  -- Preact reads a fresh pair at publication. Rust queues invalidations until
  -- settlement and suppresses them for unchanged binding identities and order.
  let values := String.intercalate "," (draft.map toString)
  let notice := [s!"observe({values})({values})"]
  let events := (schedule success).flatMap fun
    | .publish => if timing == .publication then notice else []
    | .retire => (old.reverse.filter (selected .retire)).flatMap fun k =>
        cleanup.map fun
          | .stop => s!"stop({k})"
          | .dispose => s!"dispose({k})"
    | .start => (if timing == .beforeStart then notice else []) ++
        (draft.filter (selected .start)).map fun k => s!"start({k})"
    | .rollback => (draft.reverse.filter (selected .rollback)).map fun k => s!"dispose({k})"
  (created.map fun k => s!"create({k})") ++ events ++
    (if timing == .afterSettlement && success && old != draft then notice else [])

def main : IO Unit := do
  let mut rows := #[]
  for i in [:8] do
    for j in [:8] do
      for success in [false, true] do
        let old := (List.range 3).filter i.testBit
        let draft := (List.range 3).reverse.filter j.testBit
        rows := rows.push (Lean.Json.mkObj [
          ("old", Lean.toJson old), ("draft", Lean.toJson draft),
          ("success", Lean.toJson success),
          ("visible", Lean.toJson (observed success (some old) (some draft))),
          ("rustEvents", Lean.toJson (trace old draft success .afterSettlement)),
          ("tinyEvents", Lean.toJson (trace old draft success .beforeStart)),
          ("events", Lean.toJson (trace old draft success .publication))])
  IO.println (Lean.Json.arr rows).compress
