namespace Plankton.Planning

inductive Kind where
  | factory | binding | group

inductive Edges where
  | named | indexed | none

/-- Each shape determines which edges to follow and whether to emit an item. -/
def layout : Kind → Edges × Bool
  | .factory => (.named, true)
  | .binding => (.none, true)
  | .group => (.indexed, false)

/-- Node ids identify definitions. Different definitions can share a registry key.
The host supplies stable identity and ordered edges without acquiring anything. -/
structure Graph where
  key : Nat → Nat
  shadowed : Nat → Bool
  kind : Nat → Kind
  dependencies : Nat → List Nat
  members : Nat → List Nat

def Graph.children (g : Graph) (x : Nat) :=
  match (layout (g.kind x)).1 with
  | .named => g.dependencies x
  | .indexed => g.members x
  | .none => []

def Graph.group (g : Graph) (x : Nat) := !(layout (g.kind x)).2

inductive Action where
  | skip | cycle | expand
  deriving Repr, DecidableEq

/-- The decision tree is interpreted in Lean and lowered to short-circuit
guards in TypeScript. This keeps the host from touching a discarded subtree. -/
inductive Test where
  | shadowed | active | completed

inductive Rule where
  | stop (action : Action)
  | guard (test : Test) (yes no : Rule)

def visitRule : Rule :=
  .guard .shadowed (.stop .skip)
    (.guard .active (.stop .cycle)
      (.guard .completed (.stop .skip) (.stop .expand)))

def Rule.run (test : Test → Bool) : Rule → Action
  | .stop a => a
  | .guard t yes no => if test t then yes.run test else no.run test

/-- Completed dependencies outside the active path need no recursive visit. -/
theorem registeredSkip (shadow : Bool) :
    visitRule.run (fun | .shadowed => shadow | .active => false | .completed => true) = .skip := by
  cases shadow <;> rfl

def decideVisit (shadowed active completed : Bool) :=
  visitRule.run fun
    | .shadowed => shadowed
    | .active => active
    | .completed => completed

@[simp] theorem casesVisit (s a c : Bool) :
    decideVisit s a c = (if s then .skip else if a then .cycle else if c then .skip else .expand) :=
  by cases s <;> cases a <;> cases c <;> rfl

inductive Failure where
  | exhausted
  | cycle (key : Nat)
  deriving Repr, DecidableEq

/-- Reverse completion order includes groups for deduplication.
Fuel bounds the reference evaluation only. -/
def walk (g : Graph) : Nat → List Nat → List Nat → List Nat → Except Failure (List Nat)
  | _, [], _, done => .ok done
  | 0, _ :: _, _, _ => .error .exhausted
  | fuel + 1, x :: xs, active, done =>
    match decideVisit (g.shadowed x) (active.contains (g.key x)) ((done.map g.key).contains (g.key x)) with
    | .skip => walk g fuel xs active done
    | .cycle => .error (.cycle (g.key x))
    | .expand =>
      match walk g fuel (g.children x) (g.key x :: active) done with
      | .error e => .error e
      | .ok mid => walk g fuel xs active (x :: mid)

def executable (g : Graph) (done : List Nat) := done.reverse.filter (!g.group ·)

/-- Each completed definition has a fresh key and all non-shadowed edges
lead to earlier completions. The tail is the earlier part of the plan. -/
inductive Valid (g : Graph) : List Nat → Prop where
  | empty : Valid g []
  | finish {x done} : Valid g done → g.shadowed x = false →
      g.key x ∉ done.map g.key →
      (∀ y ∈ g.children x, g.shadowed y = false → g.key y ∈ done.map g.key) →
      Valid g (x :: done)

structure Progress (g : Graph) (roots active before after : List Nat) : Prop where
  valid : Valid g after
  preserves : ∀ k ∈ before.map g.key, k ∈ after.map g.key
  separate : ∀ k ∈ active, k ∉ after.map g.key
  covers : ∀ x ∈ roots, g.shadowed x = false → g.key x ∈ after.map g.key

theorem sound (g : Graph) (fuel : Nat) (roots active before after : List Nat)
    (valid : Valid g before) (sep : ∀ k ∈ active, k ∉ before.map g.key)
    (ok : walk g fuel roots active before = .ok after) :
    Progress g roots active before after := by
  induction fuel generalizing roots active before after with
  | zero =>
    cases roots with
    | nil => simp [walk] at ok; subst after; exact ⟨valid, fun _ h => h, sep, by simp⟩
    | cons => simp [walk] at ok
  | succ fuel ih =>
    cases roots with
    | nil => simp [walk] at ok; subst after; exact ⟨valid, fun _ h => h, sep, by simp⟩
    | cons x xs =>
      simp only [walk, casesVisit] at ok
      by_cases shadow : g.shadowed x = true
      · simp [shadow] at ok
        have p := ih xs active before after valid sep ok
        refine ⟨p.valid, p.preserves, p.separate, ?_⟩
        intro y hy
        rcases List.mem_cons.mp hy with rfl | h
        · simp [shadow]
        · exact p.covers y h
      simp at shadow
      by_cases loop : g.key x ∈ active
      · simp [shadow, loop] at ok
      by_cases old : g.key x ∈ before.map g.key
      · simp [shadow, loop, old] at ok
        have p := ih xs active before after valid sep ok
        refine ⟨p.valid, p.preserves, p.separate, ?_⟩
        intro y hy
        rcases List.mem_cons.mp hy with rfl | h
        · exact fun _ => p.preserves _ old
        · exact p.covers y h
      simp only [shadow, Bool.false_eq_true, ite_false, List.contains_iff_mem, loop, old] at ok
      cases child : walk g fuel (g.children x) (g.key x :: active) before with
      | error e => simp [child] at ok
      | ok mid =>
        simp [child] at ok
        have q := ih _ _ _ _ valid (by
          intro k hk
          rcases List.mem_cons.mp hk with rfl | h
          · exact old
          · exact sep k h) child
        have next := Valid.finish q.valid shadow (q.separate _ (by simp)) q.covers
        have p := ih xs active _ after next (by
          intro k hk
          have ne : k ≠ g.key x := fun h => loop (h ▸ hk)
          simp [ne, q.separate k (by simp [hk])]) ok
        refine ⟨p.valid, fun k h => p.preserves k (by simp [q.preserves k h]), p.separate, ?_⟩
        intro y hy
        rcases List.mem_cons.mp hy with rfl | h
        · exact fun _ => p.preserves _ (by simp)
        · exact p.covers y h

theorem backEdge (g : Graph) (fuel x : Nat) (xs active done : List Nat)
    (live : g.shadowed x = false) (loop : g.key x ∈ active) :
    walk g (fuel + 1) (x :: xs) active done = .error (.cycle (g.key x)) := by
  simp [walk, casesVisit, live, loop]

theorem Valid.unique {g : Graph} {done} (h : Valid g done) :
    ((executable g done).map g.key).Nodup := by
  have all : (done.map g.key).Nodup := by
    induction h with
    | empty => simp
    | finish _ _ fresh _ ih => exact List.nodup_cons.mpr ⟨fresh, ih⟩
  rw [executable, List.filter_reverse, List.map_reverse]
  apply List.pairwise_reverse.mpr
  apply List.Pairwise.imp (fun h => Ne.symm h)
  exact (List.pairwise_map.mpr
    ((List.pairwise_map.mp all).filter _))

/-- For a dependency key that cannot denote a group, projection preserves
an earlier witness. Aliased keys guarantee identity by key, not definition. -/
theorem Valid.earlier {g : Graph} {done} (h : Valid g done) (x y : Nat)
    (member : x ∈ executable g done) (edge : y ∈ g.children x)
    (live : g.shadowed y = false) (owner : ∀ z, g.key z = g.key y → g.group z = false) :
    ∃ left right, executable g done = left ++ x :: right ∧ g.key y ∈ left.map g.key := by
  induction h with
  | empty => simp [executable] at member
  | @finish a tail _ _ _ ready ih =>
    have eq : executable g (a :: tail) =
        executable g tail ++ [a].filter (!g.group ·) := by
      simp [executable]
    rw [eq] at member ⊢
    rcases List.mem_append.mp member with old | last
    · obtain ⟨l, r, e, k⟩ := ih old
      exact ⟨l, r ++ [a].filter (!g.group ·), by simp [e], k⟩
    · simp at last
      obtain ⟨rfl, showItem⟩ := last
      obtain ⟨z, hz, key⟩ := List.mem_map.mp (ready y edge live)
      refine ⟨executable g tail, [], by simp [showItem], List.mem_map.mpr ⟨z, ?_, key⟩⟩
      simp [executable, hz, owner z key]

theorem planned {g : Graph} {fuel roots done}
    (ok : walk g fuel roots [] [] = .ok done) : Valid g done :=
  (sound g fuel roots [] [] done .empty (by simp) ok).valid

/-- Follow edges of the winning definitions only. Discarded definitions can
contain arbitrary cycles and must not participate in this relation. -/
def Requires (g : Graph) (done : List Nat) (dependency consumer : Nat) : Prop :=
  ∃ x ∈ done, g.key x = consumer ∧
    ∃ y ∈ g.children x, g.shadowed y = false ∧ g.key y = dependency

theorem Valid.closed {g : Graph} {done d k} (h : Valid g done)
    (edge : Requires g done d k) : d ∈ done.map g.key := by
  induction h with
  | empty => simp [Requires] at edge
  | @finish a tail _ _ _ ready ih =>
    obtain ⟨x, hx, eq, y, hy, live, rfl⟩ := edge
    apply List.mem_cons_of_mem
    rcases List.mem_cons.mp hx with rfl | old
    · exact ready y hy live
    · exact ih ⟨x, old, eq, y, hy, live, rfl⟩

/-- No infinite chain (in particular no cycle) can start at a completed key.
The whole plan stays fixed while induction peels off its last completion. -/
theorem Valid.acyclic {g : Graph} {done} (h : Valid g done) :
    ∀ k ∈ done.map g.key, Acc (Requires g done) k := by
  induction h with
  | empty => simp
  | @finish a tail prior _ fresh ready ih =>
    have lift : ∀ k ∈ tail.map g.key, Acc (Requires g (a :: tail)) k := by
      intro k hk
      induction ih k hk with
      | intro k _ sub =>
        constructor
        intro d hd
        obtain ⟨x, hx, eq, edge⟩ := hd
        rcases List.mem_cons.mp hx with rfl | old
        · exact False.elim (fresh (eq.symm ▸ hk))
        have rel : Requires g tail d k := ⟨x, old, eq, edge⟩
        exact sub d rel (prior.closed rel)
    intro k hk
    rcases List.mem_cons.mp hk with rfl | old
    · constructor
      intro d hd
      obtain ⟨x, hx, eq, y, hy, live, rfl⟩ := hd
      rcases List.mem_cons.mp hx with rfl | old
      · exact lift _ (ready y hy live)
      · exact False.elim (fresh (List.mem_map.mpr ⟨x, old, eq⟩))
    · exact lift k old

end Plankton.Planning
