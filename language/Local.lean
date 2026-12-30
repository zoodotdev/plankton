import Splice
import Independence

namespace Plankton.Local
open Laws Independence

/-! The post-planning model. Positions are local to one facet. Only a
publication, never a position, couples facets and ownership. -/

variable {α : Type}

/-- The planner has already expanded transitive captures. Each demand is
one root with outgoing edges. Repeated demands count, enumeration does not. -/
def Graph := Quot (@List.Perm Demand)

def graph (ds : List Demand) : Graph := Quot.mk _ ds

def live (g : Graph) (k : String) : Bool :=
  Quot.lift (fun ds => decide (k ∈ liveKeys ds)) (by
    intro ds es h
    have iff : k ∈ liveKeys ds ↔ k ∈ liveKeys es := by
      simp only [reachable, h.mem_iff]
    simp [iff]) g

@[simp] theorem live_graph (ds : List Demand) (k : String) :
    live (graph ds) k = true ↔ k ∈ liveKeys ds := by
  change decide _ = true ↔ _
  simp

/-- Each facet has its own order, including shadowed occurrences. A finite
directory lets the interpreter reject duplicate handles across facets. -/
abbrev Item (α : Type) := Nat × Input α

structure Layout (α : Type) where
  names : List String
  bucket : String → List (Item α)
  owners : Graph

def Layout.get (a : Layout α) (k : String) := if k ∈ a.names then a.bucket k else []

def distinct : List String → List String
  | [] => []
  | k :: ks => k :: (distinct ks).filter (· != k)

@[simp] theorem mem_distinct (k : String) (ks : List String) :
    k ∈ distinct ks ↔ k ∈ ks := by
  induction ks with
  | nil => simp [distinct]
  | cons x xs ih => by_cases h : k = x <;> simp [distinct, ih, h]

theorem nodup_distinct (ks : List String) : (distinct ks).Nodup := by
  induction ks with
  | nil => simp [distinct]
  | cons k ks ih => exact List.nodup_cons.mpr ⟨by simp, ih.filter _⟩

def Layout.handles (a : Layout α) :=
  (distinct a.names).flatMap fun k => (a.get k).map Prod.fst

def Layout.read (a : Layout α) (k : String) :=
  (effective ((a.get k).map Prod.snd)).map Input.value

def Layout.bind (a : Layout α) (id : Nat) : Option (Route α) :=
  (distinct a.names).findSome? fun k => ((a.get k).lookup id).map (k, ·)

structure Valid (α : Type) where
  layout : Layout α
  unique : layout.handles.Nodup

abbrev State (α : Type) := Published (Valid α)

def empty : State α := ⟨0, fun _ => none, ⟨⟨[], fun _ => [], graph []⟩, by simp [Layout.handles, distinct]⟩⟩

/-- A patch supplies programs only for named facets. Other facets survive.
The optional graph replaces the demands atomically with these edits. -/
structure Patch (α : Type) where
  names : List String := []
  edits : String → List (Change.Splice (Item α)) := fun _ => []
  owners : Option Graph := none

abbrev Batch (α : Type) := Except String (Patch α)

private theorem tabulate (f : String → List (Item α)) (ks : List String)
    (k : String) (h : k ∈ ks) :
    (ks.map fun t => (t,f t)).lookup k = some (f k) := by
  induction ks with
  | nil => contradiction
  | cons t ts ih =>
    by_cases same : k = t
    · subst k; simp
    · have ne : (k == t) = false := by simp [same]
      simpa only [List.map_cons, List.lookup_cons, ne] using
        ih ((List.mem_cons.mp h).resolve_left same)

private def updated (a : Layout α) (p : Patch α) (k : String) :=
  if k ∈ p.names then Change.applyEdits (a.get k) (p.edits k) else a.get k

/-- Materialize the directory before publication so the resulting snapshot
does not retain the patch or the history of snapshots it was built from. -/
def prepare (a : Layout α) (p : Patch α) : Layout α :=
  let names := distinct (p.names ++ a.names)
  let table := names.map fun k => (k, updated a p k)
  ⟨names, fun k => (table.lookup k).getD [], p.owners.getD a.owners⟩

@[simp] theorem prepare_get (a : Layout α) (p : Patch α) (k : String) :
    (prepare a p).get k =
      if k ∈ p.names then Change.applyEdits (a.get k) (p.edits k) else a.get k := by
  by_cases h : k ∈ distinct (p.names ++ a.names)
  · simp only [Layout.get, prepare, ite_eq_left h, tabulate _ _ k h]
    rfl
  · simp at h
    simp [prepare, Layout.get, h]

def publish (s : State α) (a : Layout α) : State α :=
  if h : a.handles.Nodup then
    ⟨s.revision + 1, fun k =>
      if live a.owners k then some ((s.birth k).getD (s.revision + 1)) else none, ⟨a,h⟩⟩
  else s

def step (s : State α) : Batch α → State α
  | .error _ => s
  | .ok p => publish s (prepare s.value.layout p)

def replay (s : State α) (log : List (Batch α)) := log.foldl step s

def observe (s : State α) :=
  (s.revision, s.value.layout.bind, s.value.layout.read, s.birth)

end Plankton.Local
