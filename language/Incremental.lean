import Change

namespace Plankton.Incremental
open Laws Change

variable {α β : Type}

/-- Offsets refer to the evolving draft. Collect removed and inserted entries
as we edit, including entries displaced by earlier edits in this batch. -/
def prepare (xs : List α) : List (Splice α) → List α × List α
  | [] => (xs, [])
  | e :: es =>
    let (next, touched) := prepare (edit xs e) es
    (next, (xs.drop e.offset).take e.remove ++ e.insert ++ touched)

theorem prepare_exact (xs : List α) (es : List (Splice α)) :
    (prepare xs es).1 = applyEdits xs es := by
  induction es generalizing xs with
  | nil => rfl
  | cons e es ih => exact ih (edit xs e)

theorem untouched (f : α → Option β) (xs : List α) (es : List (Splice α))
    (clean : (prepare xs es).2.filterMap f = []) :
    (prepare xs es).1.filterMap f = xs.filterMap f := by
  induction es generalizing xs with
  | nil => rfl
  | cons e es ih =>
    simp only [prepare, List.filterMap_append, List.append_eq_nil_iff] at clean
    change (prepare (edit xs e) es).1.filterMap f = _
    rw [ih _ clean.2, ← project_exact]
    simp [project, clean.1.1, clean.1.2, edit]

def tokens (xs : List (Entry α)) := (rows xs).map (fun row => row.2.1) |>.eraseDups

private theorem clean_token (xs : List (Entry α)) (k : String) (h : k ∉ tokens xs) :
    xs.filterMap (atToken k) = [] := by
  apply List.filterMap_eq_nil_iff.mpr
  rintro (d | ⟨i, t, x⟩) mem
  · rfl
  · have ne : t ≠ k := by
      rintro rfl
      exact h (List.mem_eraseDups.mpr (List.mem_map.mpr
        ⟨(i,t,x), List.mem_filterMap.mpr ⟨_,mem,rfl⟩, rfl⟩))
    simp [atToken, ne]

def mentions (k : String) : Entry α → Option Unit
  | .owner d => if k ∈ d.captures ∨ k = d.owner then some () else none
  | _ => none

theorem absent (xs : List (Entry α)) (k : String) :
    k ∉ liveKeys (roots xs) ↔ xs.filterMap (mentions k) = [] := by
  rw [reachable, List.filterMap_eq_nil_iff]
  constructor
  · intro h
    rintro (d | row) mem
    · have no : ¬ (k ∈ d.captures ∨ k = d.owner) :=
        fun yes => h ⟨d, List.mem_filterMap.mpr ⟨_, mem, rfl⟩, yes⟩
      simp [mentions, no]
    · rfl
  · rintro h ⟨d, mem, yes⟩
    obtain ⟨e, he, eq⟩ := List.mem_filterMap.mp mem
    cases e with
    | contribution => contradiction
    | owner owner =>
      have same : owner = d := Option.some.inj eq
      subst owner
      simpa [mentions, yes] using h (.owner d) he

abbrev Table (β : Type) := Std.HashMap String β

/-- One write per distinct dirty key. Empty buckets must leave the map. -/
private def refresh (next : String → Option β) (old : Table β) (keys : List String) :=
  keys.foldl (fun acc k => match next k with
    | none => acc.erase k
    | some v => acc.insert k v) old

private theorem refresh_read (next : String → Option β) (old : Table β)
    (keys : List String) (k : String) :
    (refresh next old keys)[k]? = if k ∈ keys then next k else old[k]? := by
  induction keys generalizing old with
  | nil => simp [refresh]
  | cons a keys ih =>
    unfold refresh at *
    rw [List.foldl_cons, ih]
    by_cases mem : k ∈ keys
    · simp [mem]
    · cases h : next a <;> by_cases eq : a = k <;> simp_all [Ne.symm, Std.HashMap.getElem?_insert, Std.HashMap.getElem?_erase]

/-- Group raw inputs for all dirty tokens in a single traversal. A right
fold preserves source order within a precedence bucket. -/
private def index (dirty : Std.HashSet String) (xs : List (Entry α)) : Table (List (Input α)) :=
  xs.foldr (fun e acc => match e with
    | .owner _ => acc
    | .contribution (_, t, x) =>
      if t ∈ dirty then acc.insert t (x :: acc[t]?.getD []) else acc) ∅

private theorem index_read (dirty : Std.HashSet String) (xs : List (Entry α))
    (k : String) (h : k ∈ dirty) :
    (index dirty xs)[k]?.getD [] = xs.filterMap (atToken k) := by
  induction xs with
  | nil => simp [index]
  | cons e xs ih =>
    cases e with
    | owner => exact ih
    | contribution row =>
      obtain ⟨i, t, x⟩ := row
      unfold index at *
      by_cases eq : t = k
      · subst t; simp [atToken, h, ih]
      · by_cases mem : t ∈ dirty <;> simp [mem, eq, atToken, ih, Std.HashMap.getElem?_insert]

/-- The interpreter materializes results, including birth stamps. Reads
never traverse the tape or a chain of earlier publications. -/
structure Cache (α : Type) where
  revision : Nat
  tape : Tape α
  facets : Table (List α)
  births : Table Nat

def init : Cache α := ⟨0, empty.value, ∅, ∅⟩

def Cache.read (s : Cache α) (k : String) := s.facets[k]?.getD []
def Cache.birth (s : Cache α) (k : String) := s.births[k]?
def Cache.state (s : Cache α) : State α := ⟨s.revision, s.birth, s.tape⟩

/-- The actual worklists consumed by refresh. Deleting a final input counts
as refreshing its token. Changes to captures also invalidate the old keys. -/
structure Work where
  facets : List String := []
  owners : List String := []
  deriving Repr

def affected (xs : List (Entry α)) : Work := ⟨tokens xs, liveKeys (roots xs)⟩

def reduce (xs : List (Input α)) := (effective xs).map Input.value

private def bucket (xs : List (Input α)) : Option (List α) :=
  if xs.isEmpty then none else some (reduce xs)

private def updateFacets (old : Table (List α)) (t : Tape α) (ks : List String) :=
  if ks.isEmpty then old else
    let inputs := index (Std.HashSet.ofList ks) t.entries
    refresh (fun k => bucket (inputs[k]?.getD [])) old ks

private def updateBirths (s : Cache α) (t : Tape α) (ks : List String) :=
  if ks.isEmpty then s.births else
    let live := Std.HashSet.ofList (liveKeys (roots t.entries))
    refresh (fun k => if k ∈ live then some ((s.birth k).getD (s.revision + 1)) else none)
      s.births ks

def commit (s : Cache α) (t : Tape α) (w : Work) : Cache α :=
  ⟨s.revision + 1, t, updateFacets s.facets t w.facets, updateBirths s t w.owners⟩

def runEdits (s : Cache α) (es : List (Splice (Entry α))) : Cache α × Work :=
  let (xs, touched) := prepare s.tape.entries es
  match makeTape xs with
  | .error _ => (s, {})
  | .ok t =>
    let w := affected touched
    (commit s t w, w)

def execute (s : Cache α) : Batch α → Cache α × Work
  | .error _ => (s, {})
  | .ok [] => ({ s with revision := s.revision + 1 }, {})
  | .ok es => runEdits s es

theorem execute_ok (s : Cache α) (es : List (Splice (Entry α))) :
    execute s (.ok es) = runEdits s es := by
  cases es with
  | cons => rfl
  | nil =>
    have h : makeTape s.tape.entries = .ok s.tape := by simp [makeTape, s.tape.unique]
    simp only [execute, runEdits, prepare, h]
    rfl

def interpret (s : Cache α) (log : List (Batch α)) :=
  log.foldl (fun c b => (execute c b).1) s

/-- Exactness includes the live domain of the birth table. This lets a
commit skip even the membership scan on contribution-only batches. -/
structure Valid (s : Cache α) : Prop where
  values : ∀ k, s.read k = reduce (s.tape.entries.filterMap (atToken k))
  live : ∀ k, s.birth k = none ↔ k ∉ liveKeys (roots s.tape.entries)

theorem valid_init : Valid (init (α := α)) := by
  constructor <;> intro k <;> simp [init, Cache.birth, Cache.read, empty, reachable, roots] <;> rfl

theorem facets_read (s : Cache α) (t : Tape α) (w : Work) (k : String) :
    (commit s t w).read k =
      if k ∈ w.facets then reduce (t.entries.filterMap (atToken k)) else s.read k := by
  simp only [Cache.read, commit, updateFacets]
  split
  · rename_i h
    simp [List.isEmpty_iff.mp h]
  · rw [refresh_read]
    by_cases hk : k ∈ w.facets
    · have mem : k ∈ Std.HashSet.ofList w.facets := by simpa using hk
      rw [ite_eq_left hk, ite_eq_left hk, index_read _ _ k mem]
      cases t.entries.filterMap (atToken k) <;> rfl
    · simp [hk]

theorem births_read (s : Cache α) (t : Tape α) (w : Work) (k : String) :
    (commit s t w).birth k =
      if k ∈ w.owners then (advance s.state t).birth k else s.birth k := by
  simp only [Cache.birth, commit, updateBirths]
  split
  · rename_i h
    simp [List.isEmpty_iff.mp h]
  · rw [refresh_read]
    simp [advance, Cache.state, Cache.birth]

private theorem commit_exact (s : Cache α) (valid : Valid s) (t : Tape α)
    (es : List (Splice (Entry α))) (ok : makeTape (prepare s.tape.entries es).1 = .ok t) :
    let c := commit s t (affected (prepare s.tape.entries es).2)
    Valid c ∧ c.state = advance s.state t := by
  have entries : t.entries = (prepare s.tape.entries es).1 := by
    unfold makeTape at ok
    split at ok <;> cases ok
    rfl
  let w := affected (prepare s.tape.entries es).2
  have birth (k : String) : (commit s t w).birth k = (advance s.state t).birth k := by
    rw [births_read]
    by_cases h : k ∈ w.owners
    · simp [h]
    rw [ite_eq_right h]
    have stable : k ∉ liveKeys (roots t.entries) ↔ k ∉ liveKeys (roots s.tape.entries) := by
      rw [absent, entries, untouched _ _ _ ((absent _ k).mp h), ← absent]
    by_cases gone : k ∉ liveKeys (roots t.entries)
    · simp [advance, gone, (valid.live k).mpr (stable.mp gone)]
    · have was : s.birth k ≠ none := fun eq => gone (stable.mpr ((valid.live k).mp eq))
      cases prev : s.birth k <;> simp_all [advance, Cache.state]
  refine ⟨⟨?_, ?_⟩, ?_⟩
  · intro k
    change (commit s t w).read k = reduce (t.entries.filterMap (atToken k))
    rw [facets_read]
    split
    · rfl
    · rename_i h
      rw [valid.values, entries, untouched _ _ _ (clean_token _ k h)]
  · intro k
    rw [birth]
    simp [advance, commit]
  · exact congrArg (fun f => Published.mk (s.revision + 1) f t) (funext birth)

theorem execute_exact (s : Cache α) (valid : Valid s) (b : Batch α) :
    Valid (execute s b).1 ∧ (execute s b).1.state = step s.state b := by
  cases b with
  | error => exact ⟨valid, rfl⟩
  | ok es =>
    simp only [execute_ok, runEdits, Change.step, stage, show s.state.value = s.tape from rfl,
      ← prepare_exact]
    cases h : makeTape (prepare s.tape.entries es).1 with
    | error => exact ⟨valid, rfl⟩
    | ok t => exact commit_exact s valid t es h

theorem interpret_exact (s : Cache α) (valid : Valid s) (log : List (Batch α)) :
    Valid (interpret s log) ∧ (interpret s log).state = replay s.state log := by
  induction log generalizing s with
  | nil => exact ⟨valid, rfl⟩
  | cons b bs ih =>
    obtain ⟨ok, eq⟩ := execute_exact s valid b
    obtain ⟨ok', eq'⟩ := ih _ ok
    rw [eq] at eq'
    exact ⟨ok', eq'⟩

theorem read_exact (s : Cache α) (valid : Valid s) (k : String) :
    s.read k = Independence.aggregation (current s.tape) k := by
  rw [valid.values]
  have unchanged : stage s.tape (.ok []) = .ok s.tape := by
    have h := s.tape.unique
    simp [stage, makeTape, applyEdits, h]
  exact facet_exact (Laws.snapshot α) [] k s.tape s.tape [] unchanged

def observe (s : Cache α) :=
  let scene := current s.tape
  ((s.revision, scene.roots, scene.rows.map Prod.fst), Independence.binding scene, s.read, s.birth)

theorem replay_exact (log : List (Batch α)) :
    observe (interpret init log) = Change.observe (replay empty log) := by
  obtain ⟨valid, eq⟩ := interpret_exact init valid_init log
  have start : (init (α := α)).state = empty := by
    have h : (init (α := α)).birth = fun _ => none := by funext k; simp [init, Cache.birth]
    unfold Cache.state
    rw [h]
    rfl
  rw [start] at eq
  rw [← eq]
  unfold observe
  rw [funext (read_exact _ valid)]
  rfl

end Plankton.Incremental
