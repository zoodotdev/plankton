import Planning

namespace Plankton.Acquisition
open Planning

/-- Each surrounding root is fresh. Its captures resolve to identities
already available. The bound is interpreter fuel for visiting these edges. -/
inductive Prepared (g : Graph) : List Nat → List Nat → Nat → Prop where
  | nil {done n} : Prepared g [] done n
  | cons {x xs done n} : g.shadowed x = false → g.key x ∉ done.map g.key →
      (g.children x).length ≤ n → (g.children x).map g.key ⊆ done.map g.key →
      Prepared g xs (x :: done) n → Prepared g (x :: xs) done (n+1)

private theorem covered (g : Graph) (x : Nat) (xs done : List Nat) (n : Nat)
    (fresh : g.key x ∉ done.map g.key) (fuel : xs.length ≤ n)
    (known : xs.map g.key ⊆ done.map g.key) :
    walk g n xs [g.key x] done = .ok done := by
  induction xs generalizing n with
  | nil => simp [walk]
  | cons y ys ih =>
    cases n with
    | zero => simp at fuel
    | succ m =>
      have hy : g.key y ∈ done.map g.key := known (by simp)
      have diff : g.key y ≠ g.key x := fun h => fresh (h ▸ hy)
      have tail := ih m (by simpa using fuel)
        (fun _ h => known (List.mem_cons_of_mem _ h))
      cases h : g.shadowed y <;>
        simp only [walk,casesVisit,h,List.contains_iff_mem,List.mem_singleton,
          diff,hy,Bool.false_eq_true,ite_true,ite_false,tail]

theorem Prepared.exactOrder {g xs done n} (h : Prepared g xs done n) :
    walk g n xs [] done = .ok (xs.reverse ++ done) := by
  induction h with
  | nil => simp [walk]
  | @cons x _ _ _ live fresh fuel known _ ih =>
    have ok := covered g x _ _ _ fresh fuel known
    simp only [walk,casesVisit,live,List.contains_iff_mem,List.not_mem_nil,
      fresh,Bool.false_eq_true,ite_false,ok]
    simpa [List.reverse_cons] using ih

def Inside (g : Graph) (base : List Nat) (region : Nat → Prop) (xs : List Nat) :=
  ∀ x ∈ xs, region x ∧ g.key x ∉ base.map g.key

/-- Independent keys already acquired cannot change the center's decisions.
This also preserves rejection and the identity of a reported cycle. -/
theorem preload (g : Graph) (base : List Nat)
    {region : Nat → Prop} (edges : ∀ x, region x → Inside g base region (g.children x)) (fuel : Nat)
    (roots active done : List Nat) (free : Inside g base region roots) :
    walk g fuel roots active (done ++ base) =
      (walk g fuel roots active done).map (· ++ base) := by
  induction fuel generalizing roots active done with
  | zero => cases roots <;> rfl
  | succ n ih =>
    cases roots with
    | nil => rfl
    | cons x xs =>
      obtain ⟨inside,miss⟩ := free x (by simp)
      have tail : Inside g base region xs := fun y h => free y (by simp [h])
      simp only [walk]
      have test : ((done ++ base).map g.key).contains (g.key x) =
          (done.map g.key).contains (g.key x) := by simp [miss]
      simp only [test]
      cases decideVisit (g.shadowed x) (active.contains (g.key x)) ((done.map g.key).contains (g.key x)) with
      | cycle => rfl
      | skip => exact ih _ _ _ tail
      | expand =>
        rw [ih _ _ _ (edges x inside)]
        cases walk g n (g.children x) (g.key x :: active) done with
        | error => rfl
        | ok mid => exact ih xs active (x::mid) tail

/-- The reference walker spends one unit of outer fuel per root.
Successful child calls reuse that budget independently. -/
private theorem append (g : Graph) (fuel : Nat) (roots rest done mid : List Nat)
    (ok : walk g fuel roots [] done = .ok mid) :
    walk g fuel (roots ++ rest) [] done = walk g (fuel - roots.length) rest [] mid := by
  induction fuel generalizing roots done with
  | zero =>
    cases roots with
    | nil => simp [walk] at ok; subst mid; rfl
    | cons => simp [walk] at ok
  | succ n ih =>
    cases roots with
    | nil => simp [walk] at ok; subst mid; rfl
    | cons x xs =>
      simp only [List.cons_append,walk,List.length_cons,Nat.succ_sub_succ_eq_sub] at ok ⊢
      cases action : decideVisit (g.shadowed x) ([].contains (g.key x)) ((done.map g.key).contains (g.key x)) with
      | cycle => simp only [action] at ok; contradiction
      | skip => apply ih; simp only [action] at ok; exact ok
      | expand =>
        cases child : walk g n (g.children x) [g.key x] done with
        | error => simp only [action,child] at ok; contradiction
        | ok next => apply ih; simp only [action,child] at ok; exact ok

/-- A successful center plan and two independent frames reproduce the full
completion list exactly, including the order of the unchanged siblings. -/
theorem equivalent (g : Graph) (left center right done : List Nat) (fuel : Nat)
    {region : Nat → Prop}
    (before : Prepared g left [] (left.length + fuel))
    (after : Prepared g right (done ++ left.reverse) (fuel - center.length))
    (separate : Inside g left.reverse region center)
    (closed : ∀ x, region x → Inside g left.reverse region (g.children x))
    (plan : walk g fuel center [] [] = .ok done) :
    walk g (left.length + fuel) (left ++ (center ++ right)) [] [] =
      .ok (right.reverse ++ (done ++ left.reverse)) := by
  have l := before.exactOrder
  rw [append _ _ _ _ _ _ l, List.append_nil, Nat.add_sub_cancel_left]
  have mid : walk g fuel center [] left.reverse = .ok (done ++ left.reverse) := by
    simpa [plan, Except.map] using preload g left.reverse closed fuel center [] [] separate
  rw [append _ _ _ _ _ _ mid]
  exact after.exactOrder

end Plankton.Acquisition
