import VersionScope

namespace Plankton.SharedOwnership
open VersionScope

/-- Project each publication onto one immutable token. A close removes
the publishing scope from every token. Other scopes move independently. -/
structure Move where
  scope : Nat
  present : Bool

abbrev Holders := List Nat

def move (hs : Holders) (m : Move) : Holders :=
  let others := hs.filter (· != m.scope)
  if m.present then m.scope :: others else others

def occupied (hs : Holders) := !hs.isEmpty

def action (hs : Holders) (m : Move) :=
  transition (occupied hs) (occupied (move hs m))

theorem membership (hs : Holders) (m : Move) (i : Nat) :
    i ∈ move hs m ↔ if i = m.scope then m.present = true else i ∈ hs := by
  by_cases h : i = m.scope <;> cases hp : m.present <;> simp [move, hp, h]

theorem independent (hs : Holders) (m : Move) (i : Nat) (h : i ≠ m.scope) :
    i ∈ move hs m ↔ i ∈ hs := by simp [membership, h]

theorem lastRelease (hs : Holders) (m : Move) :
    action hs m = .stop ↔
      m.present = false ∧ m.scope ∈ hs ∧ ∀ i ∈ hs, i = m.scope := by
  have empty : move hs m = [] ↔ m.present = false ∧ ∀ i ∈ hs, i = m.scope := by
    cases hp : m.present <;> simp [move, hp, List.filter_eq_nil_iff]
  have stopped : action hs m = .stop ↔ hs ≠ [] ∧ move hs m = [] := by
    unfold action
    cases hs <;> cases move _ m <;> simp [transition, occupied]
  rw [stopped, empty]
  constructor
  · rintro ⟨hne, absent, all⟩
    obtain ⟨i, hi⟩ := List.exists_mem_of_ne_nil hs hne
    exact ⟨absent, all i hi ▸ hi, all⟩
  · rintro ⟨absent, mem, all⟩
    exact ⟨List.ne_nil_of_mem mem, absent, all⟩

theorem firstAcquire (hs : Holders) (m : Move) :
    action hs m = .start ↔ hs = [] ∧ m.present = true := by
  cases hs <;> cases hp : m.present <;> simp [action, occupied, transition, move, hp]
  all_goals split <;> simp_all

/-- The generated pool knows that joining makes the set nonempty and
that a successful deletion started with a holder. Only one bit remains. -/
def joinAction (vacant : Bool) := transition (!vacant) true
def leaveAction (vacant : Bool) := transition true (!vacant)

theorem joinCorrect (hs : Holders) (i : Nat) :
    joinAction hs.isEmpty = action hs ⟨i, true⟩ := by
  simp [action, move, occupied, joinAction]

theorem leaveCorrect (hs : Holders) (i : Nat) (h : i ∈ hs) :
    leaveAction (move hs ⟨i, false⟩).isEmpty = action hs ⟨i, false⟩ := by
  cases hs <;> simp_all [action, occupied, leaveAction]

def actions (hs : Holders) : List Move → List Action
  | [] => []
  | m :: rest => action hs m :: actions (move hs m) rest

/-- Any finite interleaving leaves at most one outstanding acquisition per token. -/
theorem balance (hs : Holders) (ms : List Move) :
    (occupied hs).toNat + (actions hs ms).count .start =
    (actions hs ms).count .stop + (occupied (ms.foldl move hs)).toNat := by
  induction ms generalizing hs with
  | nil => simp [actions]
  | cons m rest ih =>
    specialize ih (move hs m)
    simp only [actions, action, List.count_cons, List.foldl_cons]
    cases h : occupied hs <;> cases k : occupied (move hs m) <;>
      simp [transition, k] at * <;> omega

theorem drained (ms : List Move) (h : ms.foldl move [] = []) :
    (actions [] ms).count .start = (actions [] ms).count .stop := by
  simpa [h, occupied] using balance [] ms

/-- A scope follows only its own most recent publication. -/
def follows (i : Nat) (active : Bool) (ms : List Move) :=
  ms.foldl (fun current m => if i = m.scope then m.present else current) active

theorem afterHistory (hs : Holders) (ms : List Move) (i : Nat) :
    i ∈ ms.foldl move hs ↔ follows i (hs.contains i) ms = true := by
  induction ms generalizing hs with
  | nil => simp [follows]
  | cons m rest ih =>
    have h : (move hs m).contains i = (if i = m.scope then m.present else hs.contains i) := by
      apply Bool.eq_iff_iff.mpr
      by_cases hi : i = m.scope <;> simp [membership, hi]
    rw [List.foldl_cons, ih, h]
    rfl

/-- Precisely characterize cleanup using only independent scope histories,
without assuming an ordering of closes or a bound on the number of views. -/
theorem cleanup_iff (ms : List Move) (m : Move) :
    action (ms.foldl move []) m = .stop ↔
      m.present = false ∧ follows m.scope false ms = true ∧
        ∀ i, follows i false ms = true → i = m.scope := by
  simp only [lastRelease, afterHistory, List.contains_nil]

/-- Generated adapters only visit newly mounted or removed factories.
Keep and idle have no externally observable resource effect. -/
inductive Hook where
  | acquire | release
  deriving DecidableEq

def hook : Action → Option Hook
  | .start => some .acquire
  | .stop => some .release
  | _ => none

def onChange (hs : Holders) (m : Move) : Option Hook :=
  if hs.contains m.scope = m.present then none else hook (action hs m)

theorem onChange_correct (hs : Holders) (m : Move) :
    onChange hs m = hook (action hs m) := by
  unfold onChange
  split
  · rename_i h
    have noStart : action hs m ≠ .start := by
      rw [ne_eq, firstAcquire]
      rintro ⟨rfl, hp⟩
      simp [hp] at h
    have noStop : action hs m ≠ .stop := by
      rw [ne_eq, lastRelease]
      rintro ⟨hp, hm, _⟩
      simp [hp, hm] at h
    cases ha : action hs m <;> simp_all [hook]
  · rfl

theorem releaseOnlyLast (ms : List Move) (m : Move) :
    onChange (ms.foldl move []) m = some .release ↔
      m.present = false ∧ follows m.scope false ms = true ∧
        ∀ i, follows i false ms = true → i = m.scope := by
  rw [onChange_correct, ← cleanup_iff]
  cases action (ms.foldl move []) m <;> decide

end Plankton.SharedOwnership
