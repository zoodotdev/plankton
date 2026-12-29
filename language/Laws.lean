import Plankton

namespace Plankton.Laws

structure Input (α : Type) where
  rank : Rank
  key : Option String
  value : α
  deriving Repr, BEq

def priorityOrder := [Rank.highest, .high, .normal, .low, .lowest]

/-- Priority buckets retain the original traversal order within each rank. -/
def ordered (xs : List (Input α)) : List (Input α) :=
  priorityOrder.flatMap fun r =>
    xs.filter (·.rank == r)

def select (seen : List String) : List (Input α) → List (Input α)
  | [] => []
  | x :: xs => match x.key with
    | none => x :: select seen xs
    | some k => if k ∈ seen then select seen xs else x :: select (k :: seen) xs

/-- Specialize one selection step to the three observations a native Set can make.
The sample key never crosses the language boundary. -/
def keep (membership : Option Bool) : Bool :=
  let seen := if membership == some true then ["k"] else []
  let item : Input Unit := ⟨.normal, membership.map (fun _ => "k"), ()⟩
  !(select seen [item]).isEmpty

/-- The specialized decisions work at any rank with arbitrary prior keys and suffix. -/
theorem selectionStep (seen : List String) (x : Input α) (xs : List (Input α)) :
    select seen (x :: xs) =
      if keep (x.key.map fun k => decide (k ∈ seen)) then
        x :: select (x.key.toList ++ seen) xs
      else select seen xs := by
  cases h : x.key with
  | none => simp [select, h, keep]
  | some k => by_cases hk : k ∈ seen <;> simp [select, h, hk, keep]

def effective (xs : List (Input α)) := select [] (ordered xs)

private theorem excluded (xs : List (Input α)) (seen : List String) (k : String)
    (h : k ∈ seen) : k ∉ (select seen xs).filterMap Input.key := by
  induction xs generalizing seen with
  | nil => simp [select]
  | cons x xs ih =>
    cases hk : x.key with
    | none => simpa [select, hk] using ih seen h
    | some j =>
      by_cases hj : j ∈ seen
      · simpa [select, hk, hj] using ih seen h
      · have ne : k ≠ j := fun eq => hj (eq ▸ h)
        simp [select, hk, hj, ne, ih (j :: seen) (by simp [h])]

theorem uniqueKeys (xs : List (Input α)) :
    ((effective xs).filterMap Input.key).Nodup := by
  suffices ∀ ys : List (Input α), ∀ seen, ((select seen ys).filterMap Input.key).Nodup from
    this (ordered xs) []
  intro ys
  induction ys with
  | nil => simp [select]
  | cons x xs ih =>
    intro seen
    cases hk : x.key with
    | none => simpa [select, hk] using ih seen
    | some j =>
      by_cases hj : j ∈ seen
      · simpa [select, hk, hj] using ih seen
      · simp [select, hk, hj, excluded xs (j :: seen) j (by simp), ih]

/-- The first occurrence of a key in priority order supplies its value. -/
theorem firstWins (xs : List (Input α)) (seen : List String) (k : String) (fresh : k ∉ seen) :
    (select seen xs).find? (·.key == some k) = xs.find? (·.key == some k) := by
  induction xs generalizing seen with
  | nil => rfl
  | cons x xs ih =>
    cases hk : x.key with
    | none => simp [select, hk, ih seen fresh]
    | some j =>
      by_cases eq : j = k
      · subst j; simp [select, hk, fresh]
      · by_cases hj : j ∈ seen
        · simp [select, hk, hj, eq, ih seen fresh]
        · have next : k ∉ j :: seen := by simp [Ne.symm eq, fresh]
          simp [select, hk, hj, eq, ih _ next]

theorem unkeyedSurvive (xs : List (Input α)) (seen : List String) :
    (select seen xs).filter (·.key.isNone) = xs.filter (·.key.isNone) := by
  induction xs generalizing seen with
  | nil => rfl
  | cons x xs ih =>
    cases hk : x.key with
    | none => simp [select, hk, ih]
    | some j => by_cases h : j ∈ seen <;> simp [select, hk, h, ih]

/-- A publication must replace the old inputs. No algebraic laws on the combiner. -/
structure FacetModel (α : Type) where
  State : Type
  empty : State
  publish : State → List (Input α) → State
  read : State → List α
  emptyLaw : read empty = []
  publishLaw : ∀ old xs, read (publish old xs) = (effective xs).map Input.value

def snapshot (α : Type) : FacetModel α where
  State := List (Input α)
  empty := []
  publish := fun _ xs => xs
  read := fun xs => (effective xs).map Input.value
  emptyLaw := rfl
  publishLaw := by intros; rfl

theorem lastPublication (m : FacetModel α) (combine : List α → β)
    (old : m.State) (xs ys : List (Input α)) :
    combine (m.read (m.publish (m.publish old xs) ys)) = combine (m.read (m.publish old ys)) := by
  rw [m.publishLaw, m.publishLaw]

inductive Event (α : Type) where
  | mount (initial : α)
  | attach (current : α)
  | change (value : α)
  | remove
  deriving Repr

inductive Notice (α : Type) where
  | value (v : α)
  | cleanup
  deriving Repr, DecidableEq

/-- Attaching to a retained binding may wait for the next invalidation. -/
inductive Startup where
  | eager | invalidated
  deriving Repr, DecidableEq

/-- Removing an owner while retaining the source can republish before cleanup. -/
inductive Removal where
  | quiet | republish
  deriving Repr, DecidableEq

def Removal.notices (policy : Removal) (x : α) : List (Notice α) :=
  match policy with
  | .quiet => [.cleanup]
  | .republish => [.value x, .cleanup]

/-- Each change is a distinct synchronous write. A mount publishes its initial value. -/
def step (startup : Startup) (policy : Removal) : Option α → Event α → Option α × List (Notice α)
  | none, .mount x => (some x, [.value x])
  | none, .attach x => (some x, if startup = .eager then [.value x] else [])
  | some _, .change x => (some x, [.value x])
  | some x, .remove => (none, policy.notices x)
  | current, _ => (current, [])

structure SubscriptionModel (α : Type) where
  startup : Startup
  policy : Removal
  State : Type
  empty : State
  current : State → Option α
  advance : State → Event α → State × List (Notice α)
  emptyLaw : current empty = none
  stepLaw : ∀ s e, ((advance s e).map current id) = step startup policy (current s) e

def managed (startup : Startup) (policy : Removal) (α : Type) : SubscriptionModel α where
  startup := startup
  policy := policy
  State := Option α
  empty := none
  current := id
  advance := step startup policy
  emptyLaw := rfl
  stepLaw := by intros; rfl

namespace SubscriptionModel
variable (m : SubscriptionModel α)

def run (s : m.State) : List (Event α) → m.State × List (Notice α)
  | [] => (s, [])
  | e :: es =>
    let (next, out) := m.advance s e
    let (last, tail) := run next es
    (last, out ++ tail)

theorem silent (s : m.State) (off : m.current s = none) (x : α) :
    (m.advance s (.change x)).2 = [] := by
  have h := m.stepLaw s (.change x)
  rw [off] at h
  exact congrArg Prod.snd h

theorem silentWhileRemoved (s : m.State) (xs : List α) :
    (m.run (m.advance s .remove).1 (xs.map Event.change)).2 = [] := by
  have off : m.current (m.advance s .remove).1 = none := by
    have h := congrArg Prod.fst (m.stepLaw s .remove)
    cases eq : m.current s <;> rw [eq] at h <;> exact h
  generalize (m.advance s .remove).1 = t at *
  induction xs generalizing t with
  | nil => rfl
  | cons x xs ih =>
    have next : m.current (m.advance t (.change x)).1 = none := by
      have h := m.stepLaw t (.change x)
      rw [off] at h
      exact congrArg Prod.fst h
    simp [run, m.silent t off x, ih _ next]

theorem cleanupOnce (s : m.State) (x : α) (on : m.current s = some x) :
    (m.run s [.remove, .remove]).2 = m.policy.notices x := by
  have h := m.stepLaw s .remove
  rw [on] at h
  have off : m.current (m.advance s .remove).1 = none := congrArg Prod.fst h
  have h' := m.stepLaw (m.advance s .remove).1 .remove
  rw [off] at h'
  have first : (m.advance s .remove).2 = m.policy.notices x := congrArg Prod.snd h
  have second : (m.advance (m.advance s .remove).1 .remove).2 = [] := congrArg Prod.snd h'
  simp [run, first, second]

def clean : Notice α → Bool
  | .cleanup => true
  | .value _ => false

/-- Count successful acquisitions independently of the outputs of a model. -/
def starts : Bool → List (Event α) → Nat
  | _, [] => 0
  | false, .mount _ :: es | false, .attach _ :: es => 1 + starts true es
  | _, .remove :: es => starts false es
  | active, _ :: es => starts active es

/-- Every successful acquisition is accounted for by one cleanup or a still-live owner. -/
theorem balance (s : m.State) (es : List (Event α)) :
    (m.run s es).2.countP clean + (m.current (m.run s es).1).isSome.toNat =
      (m.current s).isSome.toNat + starts (m.current s).isSome es := by
  induction es generalizing s with
  | nil => simp [run, starts]
  | cons e es ih =>
    have spec := m.stepLaw s e
    have next : m.current (m.advance s e).1 = (step m.startup m.policy (m.current s) e).1 :=
      congrArg Prod.fst spec
    have out : (m.advance s e).2 = (step m.startup m.policy (m.current s) e).2 :=
      congrArg Prod.snd spec
    have tail := ih (m.advance s e).1
    rw [next] at tail
    simp only [run, List.countP_append, out, Nat.add_assoc, tail]
    cases m.current s <;> cases e <;>
      simp [step, starts, clean] <;>
      cases m.startup <;> cases m.policy <;> simp [Removal.notices, clean]

/-- Any two implementations of the step law with matching policies agree over arbitrary finite histories. -/
theorem agree (other : SubscriptionModel α) (startup : m.startup = other.startup)
    (policy : m.policy = other.policy)
    (es : List (Event α))
    (s : m.State) (t : other.State) (same : m.current s = other.current t) :
    (m.run s es).2 = (other.run t es).2 := by
  induction es generalizing s t with
  | nil => rfl
  | cons e es ih =>
    have h := m.stepLaw s e
    rw [same, startup, policy, ← other.stepLaw t e] at h
    have out : (m.advance s e).2 = (other.advance t e).2 := congrArg Prod.snd h
    simp only [run, out, ih _ _ (congrArg Prod.fst h)]

/-- A concrete counterexample to full observational equivalence. -/
theorem differentRemoval :
    ((managed .invalidated .quiet Nat).run none [.mount 1, .remove]).2 ≠
    ((managed .eager .republish Nat).run none [.mount 1, .remove]).2 := by decide +kernel

theorem differentAttach :
    ((managed .invalidated .quiet Nat).run none [.attach 1]).2 ≠
    ((managed .eager .republish Nat).run none [.attach 1]).2 := by decide +kernel

end SubscriptionModel
end Plankton.Laws
