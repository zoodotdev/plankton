import PlanktonPrelude
import Laws

namespace Plankton.Laws

structure ServiceModel (α : Type) where
  resolve : List α → Resolution α
  absent : resolve [] = .missing
  single : ∀ x, resolve [x] = .ready x
  multiple : ∀ x y xs, resolve (x :: y :: xs) = .conflict x y xs

def cardinality (α : Type) : ServiceModel α where
  resolve := Prelude.resolve
  absent := rfl
  single _ := rfl
  multiple _ _ _ := rfl

/-- Any lawful service agrees with resolving a facet of provider values,
including when precedence or binding keys eliminate a provider. -/
theorem ServiceModel.viaFacet (m : ServiceModel α) (f : FacetModel α)
    (old : f.State) (xs : List (Input α)) :
    Prelude.resolve (f.read (f.publish old xs)) = m.resolve ((effective xs).map Input.value) := by
  rw [f.publishLaw]
  generalize (effective xs).map Input.value = values
  match values with
  | [] => exact m.absent.symm
  | [x] => exact (m.single x).symm
  | x :: y :: rest => exact (m.multiple x y rest).symm

theorem ServiceModel.readyIff (m : ServiceModel α) (xs : List α) (x : α) :
    m.resolve xs = .ready x ↔ xs = [x] := by
  match xs with
  | [] => simp [m.absent]
  | [_] => simp [m.single]
  | _ :: _ :: _ => simp [m.multiple]

/-- Sorting preserves every equal-rank subsequence, including repeated inputs. -/
theorem stableRank (xs : List (Input α)) (r : Rank) :
    (ordered xs).filter (·.rank == r) = xs.filter (·.rank == r) := by
  have bucket (a b : Rank) :
      (xs.filter (·.rank == a)).filter (·.rank == b) =
        if a == b then xs.filter (·.rank == a) else [] := by
    induction xs with
    | nil => simp
    | cons x xs ih =>
      by_cases ha : x.rank = a
      · by_cases hab : a = b <;> simp [ha, hab] at ih ⊢ <;> exact ih
      · simpa [ha] using ih
  cases r <;> simp [ordered, priorityOrder, List.filter_append, bucket]

/-- After planning, each occurrence names the owner and its transitive captures.
The planner has already rejected cycles and selected a definition per key. -/
structure Demand where
  owner : String
  captures : List String := []
  deriving Repr

private def unique : List String → List String
  | [] => []
  | k :: ks => k :: (unique ks).filter (· != k)

private theorem unique_mem (k : String) (ks : List String) :
    k ∈ unique ks ↔ k ∈ ks := by
  induction ks with
  | nil => simp [unique]
  | cons x xs ih => by_cases h : k = x <;> simp [unique, ih, h]

def liveKeys (roots : List Demand) : List String :=
  unique (roots.flatMap fun d => d.captures ++ [d.owner])

theorem oneLifetime (roots : List Demand) : (liveKeys roots).Nodup := by
  unfold liveKeys
  generalize List.flatMap _ roots = ks
  induction ks with
  | nil => simp [unique]
  | cons k ks ih => exact List.nodup_cons.mpr ⟨by simp, ih.filter _⟩

theorem reachable (roots : List Demand) (key : String) :
    key ∈ liveKeys roots ↔ ∃ d ∈ roots, key ∈ d.captures ∨ key = d.owner := by
  simp [liveKeys, unique_mem]

/-- Grouping changes neither the selected keys nor their order. -/
theorem regroup (a b c : List Demand) :
    liveKeys ((a ++ b) ++ c) = liveKeys (a ++ (b ++ c)) := by
  rw [List.append_assoc]

/-- Identity is (key, birth revision). The payload is the whole published value. -/
structure Published (α : Type) where
  revision : Nat
  birth : String → Option Nat
  value : α

structure Draft (α : Type) where
  roots : List Demand
  value : α

def publish (old : Published α) (draft : Draft α) : Published α where
  revision := old.revision + 1
  birth key :=
    if key ∈ liveKeys draft.roots then some ((old.birth key).getD (old.revision + 1))
    else none
  value := draft.value

/-- Only successful acquisition may change the observable graph. The error case
models registry rollback, not compensation for arbitrary effects in host code. -/
structure RegistryModel (α : Type) where
  settle : Published α → Except String (Draft α) → Published α
  rollback : ∀ old msg, settle old (.error msg) = old
  commit : ∀ old draft, settle old (.ok draft) = publish old draft

def atomic (α : Type) : RegistryModel α where
  settle old result := match result with
    | .error _ => old
    | .ok draft => publish old draft
  rollback _ _ := rfl
  commit _ _ := rfl

namespace RegistryModel
variable (m : RegistryModel α) (old : Published α)

theorem retained (draft : Draft α) (k : String) (id : Nat)
    (was : old.birth k = some id) (live : k ∈ liveKeys draft.roots) :
    (m.settle old (.ok draft)).birth k = some id := by
  simp [m.commit, publish, live, was]

theorem releasedIff (draft : Draft α) (k : String) :
    (m.settle old (.ok draft)).birth k = none ↔
      ¬ ∃ d ∈ draft.roots, k ∈ d.captures ∨ k = d.owner := by
  rw [← reachable]
  simp [m.commit, publish]

theorem acquired (draft : Draft α) (k : String)
    (was : old.birth k = none) (live : k ∈ liveKeys draft.roots) :
    (m.settle old (.ok draft)).birth k = some (old.revision + 1) := by
  simp [m.commit, publish, live, was]

/-- A valid snapshot has no future births. Even if a name is reused,
removing and then reacquiring it cannot revive its previous identity. -/
theorem freshAfterGap (gone back : Draft α) (k : String) (id : Nat)
    (valid : ∀ key stamp, old.birth key = some stamp → stamp ≤ old.revision)
    (was : old.birth k = some id) (absent : k ∉ liveKeys gone.roots)
    (live : k ∈ liveKeys back.roots) :
    (m.settle (m.settle old (.ok gone)) (.ok back)).birth k ≠ some id := by
  have bound := valid k id was
  simp [m.commit, publish, absent, live]
  omega

/-- A surviving consumer pins its captured instance even when all other
consumers and direct occurrences disappear. -/
theorem pinned (draft : Draft α) (consumer : Demand) (k : String) (id : Nat)
    (was : old.birth k = some id) (mounted : consumer ∈ draft.roots)
    (uses : k ∈ consumer.captures) :
    (m.settle old (.ok draft)).birth k = some id :=
  m.retained old draft k id was ((reachable _ _).2 ⟨consumer, mounted, .inl uses⟩)

/-- Replacing children retains the slot and every captured dependency. -/
theorem replace (owner : Demand) (children others : List Demand) (v : α)
    (k : String) (id : Nat) (was : old.birth k = some id)
    (kept : k = owner.owner ∨ k ∈ owner.captures) :
    (m.settle old (.ok ⟨owner :: children ++ others, v⟩)).birth k = some id :=
  m.retained old _ k id was ((reachable _ _).2 ⟨owner, by simp, kept.symm⟩)

/-- Two projections read one revision. A failed acquisition exposes neither
part of the draft, and a successful one exposes both. -/
theorem coherent (result : Except String (Draft α)) (f : α → β) (g : α → γ) :
    let value := (m.settle old result).value
    (f value, g value) = match result with
      | .error _ => (f old.value, g old.value)
      | .ok d => (f d.value, g d.value) := by
  cases result <;> simp [m.rollback, m.commit, publish]

end RegistryModel
end Plankton.Laws
