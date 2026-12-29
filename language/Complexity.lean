import MeasuredTree

namespace Plankton.Cost
open Change
variable {α : Type}

section
open Indexed

/-- Count one transfer for each pop paired with a push. -/
def transfers : Nat → Side α → Side α → Side α × Side α × Nat
  | 0, a, b => (a,b,0)
  | _ + 1, [], b => ([],b,0)
  | n + 1, (e,_) :: a, b =>
    let (l,r,k) := transfers n a (push e b)
    (l,r,k+1)

theorem transfers_exact (n : Nat) (a b : Side α) :
    transfers n a b = ((shift n a b).1, (shift n a b).2, min n a.length) := by
  induction n generalizing a b with
  | zero => simp [transfers, shift]
  | succ n ih =>
    cases a with
    | nil => simp [transfers, shift]
    | cons e a => simp [transfers, shift, ih, Nat.succ_min_succ]

def width (z : Cursor α) := (top z.left).size + (top z.right).size

def distance (z : Cursor α) (i : Nat) :=
  let here := (top z.left).size
  let there := min (width z) i
  (here - there) + (there - here)

def seekCount (z : Cursor α) (i : Nat) : Cursor α × Nat :=
  let p := (top z.left).size
  if i ≤ p then
    let (l,r,k) := transfers (p-i) z.left z.right
    (⟨l,r⟩,k)
  else
    let (r,l,k) := transfers (i-p) z.right z.left
    (⟨l,r⟩,k)

private theorem depth (xs : List (Entry α)) : (build xs).length = xs.length := by
  induction xs with
  | nil => rfl
  | cons e xs ih => exact congrArg Nat.succ ih

theorem seek_exact {z : Cursor α} {xs} (h : Represents z xs) (i : Nat) :
    seekCount z i = (seek z i, distance z i) ∧ distance z i ≤ xs.length := by
  obtain ⟨l,r,rfl,rfl⟩ := h
  simp only [seekCount, seek, distance, width, size_build, transfers_exact, depth,
    List.length_append, List.length_reverse]
  split <;> constructor <;> first | omega | congr 1 <;> omega

end

open Measured

def height : Tree α → Nat
  | .leaf .. => 0
  | .node _ _ l r => max (height l) (height r) + 1

private theorem descend {t : Tree α} (v : Valid t) (h : 0 < height t) :
    ∃ c : Tree α, Valid c ∧ height t = height c + 1 ∧
      0 < size c ∧ 4 * size c ≤ 3 * size t := by
  cases v with
  | tip => contradiction
  | @link l r vl vr ok pos =>
    unfold balanced at ok
    change ∃ c : Tree α, Valid c ∧ max (height l) (height r) + 1 = height c + 1 ∧
      0 < size c ∧ 4 * size c ≤ 3 * (size l + size r)
    by_cases dir : height l ≤ height r
    · exact ⟨r,vr,by omega,by omega,by omega⟩
    · exact ⟨l,vl,by omega,pos,by omega⟩

private theorem levels {t : Tree α} (v : Valid t) (k : Nat) (s : size t ≤ 2^k) :
    height t ≤ 3*k := by
  induction k generalizing t with
  | zero =>
    apply Nat.le_of_not_lt
    intro h
    obtain ⟨a,_,_,_,_⟩ := descend v (by omega)
    simp at s
    omega
  | succ k ih =>
    by_cases short : height t ≤ 3
    · omega
    obtain ⟨a,va,_,_,_⟩ := descend v (by omega)
    obtain ⟨b,vb,_,_,_⟩ := descend va (by omega)
    obtain ⟨c,vc,_,_,_⟩ := descend vb (by omega)
    rw [Nat.pow_succ] at s
    have := ih vc (by omega)
    omega

def limit (n : Nat) := 3 * (n.log2 + 1)

theorem logarithmic {t : Tree α} (v : Valid t) : height t ≤ limit (size t) :=
  levels v _ (Nat.le_of_lt Nat.lt_log2_self)

def nodes : Tree α → Nat
  | .leaf .. => 1
  | .node _ _ l r => nodes l + nodes r + 1

theorem nodes_exact {t : Tree α} (v : Valid t) : nodes t = max 1 (2 * size t - 1) := by
  induction v with
  | tip xs small => simp only [tip, nodes, size]; omega
  | @link l r vl vr ok pos hl hr =>
    unfold balanced at ok
    change nodes l + nodes r + 1 = max 1 (2 * (size l + size r) - 1)
    omega

def startup (n : Nat) := max 1 (2*n - 1)

theorem startup_exact (xs : List (Entry α)) : nodes (build xs) = startup xs.length := by
  obtain ⟨v,h⟩ := build_exact xs
  rw [nodes_exact v, size_exact v, h]
  rfl

/-- A point replacement with one charge per internal branch. Reconstruct
the path using links alone, without a balancing pass. -/
def point (t : Tree α) (i : Nat) (x : Entry α) : Tree α × Nat :=
  match t with
  | .leaf .. => (tip [x],0)
  | .node _ _ l r =>
    if i < size l then
      let (a,k) := point l i x
      (link a r,k+1)
    else
      let (b,k) := point r (i-size l) x
      (link l b,k+1)

private theorem stable {l r a b : Tree α} (ok : balanced l r) (pos : 0 < size l)
    (hl : size a = size l) (hr : size b = size r) : join a b = link a b := by
  unfold balanced at ok
  have good : balanced a b := by unfold balanced; omega
  rw [join, ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_left good]

theorem point_exact {t : Tree α} (v : Valid t) (i : Nat) (x : Entry α) (inside : i < size t) :
    (splice t ⟨i,1,[x]⟩).1 = (point t i x).1 ∧
    size (point t i x).1 = size t ∧ (point t i x).2 ≤ height t := by
  induction v generalizing i with
  | tip xs small =>
    change i < xs.length at inside
    have zero : i = 0 := by omega
    have one : xs.length = 1 := by omega
    rcases xs with _ | ⟨y, _ | ⟨a,ys⟩⟩ <;> simp at one
    subst i
    change build [x] = tip [x] ∧ 1 = 1 ∧ 0 ≤ 0
    rw [build, dite_eq_left (by simp)]
    exact ⟨rfl,rfl,Nat.le_refl _⟩
  | @link l r vl vr ok pos il ir =>
    change i < size l + size r at inside
    simp only [link, point, splice, height]
    by_cases h : i < size l
    · obtain ⟨eq,sz,cost⟩ := il i h
      rw [ite_eq_left h, ite_eq_left h, ite_eq_left (by omega)]
      simp only [eq, stable ok pos sz (rfl : size r = size r)]
      exact ⟨rfl, congrArg (· + size r) sz, Nat.succ_le_succ (Nat.le_trans cost (Nat.le_max_left ..))⟩
    · obtain ⟨eq,sz,cost⟩ := ir (i-size l) (by omega)
      rw [ite_eq_right h, ite_eq_right h]
      simp only [eq, stable ok pos (rfl : size l = size l) sz]
      exact ⟨rfl, congrArg (size l + ·) sz, Nat.succ_le_succ (Nat.le_trans cost (Nat.le_max_right ..))⟩

/-- A nearby edit ends the streak. Credit is measured in structural steps. -/
def advance (n credit travel : Nat) :=
  if limit n < travel then credit + (travel - limit n) else 0

/-- Accumulated credit, transfers and branch visits on a consecutive run
of distant point edits at a fixed width. Each comparison allows *any*
valid tree representing the same sequence as the cursor at that step. -/
inductive Streak (α : Type) (n : Nat) : Nat → Nat → Nat → Prop where
  | start : Streak α n 0 0 0
  | step {k d b} (prev : Streak α n k d b)
      {z : Indexed.Cursor α} {t : Tree α} (v : Valid t)
      (same : Indexed.Represents z (entries t)) (w : size t = n)
      (i : Nat) (x : Entry α) (inside : i < size t) (far : limit n < distance z i) :
      Streak α n (advance n k (distance z i)) (d + (seekCount z i).2)
        (b + (point t i x).2)

theorem savings {n k d b : Nat} (h : Streak α n k d b) : k + b ≤ d := by
  induction h with
  | start => exact Nat.le_refl _
  | step prev v same w i x inside far ih =>
    rw [(seek_exact same i).1, advance, ite_eq_left far]
    have bound := Nat.le_trans (point_exact v i x inside).2.2 (logarithmic v)
    rw [w] at bound
    simp only
    omega

theorem promotion {n k d b : Nat} (h : Streak α n k d b) (paid : startup n ≤ k) :
    startup n + b ≤ d :=
  Nat.le_trans (Nat.add_le_add_right paid _) (savings h)

end Plankton.Cost
