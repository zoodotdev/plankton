import RegistryLaws

namespace Plankton.Algebra

/-- The original surface algebra, kept here as an independent specification.
The compiler uses the prelude builders directly. -/
inductive Child where
  | use (name : String)
  | send (token source : String) (rank : Rank) (key : Option String)
  | offer (token : String)

inductive Form where
  | fold (input : String) (combine : Combiner)
  | single (capability : String)
  | own (exports make : String) (deps : List String)
      (watch : Option Watch) (children : List Child) (leaseHook : Option String)
  | region (children : List Child)
  | group (children : List Child)

def Child.lower : Child → Item
  | .use n => .use n
  | .send f s r k => .send f s r k
  | .offer n => .offer n

def describeChild : Item → Child
  | .use n => .use n
  | .bind f (.read s r k) => .send f s r k
  | .bind n .self => .offer n

def Form.lower : Form → Decl
  | .fold i c => .fold i c
  | .single t => .single t
  | .own t m ds w xs l => .own t m ds w (xs.map Child.lower) l
  | .region xs => .region (xs.map Child.lower)
  | .group xs => .group (xs.map Child.lower)

def describe : Decl → Form
  | .contract i (.reduce c) => .fold i c
  | .contract t .resolve => .single t
  | .compose none xs => .group (xs.map describeChild)
  | .compose (some .unit) xs => .region (xs.map describeChild)
  | .compose (some (.host t m ds w l)) xs => .own t m ds w (xs.map describeChild) l

theorem surface_roundtrip (d : Form) : describe d.lower = d := by
  have h : describeChild ∘ Child.lower = id := by funext x; cases x <;> rfl
  cases d <;> simp [Form.lower, Decl.fold, Decl.single, Decl.own, Decl.region,
    Decl.group, describe, List.map_map, h]

theorem core_roundtrip (d : Decl) : (describe d).lower = d := by
  have h : Child.lower ∘ describeChild = id := by
    funext x
    rcases x with _ | ⟨_, _ | _⟩ <;> rfl
  cases d using Decl.byForm <;> simp [Form.lower, Decl.fold, Decl.single, Decl.own,
    Decl.region, Decl.group, describe, List.map_map, h]

/-- Covers arbitrary observers of the entire program, including checking,
linking and code generation. Names, order and repeated references survive. -/
theorem observe_roundtrip (p : Program) (observe : Program → α) :
    observe (p.map fun (n,d) => (n,(describe d).lower)) = observe p := by
  simp [core_roundtrip]

/-- A head-only observation cannot distinguish a singleton from two
identical providers. No decoder of that observation implements a service. -/
theorem first_insufficient (x : α) :
    ¬ ∃ decode : Option α → Resolution α, ∀ xs : List α,
      decode (Prelude.first.eval xs) = Prelude.resolve xs := by
  rintro ⟨decode, h⟩
  have a : decode (some x) = .ready x := h [x]
  have b : decode (some x) = .conflict x x [] := h [x,x]
  cases a.symm.trans b

open Laws

/-- Interpret one composition after planning. The caller supplies transitive
captures and the demands for each child, in traversal order. -/
def demands (name : String) (captures : List String → List String)
    (children : Item → List Demand) : Decl → List Demand
  | .contract .. => []
  | .compose mount xs =>
    let roots := xs.flatMap children
    match mount with
    | none => roots
    | some .unit => ⟨name, []⟩ :: roots
    | some (.host _ _ deps ..) => ⟨name, captures deps⟩ :: roots

theorem group_append (n : String) (deps : List String → List String)
    (read : Item → List Demand) (xs ys : List Item) :
    demands n deps read (.group (xs ++ ys)) =
      demands n deps read (.group xs) ++ demands n deps read (.group ys) :=
  List.flatMap_append

theorem slot_retained (m : RegistryModel α) (old : Published α) (v : α)
    (name : String) (id : Nat) (was : old.birth name = some id)
    (deps : List String → List String) (read : Item → List Demand)
    (replacement : List Item) (others : List Demand) :
    (m.settle old (.ok ⟨demands name deps read (.region replacement) ++ others, v⟩)).birth name =
      some id :=
  m.replace old ⟨name, []⟩ (replacement.flatMap read) others v name id was (.inl rfl)

theorem empty_slot_ne_group (n : String) (deps : List String → List String)
    (read : Item → List Demand) :
    liveKeys (demands n deps read (.region [])) ≠ liveKeys (demands n deps read (.group [])) := by
  intro eq
  have h : n ∈ liveKeys (demands n deps read (.region [])) :=
    (reachable _ _).2 ⟨⟨n, []⟩, by simp [demands], .inr rfl⟩
  rw [eq, reachable] at h
  simp [demands] at h

end Plankton.Algebra
