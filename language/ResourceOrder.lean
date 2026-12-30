import CleanupOrder
import OwnershipEquivalence

namespace Plankton.ResourceOrder
open Lifecycle CleanupOrder

/-- A dependency-first sequence can come from a planner or registration.
Dynamic ownership edges may further constrain a managed disposal plan. -/
inductive Pass where
  | start | retire | rollback
  deriving DecidableEq

def passes (success : Bool) := (schedule success).filterMap fun
  | .publish => none
  | .start => some Pass.start
  | .retire => some Pass.retire
  | .rollback => some Pass.rollback

open SharedOwnership VersionScope

/-- Snapshot hooks agree with the managed runtime's membership tests. -/
def publicationHook (old next : Bool) : Option Hook :=
  if applies old next .retire then some .release
  else if applies old next .start then some .acquire
  else none

theorem sameHooks (old next : Bool) :
    publicationHook old next = hook (transition old next) := by
  cases old <;> cases next <;> rfl

def backwards : Pass → Bool
  | .start => false
  | .retire | .rollback => true

def traversal (pass : Pass) (forward reverse : α) :=
  if backwards pass then reverse else forward

def order (pass : Pass) (xs : List α) := traversal pass xs xs.reverse

theorem exactPasses : passes true = [.retire, .start] ∧ passes false = [.rollback] := by decide

/-- A fresh handle may capture only earlier handles in this registry. -/
inductive Registered : Edges → List Nat → Prop where
  | empty : Registered [] []
  | add {deps ids token inputs} : Registered deps ids → token ∉ ids → inputs ⊆ ids →
      Registered (inputs.map (fun d => (token,d)) ++ deps) (ids ++ [token])

theorem Registered.declared {deps ids} (h : Registered deps ids) :
    ∀ a b, (a,b) ∈ deps → a ∈ ids := by
  induction h with
  | empty => simp
  | add _ _ _ ih =>
    intro a b edge
    rcases List.mem_append.mp edge with new | old
    · obtain ⟨_,_,eq⟩ := List.mem_map.mp new
      cases eq
      simp
    · exact List.mem_append.mpr (.inl (ih a b old))

theorem Registered.ready {deps ids} (h : Registered deps ids) : Acquired deps ids := by
  induction h with
  | empty => exact ⟨by simp, by simp⟩
  | @add deps ids token inputs prev fresh known ih =>
    constructor
    · simp [List.nodup_append, ih.unique]
      exact fun a mem eq => fresh (eq ▸ mem)
    intro a b edge _
    rcases List.mem_append.mp edge with new | old
    · obtain ⟨d,hd,eq⟩ := List.mem_map.mp new
      cases eq
      exact ⟨ids,[],rfl,known hd⟩
    · obtain ⟨l,r,eq,mem⟩ := ih.ready a b old (prev.declared a b old)
      exact ⟨l,r ++ [token],by simp [eq],mem⟩

def active (deps : Edges) (live : List Nat) :=
  deps.filter fun e => live.contains e.1

/-- Dormant declarations are skipped. Every live dependency must have
been included by transitive demand before we run the hooks. -/
theorem project {deps ids live} (h : Acquired deps ids) (closed : Closed deps live) :
    Acquired (active deps live) (ids.filter live.contains) := by
  refine ⟨List.Pairwise.filter _ h.unique, ?_⟩
  intro a b edge member
  have e := (List.mem_filter.mp edge).1
  obtain ⟨l,r,eq,mem⟩ := h.ready a b e (List.mem_filter.mp member).1
  have ha : a ∈ live := by simpa using (List.mem_filter.mp member).2
  have hb := closed a b e ha
  exact ⟨l.filter live.contains,r.filter live.contains,by simp [eq,ha],by simp [mem,hb]⟩

theorem retirement {deps ids old next} (h : Registered deps ids)
    (known : old ⊆ ids) (before : Closed deps old) (after : Closed deps next) :
    Safe (active deps old) (retiring (order .retire (ids.filter old.contains)) next) := by
  have mounted : ∀ a b, (a,b) ∈ active deps old → a ∈ ids.filter old.contains := by
    intro a b edge
    have mem : a ∈ old := by simpa using (List.mem_filter.mp edge).2
    simp [mem, known mem]
  apply filtered ((project h.ready before).reverse mounted).safe
  exact fun a b e => after a b (List.mem_filter.mp e).1

/-- Captures are observed by membership. Duplicate paths through a diamond
may be collapsed, as in the native adapter's `remember`. -/
def expand (cache : Nat → List Nat) (roots : List Nat) :=
  roots.flatMap fun x => x :: cache x

def Complete (deps : Edges) (ids : List Nat) (cache : Nat → List Nat) :=
  ∀ x ∈ ids, (x :: cache x) ⊆ ids ∧ Closed deps (x :: cache x)

theorem Complete.demand {deps ids cache roots} (ok : Complete deps ids cache)
    (known : roots ⊆ ids) :
    expand cache roots ⊆ ids ∧ Closed deps (expand cache roots) := by
  constructor
  · intro a mem
    obtain ⟨x,hx,ha⟩ := List.mem_flatMap.mp mem
    exact (ok x (known hx)).1 ha
  intro a b edge mem
  obtain ⟨x,hx,ha⟩ := List.mem_flatMap.mp mem
  exact List.mem_flatMap.mpr ⟨x,hx,(ok x (known hx)).2 a b edge ha⟩

theorem emptyCache : Complete [] [] (fun _ => []) := by simp [Complete]

/-- Appending a declaration leaves all earlier caches valid. -/
theorem Complete.add {deps ids cache token inputs} (ok : Complete deps ids cache)
    (registered : Registered deps ids) (fresh : token ∉ ids) (known : inputs ⊆ ids) :
    Complete (inputs.map (fun d => (token,d)) ++ deps) (ids ++ [token])
      (fun x => if x = token then expand cache inputs else cache x) := by
  obtain ⟨subset,closed⟩ := ok.demand known
  intro x hx
  by_cases eq : x = token
  · subst x
    simp only [ite_true]
    constructor
    · intro a ha
      rcases List.mem_cons.mp ha with rfl | m
      · simp
      · exact List.mem_append.mpr (.inl (subset m))
    intro a b edge ha
    rcases List.mem_append.mp edge with new | old
    · obtain ⟨d,hd,h⟩ := List.mem_map.mp new
      cases h
      exact List.mem_cons_of_mem _ (List.mem_flatMap.mpr ⟨b,hd,by simp⟩)
    rcases List.mem_cons.mp ha with rfl | m
    · exact False.elim (fresh (registered.declared _ _ old))
    exact List.mem_cons_of_mem _ (closed a b old m)
  simp only [eq, ite_false]
  have earlier : x ∈ ids := by simpa [eq] using hx
  obtain ⟨sub,cl⟩ := ok x earlier
  refine ⟨fun _ ha => List.mem_append.mpr (.inl (sub ha)), ?_⟩
  intro a b edge ha
  rcases List.mem_append.mp edge with new | old
  · obtain ⟨_,_,h⟩ := List.mem_map.mp new
    cases h
    exact False.elim (fresh (sub ha))
  exact cl a b old ha

theorem replacement {deps ids cache old next} (reg : Registered deps ids)
    (ok : Complete deps ids cache) (before : old ⊆ ids) (after : next ⊆ ids) :
    Safe (active deps (expand cache old))
      (retiring (order .retire (ids.filter (expand cache old).contains)) (expand cache next)) :=
  retirement reg (ok.demand before).1 (ok.demand before).2 (ok.demand after).2

/-- A child edge points from the child to its owner for release. The scan
has already seen the owner. A child in that prefix needs the full planner. -/
def scan (children : Edges) (seen : List Nat) : List Nat → Bool
  | [] => true
  | owner :: rest =>
    let registered := owner :: seen
    !(children.any fun (child,parent) => parent == owner && registered.contains child) &&
      scan children registered rest

def aligned (children : Edges) (ids : List Nat) : Prop :=
  ∀ l owner r child, ids = l ++ owner :: r → (child,owner) ∈ children →
    (owner :: l).contains child = false

theorem scanAligned {children ids} (ok : scan children [] ids = true) :
    aligned children ids := by
  intro l owner r child cut edge
  subst ids
  suffices ∀ seen, scan children seen (l ++ owner :: r) = true →
      (owner :: l ++ seen).contains child = false from by simpa using this [] ok
  clear ok
  induction l with
  | nil =>
    intro seen h
    have no := (Bool.and_eq_true_iff.mp h).1
    cases bad : (owner :: seen).contains child with
    | false => exact bad
    | true =>
      have yes : children.any (fun (c,p) => p == owner && (owner :: seen).contains c) = true :=
        List.any_eq_true.mpr ⟨(child,owner),edge,by simpa using bad⟩
      simp only [yes, Bool.not_true, Bool.false_eq_true] at no
  | cons a rest ih =>
    intro seen h
    have skip := ih (a :: seen) (Bool.and_eq_true_iff.mp h).2
    simp at skip ⊢
    grind

/-- Missing children of a failed draft have no release hook. -/
theorem fastOrder {deps children ids} (h : Acquired deps ids)
    (owners : ∀ c p, (c,p) ∈ children → p ∈ ids) (ok : aligned children ids) :
    Ordered (active (deps ++ children) ids) (order .retire ids) := by
  apply Acquired.reverse
  · refine ⟨h.unique, ?_⟩
    intro a b edge ha
    rcases List.mem_append.mp (List.mem_filter.mp edge).1 with dep | child
    · exact h.ready a b dep ha
    obtain ⟨l,r,cut⟩ := List.mem_iff_append.mp (owners a b child)
    have outside : a ∉ b :: l := by simpa using ok l b r a cut child
    have later : a ∈ r := by
      simp [cut] at ha
      simp at outside
      exact (ha.resolve_left outside.2).resolve_left outside.1
    obtain ⟨xs,ys,e⟩ := List.mem_iff_append.mp later
    exact ⟨l ++ b :: xs,ys,by simp [cut,e],by simp⟩
  · intro a b edge
    simpa using (List.mem_filter.mp edge).2

end Plankton.ResourceOrder
