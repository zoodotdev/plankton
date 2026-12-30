import PlanktonPrelude
open Plankton

def workspace := plankton% {
  Σ panels : Panel via Prelude.collect
  ★ editing : Document

  ⚙ paper : Document := openDoc()
    [self ↦ editing]

  ⚙ editor : View := attach(paper)
    ∿ paint(panels)
    [panels ← page]

  ⚙ outline : View := attach(paper)
    [panels ← headings @high #"side"]

  ≡ quiet [panels ← help #"side"]
  ≡ loud [quiet, outline]

  ⊔ sidebar [loud]
  ≡ app [editor, sidebar]
}

def asciiWorkspace := plankton% {
  facet panels : Panel via Prelude.collect
  service editing : Document

  factory paper : Document := openDoc() [self |- editing]
  factory editor : View := attach(paper) ~ paint(panels) [panels <- page]
  factory outline : View := attach(paper) [panels <- headings @high #"side"]

  group quiet [panels <- help #"side"]
  group loud [quiet, outline]
  slot sidebar [loud]
  group app [editor, sidebar]
}

example : asciiWorkspace = workspace := rfl

#guard (check workspace).isOk

#guard (check plankton% { ≡ loop [loop] }).isOk == false
#guard (check plankton% { ≡ a [] ⊔ a [] }).isOk == false
#guard (check plankton% { ≡ a [] ⚙ b : T := build(a) [] }).isOk == false
#guard (check plankton% { ★ x : T ≡ a [x ← read] }).isOk == false
#guard (check plankton% { ★ x : T ≡ a [self ↦ x] }).isOk == false
#guard (check plankton% { ★ x : T ⚙ a : U := build() [self ↦ x] }).isOk == false
#guard (check plankton% { ≡ a [] ⚙ b : T := build() ∿ run(a) [] }).isOk == false

/-- A document connection follows the paper token. Both view owners use
the same host operation, with a distinct lease for each owner token. -/
def sharedWorkspace := plankton% {
  Σ panels : Panel via Prelude.collect
  ⚙ paper : Document := openDoc() ∞ connect []
  ⚙ editor : View := attach(paper) ∞ display ∿! paint(panels)
    [panels ← page]
  ⚙ outline : View := attach(paper) ∞ display
    [panels ← headings @high]
  ⊔ sidebar [outline]
  ≡ app [editor, sidebar]
}

example : sharedWorkspace = plankton% {
  facet panels : Panel via Prelude.collect
  factory paper : Document := openDoc() lease connect []
  factory editor : View := attach(paper) lease display ~! paint(panels)
    [panels <- page]
  factory outline : View := attach(paper) lease display
    [panels <- headings @high]
  slot sidebar [outline]
  group app [editor, sidebar]
} := rfl

example : sharedOwners sharedWorkspace =
    [⟨"paper","Document","connect"⟩, ⟨"editor","View","display"⟩, ⟨"outline","View","display"⟩] := rfl
