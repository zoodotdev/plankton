import Incremental

namespace Plankton.Indexed
open Laws Change

variable {α : Type}

/-- Each side of the cursor keeps a persistent summary at every stack depth.
Popping restores the prior maps, including shadowed inputs and captured owners. -/
structure Index (α : Type) where
  size : Nat := 0
  inputs : Std.TreeMap String (List (Input α)) := ∅
  counts : Std.TreeMap Nat Nat := ∅
  owners : Std.TreeMap String Unit := ∅

abbrev Side (α : Type) := List (Entry α × Index α)

def top (s : Side α) : Index α := match s with
  | [] => {}
  | (_, i) :: _ => i

def extend (e : Entry α) (i : Index α) : Index α :=
  match e with
  | .owner d =>
    { i with size := i.size + 1
             owners := (d.owner :: d.captures).foldl (fun m k => m.insert k ()) i.owners }
  | .contribution (id, k, x) =>
    { i with size := i.size + 1
             inputs := i.inputs.insert k (x :: i.inputs[k]?.getD [])
             counts := i.counts.insert id (i.counts[id]?.getD 0 + 1) }

def push (e : Entry α) (s : Side α) : Side α := (e, extend e (top s)) :: s

/-- Specification of a valid stack. Used only for proofs. -/
def build (xs : List (Entry α)) := xs.foldr push []

def handles (xs : List (Entry α)) := (rows xs).map Prod.fst

@[simp] theorem size_build (xs : List (Entry α)) : (top (build xs)).size = xs.length := by
  induction xs with
  | nil => rfl
  | cons e xs ih => cases e <;> simp [build, push, top, extend] at * <;> exact ih

theorem input_build (xs : List (Entry α)) (k : String) :
    (top (build xs)).inputs[k]?.getD [] = xs.filterMap (atToken k) := by
  induction xs with
  | nil => simp [build, top]
  | cons e xs ih =>
    change (extend e (top (build xs))).inputs[k]?.getD [] = _
    rcases e with d | ⟨i,t,x⟩
    · exact ih
    · by_cases eq : t = k <;> simp [extend, atToken, eq, Std.TreeMap.getElem?_insert, ih]

theorem count_build (xs : List (Entry α)) (i : Nat) :
    (top (build xs)).counts[i]?.getD 0 = (handles xs).count i := by
  induction xs with
  | nil => simp [build, top, handles, rows]
  | cons e xs ih =>
    change (extend e (top (build xs))).counts[i]?.getD 0 = _
    rcases e with d | ⟨j,t,x⟩
    · exact ih
    · by_cases eq : j = i <;>
        simp [extend, eq, Std.TreeMap.getElem?_insert, handles, rows] at * <;> exact ih

private theorem mark (xs : List String) (m : Std.TreeMap String Unit) (k : String) :
    k ∈ xs.foldl (fun acc key => acc.insert key ()) m ↔ k ∈ xs ∨ k ∈ m := by
  induction xs generalizing m with
  | nil => simp
  | cons x xs ih =>
    by_cases eq : x = k <;> simp_all [Std.TreeMap.mem_insert, Ne.symm]

theorem owner_build (xs : List (Entry α)) (k : String) :
    k ∈ (top (build xs)).owners ↔ k ∈ liveKeys (roots xs) := by
  induction xs with
  | nil => simp [build, top, reachable, roots]
  | cons e xs ih =>
    change k ∈ (extend e (top (build xs))).owners ↔ _
    cases e with
    | contribution => exact ih
    | owner d =>
      simp [extend, mark, ih, reachable, roots, or_assoc, or_comm, or_left_comm]
      grind

structure Cursor (α : Type) where
  left : Side α := []
  right : Side α := []

def shift : Nat → Side α → Side α → Side α × Side α
  | 0, src, dst => (src,dst)
  | _ + 1, [], dst => ([],dst)
  | n + 1, (e,_) :: src, dst => shift n src (push e dst)

def seek (z : Cursor α) (i : Nat) : Cursor α :=
  let pos := (top z.left).size
  if i ≤ pos then
    let (l,r) := shift (pos - i) z.left z.right
    ⟨l,r⟩
  else
    let (r,l) := shift (i - pos) z.right z.left
    ⟨l,r⟩

def Represents (z : Cursor α) (xs : List (Entry α)) : Prop :=
  ∃ l r, z = ⟨build l, build r⟩ ∧ xs = l.reverse ++ r

private theorem shift_build (n : Nat) (a b : List (Entry α)) :
    shift n (build a) (build b) =
      (build (a.drop n), build ((a.take n).reverse ++ b)) := by
  induction n generalizing a b with
  | zero => simp [shift]
  | succ n ih =>
    cases a with
    | nil => simp [build, shift]
    | cons e xs =>
      change shift n (build xs) (build (e :: b)) = _
      simp [ih]

theorem seek_exact {z : Cursor α} {xs : List (Entry α)} (valid : Represents z xs) (i : Nat) :
    seek z i = ⟨build (xs.take i).reverse, build (xs.drop i)⟩ := by
  obtain ⟨l,r,rfl,rfl⟩ := valid
  simp only [seek, size_build]
  split
  · rename_i h
    rw [shift_build, List.take_append_of_le_length (by simpa using h),
      List.drop_append_of_le_length (by simpa using h), List.take_reverse, List.drop_reverse]
    simp
  · rename_i h
    rw [shift_build, List.take_append, List.drop_append]
    simp [List.take_of_length_le (show l.reverse.length ≤ i by simp; omega),
      List.drop_eq_nil_of_le (show l.reverse.length ≤ i by simp; omega)]

def inputs (z : Cursor α) (k : String) :=
  ((top z.left).inputs[k]?.getD []).reverse ++ (top z.right).inputs[k]?.getD []

def count (z : Cursor α) (i : Nat) :=
  (top z.left).counts[i]?.getD 0 + (top z.right).counts[i]?.getD 0

def live (z : Cursor α) (k : String) :=
  decide (k ∈ (top z.left).owners) || decide (k ∈ (top z.right).owners)

variable {z : Cursor α} {xs : List (Entry α)}

theorem inputs_exact (h : Represents z xs) (k : String) :
    inputs z k = xs.filterMap (atToken k) := by
  obtain ⟨l,r,rfl,rfl⟩ := h
  simp [inputs, input_build]

theorem count_exact (h : Represents z xs) (i : Nat) :
    count z i = (handles xs).count i := by
  obtain ⟨l,r,rfl,rfl⟩ := h
  simp [count, count_build, handles, rows]

theorem live_exact (h : Represents z xs) (k : String) :
    live z k = true ↔ k ∈ liveKeys (roots xs) := by
  obtain ⟨l,r,rfl,rfl⟩ := h
  simp [live, owner_build, reachable, roots, or_and_right, exists_or]

private theorem build_drop (n : Nat) (ys : List (Entry α)) :
    (build ys).drop n = build (ys.drop n) := by
  induction n generalizing ys with
  | zero => rfl
  | succ n ih =>
    cases ys with
    | nil => rfl
    | cons a ys => exact ih ys

private theorem build_take (n : Nat) (ys : List (Entry α)) :
    ((build ys).take n).map Prod.fst = ys.take n := by
  induction n generalizing ys with
  | zero => rfl
  | succ n ih =>
    cases ys with
    | nil => rfl
    | cons a ys => exact congrArg (a :: ·) (ih ys)

/-- Edit at the split. The cursor stays before the insertion. The second
result is the invalidation list, not a scan of the remaining entries. -/
def splice (c : Cursor α) (e : Splice (Entry α)) :=
  let atEdit := seek c e.offset
  let removed := (atEdit.right.take e.remove).map Prod.fst
  let right := e.insert.foldr push (atEdit.right.drop e.remove)
  (Cursor.mk atEdit.left right, removed ++ e.insert)

theorem splice_exact (h : Represents z xs) (e : Splice (Entry α)) :
    Represents (splice z e).1 (edit xs e) ∧
    (splice z e).2 = (xs.drop e.offset).take e.remove ++ e.insert := by
  simp only [splice, seek_exact h, build_take, build_drop]
  refine ⟨⟨(xs.take e.offset).reverse, e.insert ++ (xs.drop e.offset).drop e.remove,
    ?_, by simp [edit]⟩, trivial⟩
  simp [build]

def prepare (c : Cursor α) : List (Splice (Entry α)) → Cursor α × List (Entry α)
  | [] => (c, [])
  | e :: es =>
    let (next, dirty) := splice c e
    let (final, rest) := prepare next es
    (final, dirty ++ rest)

theorem prepare_exact (h : Represents z xs) (es : List (Splice (Entry α))) :
    Represents (prepare z es).1 (Incremental.prepare xs es).1 ∧
    (prepare z es).2 = (Incremental.prepare xs es).2 := by
  induction es generalizing z xs with
  | nil => exact ⟨h,rfl⟩
  | cons e es ih =>
    obtain ⟨next, touched⟩ := splice_exact h e
    obtain ⟨final, rest⟩ := ih next
    simp only [prepare, Incremental.prepare, touched, rest]
    exact ⟨final,trivial⟩

private theorem nodup (ns : List Nat) :
    ns.Nodup ↔ ∀ i, ns.count i ≤ 1 := by
  induction ns with
  | nil => simp
  | cons n ns ih =>
    rw [List.nodup_cons, ih]
    constructor
    · rintro ⟨fresh, rest⟩ i
      by_cases eq : n = i
      · subst i; simp [List.count_eq_zero.mpr fresh]
      · simpa [eq] using rest i
    · intro ok
      have h := ok n
      simp at h
      exact ⟨List.count_eq_zero.mp h, fun i => by
        have := ok i
        simp [List.count_cons] at this
        omega⟩

def matching (i : Nat) : Entry α → Option Unit
  | .owner _ => none
  | .contribution (j,_) => if j = i then some () else none

theorem matches_count (ys : List (Entry α)) (i : Nat) :
    (handles ys).count i = (ys.filterMap (matching i)).length := by
  induction ys with
  | nil => rfl
  | cons e ys ih =>
    rcases e with d | ⟨j,r⟩
    · exact ih
    · by_cases eq : j = i <;> simp [handles, rows, matching, eq] at * <;> exact ih

/-- Only handles that occur in a removed or inserted slice can become
duplicates. Intermediate duplicates are legal until the batch closes. -/
def unique (c : Cursor α) (dirty : List (Entry α)) :=
  (handles dirty).all (fun i => count c i ≤ 1)

theorem check_counts (t : Tape α) (es : List (Splice (Entry α))) :
    (∀ i ∈ handles (Incremental.prepare t.entries es).2,
      (handles (Incremental.prepare t.entries es).1).count i ≤ 1) ↔
      (handles (Incremental.prepare t.entries es).1).Nodup := by
  rw [nodup]
  constructor
  · intro ok i
    by_cases mem : i ∈ handles (Incremental.prepare t.entries es).2
    · exact ok _ mem
    · have none := List.count_eq_zero.mpr mem
      rw [matches_count, List.length_eq_zero_iff] at none
      rw [matches_count, Incremental.untouched _ _ _ none, ← matches_count]
      exact (nodup _).mp t.unique i
  · exact fun ok i _ => ok i

theorem unique_exact (t : Tape α) (es : List (Splice (Entry α)))
    (h : Represents z (Incremental.prepare t.entries es).1) :
    unique z (Incremental.prepare t.entries es).2 = true ↔
      (handles (Incremental.prepare t.entries es).1).Nodup := by
  simp only [unique, List.all_eq_true, decide_eq_true_eq, count_exact h]
  exact check_counts t es

end Plankton.Indexed
