import Platforms

namespace Plankton.Conformance
open Lean Laws

private def ranks := [Rank.highest, .high, .normal, .low, .lowest]

private def inputs : Nat → List (List (Input Nat))
  | 0 => [[]]
  | n + 1 =>
    let tails := inputs n
    ranks.flatMap fun rank => [none, some "a", some "b"].flatMap fun key =>
      tails.map fun xs => ⟨rank, key, n + 1⟩ :: xs

private def facetCases (m : FacetModel Nat) : List Json :=
  let repeated : Input Nat := ⟨.normal, none, 7⟩
  let examples := (List.range 4).flatMap inputs ++
    [[repeated, repeated], ranks.reverse.map fun r => ⟨r, none, ranks.idxOf r⟩, []]
  examples.map fun xs =>
    let rows := xs.map fun x => Json.mkObj [
      ("rank", toJson (ranks.idxOf x.rank)), ("key", toJson x.key), ("value", toJson x.value)]
    Json.mkObj [("inputs", toJson rows), ("expected", toJson (m.read (m.publish m.empty xs)))]

-- Each write uses a fresh positive value. Zero in the output denotes cleanup.
-- Mount only absent owners. Removal also exercises already-empty configurations.
private def histories (active : Bool) : Nat → List (List (Event Nat))
  | 0 => [[]]
  | n + 1 =>
    let mounts := if active then [] else
      [Event.mount (n+1), Event.attach (n+1)].flatMap fun e => (histories true n).map (e :: ·)
    mounts ++ (histories active n).map (Event.change (n+1) :: ·) ++
      (histories false n).map (Event.remove :: ·)

private def trace (m : SubscriptionModel Nat) (es : List (Event Nat)) : List Json :=
  let (_, rows) := es.foldl (fun (s, acc) e =>
    let (next, out) := m.advance s e
    let (action, value) := match e with
      | .mount x => ("mount", x)
      | .attach x => ("attach", x)
      | .change x => ("change", x)
      | .remove => ("remove", 0)
    let expected := out.map fun | .value x => x | .cleanup => 0
    let snapshotValue := m.current next
    let row := Json.mkObj [("action", toJson action), ("value", toJson value),
      ("expected", toJson expected), ("snapshot", toJson snapshotValue)]
    (next, row :: acc)) (m.empty, [])
  rows.reverse

-- The two child factories capture the same resource. Repeating one factory
-- must not create a second provider. Failure leaves the previous graph readable.
private def operations : List (Option (List Nat)) :=
  [some [], some [1], some [2], some [1,2], some [2,1], some [1,1], none]

private def replacements (model : RegistryModel (List Nat)) (serviceModel : ServiceModel Nat) :
    List Json :=
  let sequences := operations.flatMap fun a =>
    operations.flatMap fun b => operations.flatMap fun c => [some [], a, b, c]
  let initial : Published (List Nat) := ⟨0, fun _ => none, []⟩
  let (_, rows) := sequences.foldl (fun (old, rows) op =>
    let draft : Except String (Draft (List Nat)) := match op with
      | none => .error "failed acquisition"
      | some keys =>
        let views := keys.map fun k => Demand.mk (toString k) ["resource"]
        .ok ⟨⟨"slot", []⟩ :: views, keys.eraseDups⟩
    let next := model.settle old draft
    let resolution := match serviceModel.resolve next.value with
      | .missing => "missing"
      | .ready label => toString label
      | .conflict .. => "conflict"
    let row := Json.mkObj [
      ("children", toJson op), ("revision", toJson (old.revision + 1)),
      ("births", toJson (next.value.map fun _ => next.birth "resource")),
      ("labels", toJson next.value), ("resolution", toJson resolution)]
    (next, row :: rows)) (initial, [])
  rows.reverse

/-- Elm gets the same inputs, but checks only the sampled projection. -/
def fixtures (p : Platform) : Except String Json := do
  let some modelF := p.evidence.findSome? (fun
      | .facets model => some (model Nat)
      | _ => none) | throw s!"{p.name} has no Facet model"
  let some registry := p.evidence.findSome? (fun
      | .registry model => some (model (List Nat))
      | _ => none) | throw s!"{p.name} has no registry model"
  let some services := p.evidence.findSome? (fun
      | .services model => some (model Nat)
      | _ => none) | throw s!"{p.name} has no service model"
  let subscription := p.evidence.findSome? fun
    | .subscription model => some (model Nat)
    | _ => none
  let cases := (histories false 5).map fun es =>
    trace (subscription.getD (managed .eager .quiet Nat)) (es ++ [.remove, .change 6])
  return Json.mkObj [("facets", toJson (facetCases modelF)), ("traces", toJson cases),
    ("subscription", toJson subscription.isSome),
    ("replacements", toJson (replacements registry services))]

end Plankton.Conformance
