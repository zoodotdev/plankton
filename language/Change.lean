import Independence

namespace Plankton.Change
open Laws Independence

variable {α β : Type}

/-- Positions count entries in the draft produced by preceding edits.
Take and drop saturate at the end, so inserting beyond the end appends. -/
structure Splice (α : Type) where
  offset : Nat
  remove : Nat
  insert : List α

def edit (xs : List α) (e : Splice α) :=
  xs.take e.offset ++ (e.insert ++ (xs.drop e.offset).drop e.remove)

def applyEdits (xs : List α) (es : List (Splice α)) := es.foldl edit xs

theorem append_edits (xs : List α) (a b : List (Splice α)) :
    applyEdits xs (a ++ b) = applyEdits (applyEdits xs a) b := List.foldl_append

/-- A consumer of a filtered view needs only the projected splice.
The offset and deletion count are measured in surviving entries. -/
def project (f : α → Option β) (xs : List α) (e : Splice α) : Splice β :=
  ⟨((xs.take e.offset).filterMap f).length,
   (((xs.drop e.offset).take e.remove).filterMap f).length,
   e.insert.filterMap f⟩

theorem project_exact (f : α → Option β) (xs : List α) (e : Splice α) :
    edit (xs.filterMap f) (project f xs e) = (edit xs e).filterMap f := by
  have split : xs.filterMap f = (xs.take e.offset).filterMap f ++
      (((xs.drop e.offset).take e.remove).filterMap f ++
        ((xs.drop e.offset).drop e.remove).filterMap f) := by
    rw [← List.filterMap_append, List.take_append_drop, ← List.filterMap_append,
        List.take_append_drop]
  unfold edit project
  rw [split]
  simp only [List.take_left, List.drop_left, List.filterMap_append]

def projectEdits (f : α → Option β) (xs : List α) :
    List (Splice α) → List (Splice β)
  | [] => []
  | e :: es => project f xs e :: projectEdits f (edit xs e) es

theorem project_edits_exact (f : α → Option β) (xs : List α) (es : List (Splice α)) :
    applyEdits (xs.filterMap f) (projectEdits f xs es) =
      (applyEdits xs es).filterMap f := by
  induction es generalizing xs with
  | nil => rfl
  | cons e es ih =>
    simp only [projectEdits, applyEdits, List.foldl_cons, project_exact]
    exact ih (edit xs e)

/-- One ordered sequence after planning and sampling. Occurrence handles
identify contributions, while owner keys may appear in multiple demands. -/
inductive Entry (α : Type) where
  | owner (d : Demand)
  | contribution (row : Nat × Route α)

def roots (xs : List (Entry α)) := xs.filterMap fun
  | .owner d => some d
  | _ => none

def rows (xs : List (Entry α)) : Rows α := xs.filterMap fun
  | .contribution row => some row
  | _ => none

structure Tape (α : Type) where
  entries : List (Entry α)
  unique : ((rows entries).map Prod.fst).Nodup

/-- Only final drafts must have distinct handles. Host failure discards
the entire draft, including changes to both contributions and membership. -/
abbrev Batch (α : Type) := Except String (List (Splice (Entry α)))

def makeTape (xs : List (Entry α)) : Except String (Tape α) :=
  if h : ((rows xs).map Prod.fst).Nodup then .ok ⟨xs, h⟩
  else .error "duplicate occurrence"

def stage (t : Tape α) : Batch α → Except String (Tape α)
  | .error msg => .error msg
  | .ok edits => makeTape (applyEdits t.entries edits)

abbrev State (α : Type) := Published (Tape α)

def empty : State α := ⟨0, fun _ => none, ⟨[], by simp [rows]⟩⟩

def advance (s : State α) (t : Tape α) : State α :=
  ⟨s.revision + 1, fun key =>
    if key ∈ liveKeys (roots t.entries) then some (s.birth key |>.getD (s.revision + 1))
    else none, t⟩

def step (s : State α) (batch : Batch α) : State α :=
  match stage s.value batch with
  | .error _ => s
  | .ok t => advance s t

def replay (s : State α) (log : List (Batch α)) := log.foldl step s

theorem append_log (s : State α) (a b : List (Batch α)) :
    replay s (a ++ b) = replay (replay s a) b := List.foldl_append

theorem rollback (s : State α) (batch : Batch α) (msg : String)
    (failed : stage s.value batch = .error msg) : step s batch = s := by
  simp [step, failed]

/-- Local optimization rule. Within one publication the final draft
determines every observation, including whether validation succeeds. -/
theorem same_draft (s : State α) (a b : List (Splice (Entry α)))
    (h : applyEdits s.value.entries a = applyEdits s.value.entries b) :
    step s (.ok a) = step s (.ok b) := by
  simp only [step, stage, h]

/-- Interpret a change log as ordinary registry drafts, preserving failures. -/
def drafts (t : Tape α) : List (Batch α) → List (Except String (Draft (Rows α)))
  | [] => []
  | b :: bs => match stage t b with
    | .error msg => .error msg :: drafts t bs
    | .ok next => .ok ⟨roots next.entries, rows next.entries⟩ :: drafts next bs

def snapshot (s : State α) : Published (Rows α) :=
  ⟨s.revision, s.birth, rows s.value.entries⟩

theorem registry_exact (m : RegistryModel (Rows α)) (s : State α) (log : List (Batch α)) :
    snapshot (replay s log) = (drafts s.value log).foldl m.settle (snapshot s) := by
  induction log generalizing s with
  | nil => rfl
  | cons b bs ih =>
    change snapshot (replay (step s b) bs) = _
    rw [ih]
    cases h : stage s.value b with
    | error msg => simp [step, drafts, h, m.rollback]
    | ok t => simp only [step, drafts, h, List.foldl_cons, m.commit]; rfl

/-- The inverse translation uses one full-width splice per snapshot.
It witnesses expressiveness, without assuming a minimal edit script. -/
def pack (ds : List Demand) (rs : Rows α) :=
  (ds.map Entry.owner : List (Entry α)) ++ rs.map Entry.contribution

@[simp] theorem pack_roots (ds : List Demand) (rs : Rows α) : roots (pack ds rs) = ds := by
  simp [roots, pack, List.filterMap_map, Function.comp_def]

@[simp] theorem pack_rows (ds : List Demand) (rs : Rows α) : rows (pack ds rs) = rs := by
  simp [rows, pack, List.filterMap_map, Function.comp_def]

def replace (t : Tape α) (xs : List (Entry α)) : Batch α :=
  .ok [⟨0, t.entries.length, xs⟩]

theorem stage_replace (t next : Tape α) :
    stage t (replace t next.entries) = .ok next := by
  cases next with
  | mk xs unique => simp [stage, makeTape, replace, applyEdits, edit, unique]

/-- Every sequence of well-formed published tapes is expressible. -/
def encode (t : Tape α) : List (Tape α) → List (Batch α)
  | [] => []
  | next :: rest => replace t next.entries :: encode next rest

theorem encode_exact (s : State α) (ts : List (Tape α)) :
    replay s (encode s.value ts) = ts.foldl advance s := by
  induction ts generalizing s with
  | nil => rfl
  | cons t ts ih =>
    change replay (step s (replace s.value t.entries)) (encode t ts) = _
    rw [step, stage_replace]
    exact ih (advance s t)

private def clock (s : State α) : Published Unit := ⟨s.revision, s.birth, ()⟩

private theorem clock_exact (s : State α) (ts : List (Tape α)) :
    clock (ts.foldl advance s) =
      (ts.map (fun t => roots t.entries)).foldl
        (fun old ds => publish old ⟨ds, ()⟩) (clock s) := by
  induction ts generalizing s with
  | nil => rfl
  | cons t ts ih => exact ih (advance s t)

private theorem revision_exact (s : State α) (ts : List (Tape α)) :
    (ts.foldl advance s).revision = s.revision + ts.length := by
  induction ts generalizing s with
  | nil => rfl
  | cons t ts ih =>
    rw [List.foldl_cons, ih, List.length_cons]
    simp only [advance]
    omega

def current (t : Tape α) : Scene α :=
  { roots := roots t.entries, rows := rows t.entries, unique := t.unique }

def observe (s : State α) :=
  let scene := current s.value
  ((s.revision, scene.roots, scene.rows.map Prod.fst), binding scene, aggregation scene, s.birth)

def prior (ds : List Demand) : Tape α := ⟨pack ds [], by simp⟩

def finalTape (s : Scene α) : Tape α := ⟨pack s.roots s.rows, by simpa using s.unique⟩

/-- Earlier contributions are unobserved in a Scene. Their owner demands
still matter for the birth revision, even across a gap. -/
def ofScene (s : Scene α) :=
  encode empty.value (s.previous.map prior ++ [finalTape s])

theorem scene_exact (s : Scene α) :
    observe (replay empty (ofScene s)) =
      (composition s, binding s, aggregation s, identity s) := by
  let ts := s.previous.map (prior (α := α)) ++ [finalTape s]
  have stamp : (ts.foldl advance empty).birth = identity s := by
    have h := congrArg Published.birth (clock_exact empty ts)
    have frames : ts.map (fun t => roots t.entries) = history s := by
      simp [ts, prior, finalTape, history, Function.comp_def]
    rw [frames] at h
    exact h
  have last : (ts.foldl advance empty).value = finalTape s := by
    simp [ts, List.foldl_append, advance]
  have rev : (ts.foldl advance empty).revision = s.previous.length + 1 := by
    rw [revision_exact]
    simp [ts, empty]
  have same : current (finalTape s) = { s with previous := [] } := by
    simp [current, finalTape]
  unfold ofScene
  rw [encode_exact]
  change observe (ts.foldl advance empty) = _
  unfold observe
  rw [stamp, last, rev, same]
  rfl

/-- Project before selection. A shadowed contribution must remain available
when a later edit removes its higher-priority competitor. -/
def atToken (token : String) : Entry α → Option (Input α)
  | .owner _ => none
  | .contribution (_, t, input) => if t = token then some input else none

theorem facet_exact (f : FacetModel α) (old : f.State) (token : String)
    (t next : Tape α) (es : List (Splice (Entry α)))
    (accepted : stage t (.ok es) = .ok next) :
    let pick := atToken (α := α) token
    let inputs := applyEdits (t.entries.filterMap pick) (projectEdits pick t.entries es)
    f.read (f.publish old inputs) = aggregation (current next) token := by
  have h : applyEdits t.entries es = next.entries := by
    simp only [stage, makeTape] at accepted
    split at accepted <;> cases accepted
    rfl
  have routes (xs : List (Entry α)) :
      xs.filterMap (atToken token) =
      ((rows xs).map Prod.snd).filterMap (fun (t, x) => if t = token then some x else none) := by
    induction xs with
    | nil => rfl
    | cons e xs ih =>
      cases e with
      | owner => exact ih
      | contribution row =>
        obtain ⟨i, t, x⟩ := row
        by_cases eq : t = token <;> simp [atToken, rows, eq] at ih ⊢ <;> exact ih
  simp only [f.publishLaw, project_edits_exact, h]
  rw [routes]
  rfl

end Plankton.Change
