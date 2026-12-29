import IndexedCursor

namespace Plankton.Engine
open Change Indexed

variable {α β : Type}

abbrev Map (β : Type) := Std.TreeMap String β

/-- Storage backends must preserve the logical tape and invalidation list.
Only observation requests the full sequence from a live store. -/
structure Store (α σ : Type) where
  start : σ
  entries : σ → List (Entry α)
  represents : σ → List (Entry α) → Prop
  prepare : σ → List (Splice (Entry α)) → σ × List (Entry α)
  inputs : σ → String → List (Laws.Input α)
  live : σ → String → Bool
  unique : σ → List (Entry α) → Bool
  init : represents start []
  flatten : ∀ {z xs}, represents z xs → entries z = xs
  edits : ∀ {z xs}, represents z xs → ∀ es,
    represents (prepare z es).1 (Incremental.prepare xs es).1 ∧
    (prepare z es).2 = (Incremental.prepare xs es).2
  values : ∀ {z xs}, represents z xs → ∀ k, inputs z k = xs.filterMap (atToken k)
  owners : ∀ {z xs}, represents z xs → ∀ k, live z k = true ↔ k ∈ Laws.liveKeys (roots xs)
  check : ∀ {z} (t : Tape α) es, represents z (Incremental.prepare t.entries es).1 →
    (unique z (Incremental.prepare t.entries es).2 = true ↔
      (handles (Incremental.prepare t.entries es).1).Nodup)

variable {σ : Type} {b : Store α σ}

/-- The published cache and storage are immutable. An edit can start from
any earlier publication without copying or invalidating its indexes. -/
structure Cache (b : Store α σ) where
  revision : Nat := 0
  pos : σ := b.start
  facets : Map (List α) := ∅
  births : Map Nat := ∅

def Cache.read (c : Cache b) (k : String) := c.facets[k]?.getD []
def Cache.birth (c : Cache b) (k : String) := c.births[k]?

private def refresh (next : String → Option β) (old : Map β) (keys : List String) :=
  keys.foldl (fun acc k => match next k with
    | none => acc.erase k
    | some v => acc.insert k v) old

private theorem refresh_read (next : String → Option β) (old : Map β)
    (keys : List String) (k : String) :
    (refresh next old keys)[k]? = if k ∈ keys then next k else old[k]? := by
  induction keys generalizing old with
  | nil => simp [refresh]
  | cons a keys ih =>
    unfold refresh at *
    rw [List.foldl_cons, ih]
    by_cases mem : k ∈ keys
    · simp [mem]
    · cases h : next a <;> by_cases eq : a = k <;>
        simp_all [Ne.symm, Std.TreeMap.getElem?_insert, Std.TreeMap.getElem?_erase]

def commit (c : Cache b) (z : σ) (w : Incremental.Work) : Cache b :=
  let facets := refresh (fun k =>
    let xs := b.inputs z k
    if xs.isEmpty then none else some (Incremental.reduce xs)) c.facets w.facets
  let births := refresh (fun k =>
    if b.live z k then some ((c.birth k).getD (c.revision + 1)) else none) c.births w.owners
  ⟨c.revision + 1, z, facets, births⟩

def execute (c : Cache b) : Batch α → Cache b × Incremental.Work
  | .error _ => (c, {})
  | .ok es =>
    let (z, dirty) := b.prepare c.pos es
    if b.unique z dirty then
      let w := Incremental.affected dirty
      (commit c z w, w)
    else (c, {})

def interpret (c : Cache b) (log : List (Batch α)) :=
  log.foldl (fun s b => (execute s b).1) c

/-- Full traversal is an explicit observation. Updating, reading a facet
or checking an owner's birth doesn't materialize the entry sequence. -/
def observe (c : Cache b) :=
  let xs := b.entries c.pos
  ((c.revision, roots xs, handles xs), (fun i => (rows xs).lookup i), c.read, c.birth)

structure Agrees (c : Cache b) (s : Incremental.Cache α) : Prop where
  tape : b.represents c.pos s.tape.entries
  revision : c.revision = s.revision
  read : ∀ k, c.read k = s.read k
  birth : ∀ k, c.birth k = s.birth k

theorem initial : Agrees ({} : Cache b) Incremental.init := by
  refine ⟨b.init, rfl, ?_, ?_⟩
  · intro k; simp [Cache.read, Incremental.init, Incremental.Cache.read]
  · intro k; simp [Cache.birth, Incremental.init, Incremental.Cache.birth]

variable {c : Cache b} {s : Incremental.Cache α}

theorem commit_exact (h : Agrees c s) (t : Tape α) (z : σ)
    (hz : b.represents z t.entries) (w : Incremental.Work) :
    Agrees (commit c z w) (Incremental.commit s t w) := by
  refine ⟨hz, congrArg Nat.succ h.revision, ?_, ?_⟩
  · intro k
    rw [Incremental.facets_read]
    simp only [Cache.read, commit, refresh_read, b.values hz]
    by_cases mem : k ∈ w.facets
    · simp only [ite_eq_left mem]
      cases t.entries.filterMap (atToken k) <;> rfl
    · simp only [ite_eq_right mem]
      exact h.read k
  · intro k
    rw [Incremental.births_read]
    simp only [Cache.birth, commit, refresh_read, b.owners hz, h.revision]
    by_cases mem : k ∈ w.owners
    · simp only [ite_eq_left mem, advance, Incremental.Cache.state, ← h.birth, Cache.birth]
    · simp only [ite_eq_right mem]
      exact h.birth k

/-- A batch produces the same worklist and publication as the scanning
interpreter, including on host errors and rejected final drafts. -/
theorem execute_exact (h : Agrees c s) (batch : Batch α) :
    Agrees (execute c batch).1 (Incremental.execute s batch).1 ∧
    (execute c batch).2 = (Incremental.execute s batch).2 := by
  cases batch with
  | error => exact ⟨h,rfl⟩
  | ok es =>
    obtain ⟨next, touched⟩ := b.edits h.tape es
    simp only [execute, Incremental.execute_ok, Incremental.runEdits, touched,
      b.check s.tape es next, makeTape, handles]
    split
    · rename_i ok
      exact ⟨commit_exact h ⟨_,ok⟩ _ next _, rfl⟩
    · exact ⟨h,rfl⟩

theorem interpret_exact (h : Agrees c s) (log : List (Batch α)) :
    Agrees (interpret c log) (Incremental.interpret s log) := by
  induction log generalizing c s with
  | nil => exact h
  | cons b bs ih => exact ih (execute_exact h b).1

theorem replay_exact (b : Store α σ) (log : List (Batch α)) :
    observe (interpret ({} : Cache b) log) = Change.observe (replay empty log) := by
  rw [← Incremental.replay_exact]
  have h := interpret_exact (initial (b := b)) log
  have same := b.flatten h.tape
  unfold observe
  rw [same, h.revision, funext h.read, funext h.birth]
  rfl

end Plankton.Engine
