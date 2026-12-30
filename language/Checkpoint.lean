import Acquisition

namespace Plankton.Acquisition.Checkpoint
open Planning

/-- A key can be selected by an enclosing plan before its instance is seen. -/
structure Answer where
  winner : Option Nat := none
  seen : Bool := false
  deriving DecidableEq, Repr

abbrev Env := Nat → Answer
abbrev Result := Except Failure (List Nat)

/-- The suffix may choose its next lookup from any preceding answer. A leaf
holds only the suffix output, never a copy of the incoming branch. -/
inductive Query (α : Type) where
  | done (value : α)
  | ask (key : Nat) (next : Answer → Query α)

namespace Query
variable {α β : Type}

def run (e : Env) : Query α → List Nat × α
  | .done a => ([], a)
  | .ask k next =>
    let (reads, a) := run e (next (e k))
    (k :: reads, a)

/-- Agreement on the *old* execution's reads suffices. In particular, the
new run cannot take a different path to a previously unobserved key. -/
theorem replay (q : Query α) (old new : Env)
    (agree : ∀ k ∈ (q.run old).1, old k = new k) :
    q.run new = q.run old := by
  induction q with
  | done => rfl
  | ask k next ih =>
    simp only [run] at agree ⊢
    rw [← agree k (by simp), ih (old k) (fun j h => agree j (by simp [h]))]

def bind (f : α → Query β) : Query α → Query β
  | .done a => f a
  | .ask k next => .ask k (fun a => bind f (next a))

/-- Locally selected and acquired rows affect later queries at their own
key only. Keep recording probes even if locally answered. -/
def scope (patch : Nat → Answer → Answer) : Query α → Query α
  | .done a => .done a
  | .ask k next => .ask k (fun a => scope patch (next (patch k a)))

@[simp] theorem bind_value (e : Env) (q : Query α) (f : α → Query β) :
    ((q.bind f).run e).2 = ((f (q.run e).2).run e).2 := by
  induction q with
  | done => rfl
  | ask k next ih => exact ih (e k)

theorem scope_run (e : Env) (q : Query α) (patch : Nat → Answer → Answer) :
    (q.scope patch).run e = q.run (fun k => patch k (e k)) := by
  induction q with
  | done => rfl
  | ask k next ih => simp only [scope, run, ih]

end Query

/-- The winner table supplies the planner's shadow predicate. -/
def selectedGraph (g : Graph) (e : Env) : Graph :=
  { g with shadowed := fun x => (e (g.key x)).winner.any (· != x) }

/-- Record selection reads *before* deciding to skip a discarded definition.
Group members and dependency edges use the original planner's layout. -/
def plan (g : Graph) : Nat → List Nat → List Nat → List Nat → Query Result
  | _, [], _, done => .done (.ok done)
  | 0, _ :: _, _, _ => .done (.error .exhausted)
  | n+1, x :: xs, active, done =>
    .ask (g.key x) fun a =>
      match decideVisit (a.winner.any (· != x)) (active.contains (g.key x))
          ((done.map g.key).contains (g.key x)) with
      | .skip => plan g n xs active done
      | .cycle => .done (.error (.cycle (g.key x)))
      | .expand =>
        (plan g n (g.children x) (g.key x :: active) done).bind fun
          | .error err => .done (.error err)
          | .ok mid => plan g n xs active (x :: mid)

/-- Erasing the log gives exactly the reference walk, including its errors. -/
theorem plan_eq_walk (g : Graph) (e : Env) (fuel : Nat) (xs active done : List Nat) :
    ((plan g fuel xs active done).run e).2 =
      walk (selectedGraph g e) fuel xs active done := by
  induction fuel generalizing xs active done with
  | zero => cases xs <;> rfl
  | succ n ih =>
    cases xs with
    | nil => rfl
    | cons x xs =>
      rw [plan, Query.run, walk]
      change _ = match decideVisit ((e (g.key x)).winner.any (· != x))
          (active.contains (g.key x)) ((done.map g.key).contains (g.key x)) with
        | .skip => walk (selectedGraph g e) n xs active done
        | .cycle => .error (.cycle (g.key x))
        | .expand =>
          match walk (selectedGraph g e) n (g.children x) (g.key x :: active) done with
          | .error err => .error err
          | .ok mid => walk (selectedGraph g e) n xs active (x :: mid)
      simp only
      split
      · exact ih _ _ _
      · rfl
      · rw [Query.bind_value, ih]
        cases walk (selectedGraph g e) n (g.children x) (g.key x :: active) done with
        | error => rfl
        | ok => exact ih _ _ _


/-- A successful branch changes the selection and seen tables at its
emitted keys. Groups participate in planning, but have no acquired row. -/
def write (g : Graph) (rows : List Nat) (k : Nat) (a : Answer) : Answer :=
  match rows.find? (fun x => g.key x == k) with
  | none => a
  | some x => ⟨some x, true⟩

def extend (g : Graph) (e : Env) (rows : List Nat) : Env :=
  fun k => write g rows k (e k)

/-- Plan a whole batch before entering its first factory. Pending siblings
can win selection even though their constructors have not run yet. -/
def reserve (g : Graph) (entries : List Nat) (k : Nat) (a : Answer) : Answer :=
  { a with winner := (write g entries k a).winner }

def prepend (rows : List Nat) (result : Result) : Result :=
  result.map (rows ++ ·)

/-- Run the right side in the environment produced by the left. -/
def sequence (g : Graph) (left right : Query Result) : Query Result :=
  left.bind fun
    | .error err => .done (.error err)
    | .ok rows => (right.scope (write g rows)).bind fun r => .done (prepend rows r)

theorem sequence_value (g : Graph) (e : Env) (left right : Query Result) :
    ((sequence g left right).run e).2 =
      match (left.run e).2 with
      | .error err => .error err
      | .ok rows => prepend rows (right.run (extend g e rows)).2 := by
  rw [sequence, Query.bind_value]
  cases (left.run e).2 with
  | error => rfl
  | ok rows =>
    simp only [Query.bind_value, Query.scope_run, Query.run]
    rfl

/-- A visit plans a group of newly revealed children. An entry is already
selected, so it still needs a seen check but no second selection pass.
The active path is fixed by the surrounding continuation. -/
inductive Work where
  | visit (roots : List Nat)
  | entries (pending : List Nat)

def acquire (g : Graph) (children : Nat → List Nat) :
    Nat → List Nat → Work → Query Result
  | _, _, .entries [] => .done (.ok [])
  | _, _, .visit [] => .done (.ok [])
  | 0, _, _ => .done (.error .exhausted)
  | n+1, active, .visit roots =>
    (plan g n roots [] []).bind fun
      | .error err => .done (.error err)
      | .ok done =>
        let entries := executable g done
        (acquire g children n active (.entries entries)).scope (reserve g entries)
  | n+1, active, .entries (x :: xs) =>
    .ask (g.key x) fun a =>
      let rest := acquire g children n active (.entries xs)
      if (g.kind x matches .factory) && active.contains (g.key x) then
        .done (.error (.cycle (g.key x)))
      else if a.seen then rest
      else
        let nested := match g.kind x with
          | .factory => acquire g children n (g.key x :: active) (.visit (children x))
          | _ => .done (.ok [])
        sequence g (sequence g (.done (.ok [x])) nested) rest

/-- Innermost frame first. Returning to an enclosing plan restores that
frame's active path before executing its remaining siblings. -/
structure Frame where
  active : List Nat
  pending : List Nat

def resume (g : Graph) (children : Nat → List Nat) (fuel : Nat) :
    List Frame → Query Result
  | [] => .done (.ok [])
  | f :: fs => sequence g (acquire g children fuel f.active (.entries f.pending))
      (resume g children fuel fs)

/-- Boolean counterpart of the two TypeScript intersection checks. -/
def misses (g : Graph) (rows reads : List Nat) : Bool :=
  !rows.any (fun x => reads.contains (g.key x))

theorem untouched {g : Graph} {rows reads : List Nat} (h : misses g rows reads)
    (k : Nat) (hk : k ∈ reads) (e : Env) : extend g e rows k = e k := by
  induction rows with
  | nil => rfl
  | cons x xs ih =>
    have ne : g.key x ≠ k := by
      intro eq
      simp [misses, eq, hk] at h
    have tail : misses g xs reads := by
      simp [misses] at h ⊢
      exact h.2
    simpa [extend, write, List.find?, show (g.key x == k) = false by simp [ne]] using ih tail


/-- A more permissive, executable test if both versions of the selection
and seen tables are available. The TypeScript cache keeps just the keys. -/
def agrees (old new : Env) (reads : List Nat) : Bool :=
  reads.all fun k => decide (old k = new k)

theorem agrees_replay (q : Query Result) (old new : Env)
    (test : agrees old new (q.run old).1) :
    q.run new = q.run old := by
  apply q.replay
  simpa [agrees] using test

theorem misses_implies_agrees (g : Graph) (e : Env) (old new reads : List Nat)
    (store : misses g old reads) (reuse : misses g new reads) :
    agrees (extend g e old) (extend g e new) reads := by
  simp only [agrees, List.all_eq_true, decide_eq_true_eq]
  exact fun k hk => (untouched store k hk e).trans (untouched reuse k hk e).symm

/-- Neither branch need be closed. Agreement with the prefix is needed
only at the queries actually made by the old suffix. -/
theorem guarded (g : Graph) (e : Env) (q : Query Result) (old new : List Nat)
    (store : misses g old (q.run (extend g e old)).1)
    (reuse : misses g new (q.run (extend g e old)).1) :
    q.run (extend g e new) = q.run (extend g e old) :=
  agrees_replay q _ _ (misses_implies_agrees g e old new _ store reuse)

/-- No predecessor graph is stored. A checkpoint is valid when the same
suffix can run on the fixed prefix alone and reproduce this exact log. -/
structure Saved where
  reads : List Nat
  rows : List Nat

abbrev Cache := Option Saved

def ValidCache (e : Env) (q : Query Result) : Cache → Prop
  | none => True
  | some c => q.run e = (c.reads, .ok c.rows)

/-- Commit the new cache only on success. An overlap prevents storage,
but an acquisition failure instead preserves the previous checkpoint. -/
def rebuild (g : Graph) (e : Env) (q : Query Result) (c : Cache)
    (rows : List Nat) : Result × Cache :=
  let (reads, answer) := q.run (extend g e rows)
  match answer with
  | .error err => (.error err, c)
  | .ok tail => (.ok (rows ++ tail),
      if misses g rows reads then some ⟨reads, tail⟩ else none)

def reuseOrResume (g : Graph) (e : Env) (q : Query Result) (c : Cache)
    (rows : List Nat) : Result × Cache :=
  match c with
  | some saved =>
    if misses g rows saved.reads then (.ok (rows ++ saved.rows), c)
    else rebuild g e q c rows
  | none => rebuild g e q c rows

/-- Even the cache left for the next edit is identical to rebuilding it. -/
theorem reuse_eq_rebuild {e : Env} {q : Query Result} {c : Cache}
    (valid : ValidCache e q c) (g : Graph) (rows : List Nat) :
    reuseOrResume g e q c rows = rebuild g e q c rows := by
  cases c with
  | none => rfl
  | some s =>
    change q.run e = (s.reads, .ok s.rows) at valid
    simp only [reuseOrResume]
    split
    · next h =>
      have same := q.replay e (extend g e rows) fun k hk =>
        (untouched h k (by simpa [valid] using hk) e).symm
      simp [rebuild, same, valid, h]
    · rfl

theorem rebuild_spec {e : Env} {q : Query Result} {c : Cache}
    (valid : ValidCache e q c) (g : Graph) (rows : List Nat) :
    (rebuild g e q c rows).1 = prepend rows (q.run (extend g e rows)).2 ∧
    ValidCache e q (rebuild g e q c rows).2 := by
  generalize eq : q.run (extend g e rows) = result
  obtain ⟨reads, answer⟩ := result
  cases answer with
  | error err => simp [rebuild, eq, prepend, Except.map, valid]
  | ok tail =>
    simp only [rebuild, eq, prepend, Except.map, true_and]
    split
    · next h =>
      have same := q.replay (extend g e rows) e fun k hk =>
        untouched h k (by simpa [eq] using hk) e
      exact same.trans eq
    · trivial

/-- An edit evaluates its replacement children from scratch. The saved
continuation is used only after these succeed. -/
def step (g : Graph) (e : Env) (q : Query Result) (c : Cache)
    (edit : Query Result) : Result × Cache :=
  match (edit.run e).2 with
  | .error err => (.error err, c)
  | .ok rows => reuseOrResume g e q c rows

theorem step_spec {e : Env} {q : Query Result} {c : Cache}
    (valid : ValidCache e q c) (g : Graph) (edit : Query Result) :
    (step g e q c edit).1 = ((sequence g edit q).run e).2 ∧
    ValidCache e q (step g e q c edit).2 := by
  rw [step, sequence_value]
  cases (edit.run e).2 with
  | error => exact ⟨rfl, valid⟩
  | ok rows =>
    simp only [reuse_eq_rebuild valid]
    exact rebuild_spec valid g rows

/-- Rejection in either the edited branch or a resumed sibling leaves the
previously published checkpoint untouched. -/
theorem failure_keeps_cache {e : Env} {q : Query Result} {c : Cache}
    (valid : ValidCache e q c) (g : Graph) (edit : Query Result) (err : Failure)
    (failed : (step g e q c edit).1 = .error err) :
    (step g e q c edit).2 = c := by
  unfold step at *
  cases he : (edit.run e).2 with
  | error => rfl
  | ok rows =>
    simp only [he, reuse_eq_rebuild valid, rebuild] at failed ⊢
    cases ht : (q.run (extend g e rows)).2 <;> simp [ht] at failed ⊢

def history (g : Graph) (e : Env) (q : Query Result) :
    Cache → List (Query Result) → List Result
  | _, [] => []
  | c, edit :: edits =>
    let (r, next) := step g e q c edit
    r :: history g e q next edits

/-- Re-running the prefix, the new children and all enclosing siblings on
every edit gives exactly the same ordered rows or failure at every step.
The prefix must reach the same owner and the continuation must stay fixed.
A configure or an owner switch starts a new history with no saved suffix. -/
theorem history_equivalent (g : Graph) (initial : Env) (pre q : Query Result)
    (base : List Nat) (ready : (pre.run initial).2 = .ok base)
    (edits : List (Query Result)) (c : Cache)
    (valid : ValidCache (extend g initial base) q c) :
    (history g (extend g initial base) q c edits).map (prepend base) =
      edits.map (fun edit => ((sequence g pre (sequence g edit q)).run initial).2) := by
  induction edits generalizing c with
  | nil => rfl
  | cons edit edits ih =>
    obtain ⟨same, next⟩ := step_spec valid g edit
    simp only [history, List.map_cons, same, ih _ next]
    rw [sequence_value g initial pre, ready]

/-- Specialize replay to successive replacement child lists and the stack
of pending siblings captured at the same owner. -/
theorem resume_equivalent (g : Graph) (children : Nat → List Nat) (fuel : Nat)
    (initial : Env) (pre : Query Result) (base : List Nat) (ready : (pre.run initial).2 = .ok base)
    (active : List Nat) (frames : List Frame) (changes : List (List Nat)) :
    let q := resume g children fuel frames
    let edits := changes.map (fun roots => acquire g children fuel active (.visit roots))
    (history g (extend g initial base) q none edits).map (prepend base) =
      edits.map (fun edit => ((sequence g pre (sequence g edit q)).run initial).2) :=
  history_equivalent g initial pre (resume g children fuel frames) base ready _ none trivial

end Plankton.Acquisition.Checkpoint
