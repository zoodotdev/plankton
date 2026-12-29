import Lifecycle

namespace Plankton.Machine
open Lifecycle

/-- A snapshot stores values. Managed instances may also run external effects. -/
inductive Mode where
  | snapshot | managed
  deriving Repr, DecidableEq

/-- Release has one meaning and two possible input lists, each in disposal order. -/
inductive Pool where
  | retired | provisional
  deriving Repr, DecidableEq

/-- An instruction denotes a host operation over a batch of owners. Create is
invoked incrementally as traversal reveals children. Release includes stopping
any installed effect. The mode index rules out hooks on snapshot platforms. -/
inductive Instruction : Mode → Type where
  | create : Instruction m
  | publish : Instruction m
  | start : Instruction .managed
  | release (pool : Pool) : Instruction .managed
  deriving Repr

inductive Op where
  | create | publish | start | release
  deriving Repr, DecidableEq

def opcode : Instruction m → Op
  | .create => .create
  | .publish => .publish
  | .start => .start
  | .release _ => .release

def lower : (m : Mode) → Stage → Option (Instruction m)
  | _, .publish => some .publish
  | .snapshot, _ => none
  | .managed, .retire => some (.release .retired)
  | .managed, .rollback => some (.release .provisional)
  | .managed, .start => some .start

def settle (m : Mode) (success : Bool) :=
  (schedule success).filterMap (lower m)

/-- The host returns a value or fails at create. Only returned instances
enter the provisional set. Reuse and rejection need no platform call. -/
def prepare (m : Mode) (mounted changed : Bool) : Option (Instruction m) :=
  match acquire mounted changed with
  | .create => some .create
  | _ => none

def program (m : Mode) (success : Bool) : List (Instruction m) :=
  (prepare m false false).toList ++ settle m success

def operations (m : Mode) (success : Bool) := (program m success).map opcode

/-- A vocabulary covers both continuations, including a failure after
successfully acquiring a prefix. The resulting set is exact under inclusion. -/
def required (m : Mode) :=
  (operations m true ++ operations m false).eraseDups

def Covers (m : Mode) (ops : List Op) :=
  ∀ success, ∀ op ∈ operations m success, op ∈ ops

theorem least (m : Mode) (ops : List Op) :
    Covers m ops ↔ required m ⊆ ops := by
  constructor
  · intro h op used
    simp only [required, List.mem_eraseDups, List.mem_append] at used
    exact used.elim (h true op) (h false op)
  · intro h success op used
    apply h
    cases success <;> simp [required, used]

theorem indispensable (m : Mode) (op : Op) (used : op ∈ required m) :
    ¬ Covers m ((required m).erase op) := by
  intro h
  have nd : (required m).Nodup := by cases m <;> decide
  exact (List.Nodup.not_mem_erase nd) ((least m _).mp h used)

theorem sizes : required .snapshot = [.create, .publish] ∧
    required .managed = [.create, .publish, .release, .start] := by decide

/-- A per-key trace, including the global publication barrier. -/
def trace (m : Mode) (success old draft : Bool) : List Op :=
  (if draft then (prepare m old false).toList.map opcode else []) ++
    ((actions success old draft).filterMap (lower m)).map opcode

/-- A required operation is witnessed even by some one-key transition.
Incoming and outgoing keys need not coexist in one transition. -/
theorem witnessed (m : Mode) (op : Op) :
    op ∈ required m ↔ ∃ success old draft, op ∈ trace m success old draft := by
  cases m <;> cases op <;> decide

theorem eraseEffects (success old draft : Bool) :
    trace .snapshot success old draft =
      (trace .managed success old draft).filter (fun op => op == .create || op == .publish) := by
  cases success <;> cases old <;> cases draft <;> decide

theorem balanced (old draft : Bool) :
    trace .managed false old draft =
      if draft && !old then [.create, .release] else [] := by
  cases old <;> cases draft <;> decide

theorem publicationCount (m : Mode) (success : Bool) :
    (operations m success).count .publish = if success then 1 else 0 := by
  cases m <;> cases success <;> decide

/-- Read the last published snapshot after an arbitrary history. Host effects
may differ, but only publish replaces the value visible to a reader. -/
def run (m : Mode) (initial : α) (history : List (Bool × α)) : α :=
  history.foldl (fun old (success, draft) =>
    (settle m success).foldl (fun current i =>
      if opcode i == .publish then draft else current) old) initial

theorem historySpec (m : Mode) (history : List (Bool × α)) (initial : α) :
    run m initial history =
      history.foldl (fun old (success, draft) => if success then draft else old) initial := by
  induction history generalizing initial with
  | nil => rfl
  | cons step rest ih =>
    rcases step with ⟨success, draft⟩
    cases m <;> cases success <;> first | exact ih initial | exact ih draft

theorem historyAgreement (history : List (Bool × α)) (initial : α) :
    run .managed initial history = run .snapshot initial history := by
  rw [historySpec, historySpec]

/-- Native code has a synchronous creation site, one publication barrier,
then either settlement work after publication or rollback on prepare failure.
Keeping the barrier separate lets Rust persist its pending future. -/
structure Script (α : Type) where
  create : α
  publish : α
  afterPublish : List α
  rollback : List α

def compile (m : Mode) (emit : Instruction m → α) : Except String (Script α) :=
  match prepare m false false, settle m true with
  | some create, .publish :: rest =>
    .ok ⟨emit create, emit .publish, rest.map emit, (settle m false).map emit⟩
  | _, _ => .error "Expected creation followed by synchronous publication"

/-- Both branches of the staged code preserve the exact instruction order. -/
theorem compileExact (m : Mode) (emit : Instruction m → α) :
    ∃ code, compile m emit = .ok code ∧
      (program m true).map emit = code.create :: code.publish :: code.afterPublish ∧
      (program m false).map emit = code.create :: code.rollback := by
  cases m <;> exact ⟨_, rfl, rfl, rfl⟩

theorem snapshotCode (emit : Instruction .snapshot → α) :
    compile .snapshot emit = .ok ⟨emit .create, emit .publish, [], []⟩ := rfl

end Plankton.Machine
