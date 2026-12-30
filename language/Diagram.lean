import PlanktonPrelude.Forms

namespace Plankton.Diagram

private def edges (n : String) (xs : List Item) := xs.map fun
  | .use child => s!"p_{n} --> p_{child}"
  | .send f src .. => s!"p_{n} -->|{src}| p_{f}"
  | .offer token => s!"p_{n} -->|provides| p_{token}"

private def draw (n : String) (d : Decl) : List String :=
  let node := fun glyph => s!"p_{n}[\"{glyph} {n}\"]"
  match d with
  | .fold .. => [node "Σ"]
  | .single .. => [node "★"]
  | .group xs => node "≡" :: edges n xs
  | .region xs => node "⊔" :: edges n xs
  | .own _ _ deps watch xs leaseHook =>
    let captures := deps.map fun dep => s!"p_{n} ==>|needs| p_{dep}"
    let signals := watch.elim [] fun ⟨h, obs, mode⟩ =>
      let label := if mode == .subscription then "∿! " ++ h else h
      obs.map fun token => s!"p_{token} -.->|{label}| p_{n}"
    [node (leaseHook.elim "⚙" (fun h => "⚙ ∞ " ++ h))] ++ captures ++ signals ++ edges n xs

def generate (p : Checked) : String :=
  let lines := p.declarations.flatMap fun (n,d) => draw n d
  String.intercalate "\n  " ("flowchart LR" :: lines)

end Plankton.Diagram
