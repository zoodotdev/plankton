import Incremental

namespace Plankton.Ordered
open Change Incremental

/-- One splice reads both slices from the same draft. The two outputs
are the replacement sequence and the entries that invalidate caches. -/
structure Slices (X N : Type) where
  take : X → N → X
  drop : X → N → X
  append : X → X → X

def splice {X N} (s : Slices X N) (xs : X) (offset remove : N) (insert : X) :=
  let tail := s.drop xs offset
  (s.append (s.take xs offset) (s.append insert (s.drop tail remove)),
   s.append (s.take tail remove) insert)

variable {α : Type}

def step (d : List α × List α) (e : Splice α) :=
  let (xs, touched) := splice ⟨fun xs i => xs.take i, fun xs i => xs.drop i, List.append⟩
    d.1 e.offset e.remove e.insert
  (xs, d.2 ++ touched)

theorem fold_exact (xs dirty : List α) (es : List (Splice α)) :
    es.foldl step (xs,dirty) = ((prepare xs es).1, dirty ++ (prepare xs es).2) := by
  induction es generalizing xs dirty with
  | nil => simp [prepare]
  | cons e es ih =>
    change es.foldl step (edit xs e, dirty ++ ((xs.drop e.offset).take e.remove ++ e.insert)) = _
    rw [ih]
    simp [prepare, List.append_assoc]

/-- Only the final live set and the previous publication decide identity.
A removal followed by reinsertion in one draft preserves the old birth. -/
inductive Birth where
  | erase | retain | create

def birth (live present : Bool) : Birth :=
  if live then (if present then .retain else .create) else .erase

def Birth.apply (prior : Option Nat) (revision : Nat) : Birth → Option Nat
  | .erase => none
  | .retain => prior
  | .create => some (revision + 1)

theorem birth_exact (s : Change.State α) (t : Change.Tape α) (k : String) :
    (birth (decide (k ∈ Laws.liveKeys (roots t.entries))) (s.birth k).isSome).apply
      (s.birth k) s.revision = (Change.advance s t).birth k := by
  by_cases h : k ∈ Laws.liveKeys (roots t.entries) <;>
    cases prior : s.birth k <;> simp [Change.advance, h, prior, birth, Birth.apply]

/-- A batch may fail before staging. Only validation of the final draft
can supply a checked tape to the two refresh operations. -/
structure Runtime where
  State : Type
  Request : Type
  Edits : Type
  Edit : Type
  Draft : Type
  Checked : Type
  Dirty : Type
  Facets : Type
  Births : Type
  Result : Type
  submit : Request → (Unit → Result) → (Unit → Result) → (Edits → Result) → Result
  bump : State → Result
  start : State → Draft
  step : Draft → Edit → Draft
  fold : Edits → (Draft → Edit → Draft) → Draft → Draft
  validate : Draft → (Unit → Result) → (Checked → Dirty → Result) → Result
  facets : State → Checked → Dirty → Facets
  births : State → Checked → Dirty → Births
  publish : State → Edits → Checked → Dirty → Facets → Births → Result
  reject : State → Result

def transaction (r : Runtime) (s : r.State) (b : r.Request) : r.Result :=
  let abort := fun _ : Unit => r.reject s
  r.submit b abort (fun _ => r.bump s) fun edits =>
    r.validate (r.fold edits r.step (r.start s)) abort fun t w =>
      r.publish s edits t w (r.facets s t w) (r.births s t w)

abbrev model (α : Type) : Runtime where
  State := Cache α
  Request := Batch α
  Edits := List (Splice (Entry α))
  Edit := Splice (Entry α)
  Draft := List (Entry α) × List (Entry α)
  Checked := Change.Tape α
  Dirty := Work
  Facets := Table (List α)
  Births := Table Nat
  Result := Cache α × Work
  submit b no bump yes := match b with
    | .error _ => no ()
    | .ok [] => bump ()
    | .ok es => yes es
  bump s := ({s with revision := s.revision+1},{})
  start s := (s.tape.entries, [])
  step := Ordered.step
  fold es f d := es.foldl f d
  validate d no yes := match makeTape d.1 with
    | .error _ => no ()
    | .ok t => yes t (affected d.2)
  facets s t w := (commit s t w).facets
  births s t w := (commit s t w).births
  publish s _ t w f b := (⟨s.revision+1,t,f,b⟩,w)
  reject s := (s,{})

theorem transaction_exact (s : Cache α) (b : Batch α) :
    transaction (model α) s b = execute s b := by
  cases b with
  | error => rfl
  | ok es =>
    cases es with
    | nil => rfl
    | cons e es =>
      rw [execute_ok]
      simp only [transaction, model, fold_exact, List.nil_append, runEdits]
      cases makeTape (prepare s.tape.entries (e :: es)).1 <;> rfl

theorem replay_exact (log : List (Batch α)) :
    observe (log.foldl (fun s b => (transaction (model α) s b).1) init) =
      Change.observe (replay empty log) := by
  simp only [transaction_exact]
  exact Incremental.replay_exact log

end Plankton.Ordered
