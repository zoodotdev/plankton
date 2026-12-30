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

/-- A client declares constructor dependencies and observations. The scoped
test platform supplies the lifecycle hooks independently. -/
def observedWorkspace := plankton% {
  Σ panels : Panel via Prelude.collect
  ⚙ paper : Document := openDoc() []
  ⚙ editor : View := attach(paper) ∿! paint(panels)
    [panels ← page]
  ⚙ outline : View := attach(paper)
    [panels ← headings @high]
  ⊔ sidebar [outline]
  ≡ app [editor, sidebar]
}

example : observedWorkspace = plankton% {
  facet panels : Panel via Prelude.collect
  factory paper : Document := openDoc() []
  factory editor : View := attach(paper) ~! paint(panels)
    [panels <- page]
  factory outline : View := attach(paper)
    [panels <- headings @high]
  slot sidebar [outline]
  group app [editor, sidebar]
} := rfl

example : sharedOwners observedWorkspace = [] := rfl

/-- Lower the scoped fixture with the host's resource bindings. Each hook
is keyed by constructor, while lifetimes follow separate owner tokens. -/
def scopedFixture (program : Program) : Program :=
  program.map fun (name, decl) => (name, match decl with
    | .own t make deps watch children none =>
      let resource := [("openDoc", "connect"), ("attach", "display")].lookup make
      .own t make deps watch children resource
    | other => other)

def sharedWorkspace := scopedFixture observedWorkspace

example : sharedOwners sharedWorkspace =
    [⟨"paper","Document","connect"⟩, ⟨"editor","View","display"⟩, ⟨"outline","View","display"⟩] := rfl
