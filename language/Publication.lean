import Std

namespace Plankton.Publication

/-- A namespace can be reused by a new runtime. A callback belongs to one
generation only. The payload stands for the ordered contributions. -/
structure Row where
  name : Nat
  generation : Nat
  payload : List Nat
  deriving DecidableEq, Repr

abbrev Token := Nat × Nat
def Row.token (r : Row) : Token := (r.name, r.generation)

/-- The slot commits as a whole. Revocation is outside that transaction. -/
structure State where
  rows : List Row
  revoked : List Token
  deriving DecidableEq, Repr

def State.callable (s : State) (t : Token) : Prop :=
  t ∈ s.rows.map Row.token ∧ t ∉ s.revoked

def stop (s : State) (stops : List Token) : State :=
  { s with revoked := stops ++ s.revoked }

/-- Successful sequential deletions from the ordered namespace map. -/
def sequential : List Nat → List Row → List Row
  | [], rows => rows
  | k :: ks, rows => sequential ks (rows.filter fun r => !(decide (r.name = k)))

def draft (names : List Nat) (rows : List Row) :=
  rows.filter fun r => !names.contains r.name

/-- Includes repeated names, absent names and the exact order of survivors. -/
theorem draft_eq_sequential (names : List Nat) (rows : List Row) :
    draft names rows = sequential names rows := by
  induction names generalizing rows with
  | nil => simp [draft, sequential]
  | cons k ks ih =>
    rw [sequential, ← ih]
    simp [draft, List.filter_filter, Bool.and_comm]

inductive Outcome
  | rejected
  | committed
  | lifecycleError
  deriving DecidableEq

/-- Start from the index current at queue execution. A cleanup or startup
error after the index changes does not undo the replacement. -/
def settle (s : State) (names : List Nat) (outcome : Outcome) : State :=
  match outcome with
  | .rejected => s
  | .committed | .lifecycleError => { s with rows := draft names s.rows }

theorem immediate (s : State) (stops : List Token) {t : Token} (h : t ∈ stops) :
    ¬ (stop s stops).callable t := by
  simp [State.callable, stop, h]

theorem rollback (s : State) (stops : List Token) (names : List Nat) :
    settle (stop s stops) names .rejected = stop s stops := rfl

theorem committed (s : State) (names : List Nat) (o : Outcome) (ok : o ≠ .rejected) :
    settle s names o = { s with rows := sequential names s.rows } := by
  cases o <;> simp_all [settle, draft_eq_sequential]

theorem unrelated (s : State) (names : List Nat) (o : Outcome) (r : Row)
    (h : r.name ∉ names) : r ∈ (settle s names o).rows ↔ r ∈ s.rows := by
  cases o <;> simp [settle, draft, h]

/-- Later publications can reuse names. Even a failed withdrawal leaving
the original row in the slot cannot make an old callback usable again. -/
inductive Event
  | revoke (tokens : List Token)
  | withdraw (names : List Nat) (outcome : Outcome)
  | publish (rows : List Row)

def step (s : State) : Event → State
  | .revoke tokens => stop s tokens
  | .withdraw names outcome => settle s names outcome
  | .publish rows => { s with rows }

theorem never_revived (s : State) {t : Token} (h : t ∈ s.revoked) (events : List Event) :
    ¬ (events.foldl step s).callable t := by
  induction events generalizing s with
  | nil => simp [State.callable, h]
  | cons e es ih =>
    rw [List.foldl_cons]
    apply ih
    cases e with
    | withdraw names o => cases o <;> exact h
    | revoke => simp [step, stop, h]
    | publish => exact h

/-- Reference interpreter. Perform the deletes one by one on a private
copy, publishing only on success. Other queue turns are barriers. -/
def reference (s : State) : Event → State
  | .withdraw names outcome =>
    let staged := sequential names s.rows
    match outcome with
    | .rejected => s
    | _ => { s with rows := staged }
  | .revoke tokens => stop s tokens
  | .publish rows => { s with rows }

theorem history (s : State) (events : List Event) :
    events.foldl step s = events.foldl reference s := by
  induction events generalizing s with
  | nil => rfl
  | cons e es ih =>
    have same : step s e = reference s e := by
      cases e with
      | withdraw names o => cases o <;> simp [step, settle, reference, draft_eq_sequential]
      | _ => rfl
    rw [List.foldl_cons, List.foldl_cons, same, ih]

/-- For a successful turn this also agrees with the final state of
separate successful registry commits, with no intervening events. -/
theorem separate_commits (s : State) (names : List Nat) :
    settle s names .committed =
      names.foldl (fun acc k => settle acc [k] .committed) s := by
  induction names generalizing s with
  | nil => simp [settle, draft_eq_sequential, sequential]
  | cons k ks ih =>
    rw [List.foldl_cons, ← ih]
    simp [settle, draft_eq_sequential, sequential]

/-- Rejection after a successful *individual* removal can leave a partial
index. No equivalence to such a sequence is claimed. -/
example :
    let s : State := ⟨[⟨1, 0, []⟩, ⟨2, 0, []⟩], [(1, 0), (2, 0)]⟩
    settle (settle s [1] .committed) [2] .rejected ≠ settle s [1, 2] .rejected := by
  decide

end Plankton.Publication
