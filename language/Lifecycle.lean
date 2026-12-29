import Planning
import RegistryLaws

namespace Plankton.Lifecycle
open Planning

inductive Acquisition where
  | create | reuse | reject
  deriving DecidableEq

def acquire (mounted changed : Bool) : Acquisition :=
  if mounted then (if changed then .reject else .reuse) else .create

def replaceChildren (target : Bool) (current replacement : α) :=
  if target then replacement else current

theorem reuseIff (mounted changed : Bool) :
    acquire mounted changed = .reuse ↔ mounted = true ∧ changed = false := by
  cases mounted <;> cases changed <;> decide

/-- The old and draft maps have at most one entry per key. A retained owner
never starts twice and never participates in rollback. -/
inductive Stage where
  | publish | retire | start | rollback
  deriving DecidableEq, Repr

def schedule (success : Bool) : List Stage :=
  if success then [.publish, .retire, .start] else [.rollback]

def applies (old draft : Bool) : Stage → Bool
  | .publish => true
  | .retire => old && !draft
  | .start | .rollback => draft && !old

/-- Specialize membership to the map being iterated. Retire iterates the old
order, start and rollback iterate the draft in their respective orders. -/
def filterBy (stage : Stage) (test : String) :=
  let f := if stage == .retire then fun b => applies true b stage else fun b => applies b true stage
  match f false, f true with
  | true, false => "!" ++ test
  | false, true => test
  | true, true => "true"
  | false, false => "false"

def actions (success old draft : Bool) :=
  (schedule success).filter (applies old draft)

theorem rollbackOnlyNew (old draft : Bool) :
    actions false old draft = if draft && !old then [.rollback] else [] := by
  cases old <;> cases draft <;> decide

theorem retained (success : Bool) :
    actions success true true = if success then [.publish] else [] := by
  cases success <;> decide

theorem startIff (success old draft : Bool) :
    .start ∈ actions success old draft ↔ success = true ∧ old = false ∧ draft = true := by
  cases success <;> cases old <;> cases draft <;> decide

theorem retireIff (success old draft : Bool) :
    .retire ∈ actions success old draft ↔ success = true ∧ old = true ∧ draft = false := by
  cases success <;> cases old <;> cases draft <;> decide

/-- Tie the generated publication instruction to the atomic registry model. -/
theorem publication (old : Laws.Published α) (result : Except String (Laws.Draft α)) :
    (Laws.atomic α).settle old result =
      if .publish ∈ schedule result.isOk then
        match result with
        | .ok d => Laws.publish old d
        | .error _ => old
      else old := by
  cases result <;> rfl

inductive Cleanup where
  | stop | dispose

def cleanup : List Cleanup := [.stop, .dispose]

inductive Write where
  | clearAbsent | commitSources | graph

def batch : List Write := [.clearAbsent, .commitSources, .graph]

/-- A cell is absent or holds one revision of its sources and metadata.
Only the end of the batch is visible to the observer in the model. -/
def applyWrite (draft current : Option α) : Write → Option α
  | .clearAbsent => if draft.isNone then none else current
  | .commitSources => draft.or current
  | .graph => current

def observed (success : Bool) (previous draft : Option α) :=
  if .publish ∈ schedule success then batch.foldl (applyWrite draft) previous else previous

theorem observation (success : Bool) (previous draft : Option α) :
    observed success previous draft = if success then draft else previous := by
  cases success <;> cases draft <;> rfl

theorem sameRevision (success : Bool) (a a' : Option α) (b b' : Option β) :
    (observed success a a', observed success b b') =
      if success then (a', b') else (a, b) := by
  rw [observation, observation]
  cases success <;> rfl

inductive Phase where
  | idle | acquiring | settling | disposed
  deriving DecidableEq

def readable (phase : Phase) := phase != .acquiring

theorem readableIff (phase : Phase) :
    readable phase = true ↔ phase ≠ .acquiring := by
  cases phase <;> decide

/-- Lifetime edges point from the resource that must release first to the
one it needs. An owner needs its dependency, a child needs its owner. -/
inductive Link where
  | dependency | child

def precedence (link : Link) (owner other : α) : α × α :=
  match link with
  | .dependency => (owner, other)
  | .child => (other, owner)

/-- Reuse the planner on release prerequisites, with no groups or shadows. -/
def releaseGraph (edges : List (Nat × Nat)) : Graph where
  key := id
  shadowed := fun _ => false
  kind := fun _ => .factory
  dependencies := fun k => (edges.filter (·.2 == k)).map Prod.fst
  members := fun _ => []

theorem releaseBefore (edges : List (Nat × Nat)) (a b : Nat) (edge : (a,b) ∈ edges)
    {fuel roots done} (ok : walk (releaseGraph edges) fuel roots [] [] = .ok done)
    (live : b ∈ executable (releaseGraph edges) done) :
    ∃ left right, executable (releaseGraph edges) done = left ++ b :: right ∧ a ∈ left := by
  have child : a ∈ (releaseGraph edges).children b := by
    change a ∈ ((edges.filter (·.2 == b)).map Prod.fst)
    exact List.mem_map.mpr ⟨(a,b), by simp [edge], rfl⟩
  simpa [releaseGraph] using (planned ok).earlier b a live child rfl (fun _ _ => rfl)

end Plankton.Lifecycle
