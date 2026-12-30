import LocalEquivalence
import Checkpoint
import CleanupOrder

namespace Plankton.Unified
open Laws Independence CleanupOrder Acquisition.Checkpoint

variable {α : Type} {deps : CleanupOrder.Edges}

/-- One owner replacement site. Definition selection and resource identity
are separate. Multiple definitions can request the same instance. Captures
are fixed for an instance, so changing them requires a new id. -/
structure Site (α : Type) where
  graph : Planning.Graph
  children : Nat → List Nat
  fuel : Nat
  initial : Env
  pre : Query Result
  active : List Nat
  frames : List Frame
  resources : Nat → List Nat
  captures : CleanupOrder.Edges
  emit : Nat → Rows α
  accept : List Nat → Bool := fun _ => true

/-- Successful constructors, in dependency-first order. -/
structure Built (deps : CleanupOrder.Edges) where
  ids : List Nat
  valid : Acquired deps ids

def empty : Built deps := ⟨[], by constructor <;> simp⟩

def demands (b : Built deps) : List Demand :=
  b.ids.map fun x => ⟨x.repr, []⟩

theorem member (b : Built deps) (x : Nat) :
    x.repr ∈ liveKeys (demands b) ↔ x ∈ b.ids := by
  rw [reachable]
  constructor
  · rintro ⟨d,hd,h⟩
    obtain ⟨y,hy,rfl⟩ := List.mem_map.mp hd
    simp [Nat.repr_inj] at h
    exact h.symm ▸ hy
  · exact fun h => ⟨_,List.mem_map.mpr ⟨x,h,rfl⟩,Or.inr rfl⟩

/-- Planning errors occur before construction. A rejected host draft or
duplicate handle can leave a complete provisional set to unwind. -/
structure Draft (α : Type) (deps : CleanupOrder.Edges) where
  built : Built deps
  tape : Option { t : Change.Tape α // Change.roots t.entries = demands built }

def prepare (s : Site α) : Result → Draft α s.captures
  | .error _ => ⟨empty, none⟩
  | .ok defs =>
    let g := Lifecycle.releaseGraph (s.captures.map Prod.swap)
    match h : Planning.walk g s.fuel (defs.flatMap s.resources) [] [] with
    | .error _ => ⟨empty, none⟩
    | .ok done =>
      let b : Built s.captures := ⟨_, acquiredFromPlanner (Planning.planned h)⟩
      let rows := defs.flatMap s.emit
      if accepted : s.accept defs = true ∧ (rows.map Prod.fst).Nodup then
        ⟨b, some ⟨⟨Change.pack (demands b) rows, by simpa using accepted.2⟩, by simp⟩⟩
      else ⟨b, none⟩

/-- The mounted resources must agree with the observable generations. -/
def reference (log : List (Change.Batch α)) := Change.replay Change.empty log

structure World (α : Type) (deps : CleanupOrder.Edges) where
  log : List (Change.Batch α)
  mounted : Built deps
  aligned : ∀ x : Nat, (reference log).birth x.repr ≠ none ↔ x ∈ mounted.ids

def start : World α deps := ⟨[], empty, by intro x; simp [reference, Change.replay,
  Change.empty, empty]⟩

theorem append (log : List (Change.Batch α)) (b : Change.Batch α) :
    reference (log ++ [b]) = Change.step (reference log) b := by
  exact Change.append_log Change.empty log [b]

def settle (w : World α deps) (d : Draft α deps) : World α deps :=
  match d.tape with
  | none => ⟨w.log ++ [.error "rejected"], w.mounted, by
      intro x
      rw [append]
      exact w.aligned x⟩
  | some ⟨t,h⟩ =>
    ⟨w.log ++ [Change.replace (reference w.log).value t.entries], d.built, by
      intro x
      rw [append, Change.step, Change.stage_replace]
      simp [Change.advance, h, member]⟩


/-- Unmounted consumers must not constrain cleanup of a live dependency. -/
def mountedEdges (b : Built deps) := deps.filter fun e => b.ids.contains e.1

theorem restrictPath (b : Built deps) {x y : Nat} (h : Needs deps x y)
    (live : x ∈ b.ids) : Needs (mountedEdges b) x y := by
  induction h with
  | direct e => exact .direct (List.mem_filter.mpr ⟨e, by simpa using live⟩)
  | chain p _ ih jh => exact .chain (ih live) (jh (b.valid.closed.path p live))

/-- The same subtraction handles successful retirement and abort. -/
def release (fromSet keep : Built deps) := retiring fromSet.ids.reverse keep.ids

theorem protectedPath (src dst : Built deps) {x y : Nat} {pre post : List Nat}
    (p : Needs deps x y) (cut : release src dst = pre ++ x :: post) :
    y ∉ pre ∧ (y ∈ dst.ids ∨ y ∈ post) := by
  have sub : mountedEdges src ⊆ deps := fun _ h => (List.mem_filter.mp h).1
  have ready : Acquired (mountedEdges src) src.ids :=
    ⟨src.valid.unique, fun a b e => src.valid.ready a b (sub e)⟩
  have ordered := ready.reverse (by
    intro a b e
    simpa using (List.mem_filter.mp e).2)
  have live : Closed (mountedEdges src) src.ids.reverse := by
    simpa [Closed] using ready.closed
  have stable : Closed (mountedEdges src) dst.ids :=
    fun a b e => dst.valid.closed a b (sub e)
  have hx : x ∈ release src dst := by rw [cut]; simp
  exact outlives ordered live stable
    (restrictPath src p (List.mem_reverse.mp (List.mem_filter.mp hx).1)) cut

def source (w : World α deps) (d : Draft α deps) :=
  if d.tape.isSome then w.mounted else d.built

def cleanup (w : World α deps) (d : Draft α deps) :=
  release (source w d) (settle w d).mounted

theorem lifecycleQueue (w : World α deps) (d : Draft α deps) :
    cleanup w d = queue d.tape.isSome w.mounted.ids.reverse d.built.ids.reverse := by
  unfold cleanup source settle
  cases d.tape <;> simp [release, retiring, queue, Lifecycle.applies]

def Atomic (w : World α deps) (d : Draft α deps) (next : Change.State α) : Prop :=
  match d.tape with
  | none => next = reference w.log
  | some t => next = Change.advance (reference w.log) t.val

theorem atomic (w : World α deps) (d : Draft α deps) :
    Atomic w d (reference (settle w d).log) := by
  unfold Atomic settle
  cases d.tape with
  | none => simp [append, Change.step, Change.stage]
  | some t => simp [append, Change.step, Change.stage_replace]


def cached (log : List (Change.Batch α)) :=
  let c := Incremental.interpret Incremental.init log
  (c.revision, binding (Change.current c.tape), c.read, c.birth)

def localView (log : List (Change.Batch α)) :=
  Local.observe (Local.replay Local.empty (Local.compile Change.empty log))

def full (s : Site α) (roots : List Nat) : Result :=
  let edit := acquire s.graph s.children s.fuel s.active (.visit roots)
  let tail := resume s.graph s.children s.fuel s.frames
  ((sequence s.graph s.pre (sequence s.graph edit tail)).run s.initial).2

def fast (s : Site α) (base : List Nat) (changes : List (List Nat)) :=
  let edits := changes.map fun roots => acquire s.graph s.children s.fuel s.active (.visit roots)
  let q := resume s.graph s.children s.fuel s.frames
  (history s.graph (extend s.graph s.initial base) q none edits).map (prepend base)

def run (s : Site α) (rs : List Result) : World α s.captures :=
  rs.foldl (fun w r => settle w (prepare s r)) start

/-- A whole-history statement with a distinguished last edit. Quantifying
over every prefix exposes intermediate publications, including failures. -/
theorem unified (s : Site α) (base : List Nat)
    (ready : (s.pre.run s.initial).2 = .ok base)
    (changes : List (List Nat)) (roots : List Nat) :
    let rs := fast s base (changes ++ [roots])
    let w := run s (changes.map (full s))
    let d := prepare s (full s roots)
    let next := run s rs
    let final := reference next.log
    rs = changes.map (full s) ++ [full s roots] ∧
    next = settle w d ∧
    cached next.log = Local.visible final ∧
    localView next.log = Local.visible final ∧
    Atomic w d final ∧
    cleanup w d = queue d.tape.isSome w.mounted.ids.reverse d.built.ids.reverse ∧
    (cleanup w d).Nodup ∧
    (∀ x : Nat, x ∈ cleanup w d ↔
      x ∈ (source w d).ids ∧ final.birth x.repr = none) ∧
    (∀ x y pre post, Needs s.captures x y → cleanup w d = pre ++ x :: post →
      y ∉ pre ∧ (final.birth y.repr ≠ none ∨ y ∈ post)) := by
  have same : fast s base (changes ++ [roots]) = changes.map (full s) ++ [full s roots] := by
    unfold fast
    rw [resume_equivalent s.graph s.children s.fuel s.initial s.pre base ready]
    simp only [List.map_append, List.map_cons, List.map_nil, List.map_map]
    rfl
  let w := run s (changes.map (full s))
  let d := prepare s (full s roots)
  have eq : run s (fast s base (changes ++ [roots])) = settle w d := by
    rw [same, run, List.foldl_append]
    rfl
  dsimp only
  refine ⟨same, eq, ?_⟩
  rw [eq]
  let n := settle w d
  refine ⟨(Local.incremental_exact n.log).symm.trans (Local.replay_exact n.log),
    Local.replay_exact n.log, atomic w d, lifecycleQueue w d, ?_, ?_, ?_⟩
  · exact List.Pairwise.filter _ (List.pairwise_reverse.mpr
      (List.Pairwise.imp (fun h => Ne.symm h) (source w d).valid.unique))
  · intro x
    have h := not_congr (n.aligned x)
    simp at h
    change x ∈ release (source w d) n.mounted ↔ x ∈ (source w d).ids ∧ (reference n.log).birth x.repr = none
    simp [release, retiring, h]
  · intro x y pre post p cut
    rw [n.aligned y]
    exact protectedPath (source w d) n.mounted p cut

end Plankton.Unified
