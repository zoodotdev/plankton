import PlanktonPrelude.Forms

namespace Plankton.Interface

/-- Logical signatures describe what crosses the platform boundary.
A live input can be a push subscription or a value sampled after publication. -/
inductive Port where
  | combine (input output : String)
  | acquire (captures : List String) (exports : String)
  | source (owner : Option String) (input : String)
  | lease (owner : String)
  | observe (owner : String) (live : List String)
  deriving Repr, DecidableEq

abbrev Requirements := List (String × Port)

private def exported (p : Checked) (n : String) : Except String String := do
  match p.declarations.lookup n with
  | some (.own t ..) => return t
  | some (.region ..) => return "()"
  | _ => throw s!"no factory named {n}"

private def observed (p : Checked) (n : String) : Except String String := do
  match p.declarations.lookup n with
  | some (.fold i c) => return c.outputType i
  | some (.single t) => return s!"Resolution<{t}>"
  | _ => throw s!"no contract named {n}"

private def sources (p : Checked) (owner : Option String) (xs : List Item) :
    Except String Requirements := do
  let mut result := []
  for x in xs do
    if let .send f src .. := x then
      let some (.fold i ..) := p.declarations.lookup f | throw s!"no facet named {f}"
      result := (src, Port.source owner i) :: result
  return result.reverse

private def inferBase (p : Checked) : Except String Requirements := do
  let mut required := []
  for (_, d) in p.declarations do
    match d with
    | .fold i (.host o c) => required := (c, Port.combine i o) :: required
    | .fold _ (.portable _) => pure ()
    | .single .. => pure ()
    | .own t make deps watch xs _ =>
      required := (make, Port.acquire (← deps.mapM (exported p)) t) :: required
      if let some ⟨h, obs, _⟩ := watch then
        required := (h, Port.observe t (← obs.mapM (observed p))) :: required
      required := (← sources p (some t) xs).reverse ++ required
    | .region xs | .group xs =>
      required := (← sources p none xs).reverse ++ required
  return required.reverse

def sharedPort (x : SharedOwner) : String × Port := (x.hook, .lease x.exports)

def infer (p : Checked) : Except String Requirements := do
  return ((← inferBase p) ++ (sharedOwners p.declarations).map sharedPort).eraseDups

theorem leaseRequired {p : Checked} {ports : Requirements} {x : SharedOwner}
    (inferred : infer p = .ok ports) (used : x ∈ sharedOwners p.declarations) :
    sharedPort x ∈ ports := by
  unfold infer at inferred
  cases h : inferBase p with
  | error => rw [h] at inferred; cases inferred
  | ok base =>
    rw [h] at inferred
    cases inferred
    exact List.mem_eraseDups.mpr (List.mem_append_right _ (List.mem_map_of_mem used))

private def args (xs : List String) := "(" ++ String.intercalate ", " xs ++ ")"

def describe (required : Requirements) : String :=
  String.intercalate "\n" (required.map fun (n, port) =>
    match port with
    | .combine i o => s!"combine  {n}(List<{i}>) → {o}"
    | .acquire deps t => s!"acquire  {n}{args deps} → {t}"
    | .source owner i => s!"source   {n}{args owner.toList} → {i}"
    | .lease owner => s!"lease    {n}({owner}) → Cleanup"
    | .observe owner live => s!"observe  {n}{args (owner :: live.map (fun t => "Live<" ++ t ++ ">"))}")

end Plankton.Interface

open Plankton in
#guard (do
  let graph ← check plankton% {
    ★ files : Storage
    ⚙ first : View := attach() ∿ paint(files) []
    ⚙ second : View := attach() []
  }
  let ports ← Interface.infer graph
  pure (ports == [("attach", .acquire [] "View"),
                  ("paint", .observe "View" ["Resolution<Storage>"])] ) : Except String Bool).toOption == some true
