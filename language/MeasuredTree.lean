import IndexedCursor

namespace Plankton.Measured
open Change Laws

variable {α β : Type}

/-- A bit only rules out a subtree. Positive hits always check the key.
Separate queries share one mask, so collisions cost work without changing results. -/
def bit (i : Nat) := 1 <<< i
def tokenBit (k : String) := (hash k).toNat % 1024
def ownerBit (k : String) := (hash k).toNat % 1024
def handleBit (i : Nat) := i % 1024

def marks : Entry α → Nat
  | .contribution (i, k, _) => bit (handleBit i) ||| bit (tokenBit k)
  | .owner d => (d.owner :: d.captures).foldr (fun k m => bit (ownerBit k) ||| m) 0

/-- Leaves hold zero or one entry. Internal nodes cache length and the
union of descendant marks. Only the edited path is rebuilt on a local change. -/
inductive Tree (α : Type) where
  | leaf (mask : Nat) (xs : List (Entry α))
  | node (size mask : Nat) (left right : Tree α)

def size : Tree α → Nat
  | .leaf _ xs => xs.length
  | .node n .. => n

def mask : Tree α → Nat
  | .leaf m _ | .node _ m .. => m

def entries : Tree α → List (Entry α)
  | .leaf _ xs => xs
  | .node _ _ l r => entries l ++ entries r

def tip (xs : List (Entry α)) := Tree.leaf (xs.foldr (fun e m => marks e ||| m) 0) xs
def link (l r : Tree α) := Tree.node (size l + size r) (mask l ||| mask r) l r

/-- Both children of any internal node have at least a quarter of its weight. -/
def balanced (l r : Tree α) := size l ≤ 3 * size r ∧ size r ≤ 3 * size l
instance (l r : Tree α) : Decidable (balanced l r) := by unfold balanced; infer_instance

inductive Valid : Tree α → Prop where
  | tip (xs : List (Entry α)) (small : xs.length ≤ 1) : Valid (Measured.tip xs)
  | link {l r : Tree α} (a : Valid l) (b : Valid r) (ok : balanced l r)
      (pos : 0 < size l) : Valid (Measured.link l r)

theorem size_exact {t : Tree α} (h : Valid t) : size t = (entries t).length := by
  induction h with
  | tip => rfl
  | @link l r _ _ _ _ hl hr =>
    change size l + size r = (entries l ++ entries r).length
    simp [hl, hr]

def build (xs : List (Entry α)) : Tree α :=
  if small : xs.length ≤ 1 then tip xs
  else
    let mid := xs.length / 2
    link (build (xs.take mid)) (build (xs.drop mid))
termination_by xs.length
decreasing_by all_goals simp; all_goals omega

theorem build_exact (xs : List (Entry α)) :
    Valid (build xs) ∧ entries (build xs) = xs := by
  fun_induction build xs with
  | case1 xs small => exact ⟨.tip xs small,rfl⟩
  | case2 xs big mid ihl ihr =>
    obtain ⟨vl,el⟩ := ihl
    obtain ⟨vr,er⟩ := ihr
    refine ⟨.link vl vr ?_ ?_, ?_⟩
    · unfold balanced
      rw [size_exact vl, size_exact vr, el, er, List.length_take, List.length_drop]
      unfold mid
      omega
    · rw [size_exact vl, el, List.length_take]
      unfold mid
      omega
    · simp [link, entries, el, er]

/-- Weight imbalance triggers a rebuild of this subtree only. Empty
children collapse immediately, without copying the surviving child. -/
def join (l r : Tree α) : Tree α :=
  if size l = 0 then r else if size r = 0 then l
  else if balanced l r then link l r else build (entries l ++ entries r)

theorem join_exact {l r : Tree α} (hl : Valid l) (hr : Valid r) :
    Valid (join l r) ∧ entries (join l r) = entries l ++ entries r := by
  unfold join
  split
  · rename_i h
    rw [size_exact hl, List.length_eq_zero_iff] at h
    simp [hr,h]
  split
  · rename_i h
    rw [size_exact hr, List.length_eq_zero_iff] at h
    simp [hl,h]
  split
  · exact ⟨.link hl hr (by assumption) (by omega), rfl⟩
  · exact build_exact _

/-- Descend by local offset. When deletion straddles the boundary,
only the left recursive call inserts. The right removes the excess. -/
def splice (t : Tree α) (e : Splice (Entry α)) : Tree α × List (Entry α) :=
  match t with
  | .leaf _ xs => (build (edit xs e), (xs.drop e.offset).take e.remove)
  | .node _ _ l r =>
    if e.offset < size l then
      let (a, gone) := splice l e
      let excess := e.remove - (size l - e.offset)
      if excess = 0 then (join a r, gone)
      else
        let (b, more) := splice r ⟨0, excess, []⟩
        (join a b, gone ++ more)
    else
      let (b, gone) := splice r { e with offset := e.offset - size l }
      (join l b, gone)

theorem splice_exact {t : Tree α} (h : Valid t) (e : Splice (Entry α)) :
    Valid (splice t e).1 ∧ entries (splice t e).1 = edit (entries t) e ∧
      (splice t e).2 = ((entries t).drop e.offset).take e.remove := by
  induction h generalizing e with
  | tip xs _ => exact ⟨(build_exact _).1, (build_exact _).2, rfl⟩
  | @link l r vl vr _ _ ihl ihr =>
    simp only [link, splice, entries]
    have sz := size_exact vl
    split
    · rename_i before
      obtain ⟨va,ea,ga⟩ := ihl e
      have short : e.offset ≤ (entries l).length := by omega
      have len : ((entries l).drop e.offset).length = size l - e.offset := by
        rw [List.length_drop, sz]
      split
      · rename_i inside
        obtain ⟨valid,eq⟩ := join_exact va vr
        refine ⟨valid, ?_, ?_⟩
        · rw [eq, ea]
          simp only [edit, List.take_append_of_le_length short,
            List.drop_append_of_le_length short, List.drop_append, len, inside,
            List.drop_zero, List.append_assoc]
        · rw [ga, List.drop_append_of_le_length short, List.take_append, len,
            inside, List.take_zero, List.append_nil]
      · obtain ⟨vb,eb,gb⟩ := ihr ⟨0, e.remove - (size l - e.offset), []⟩
        obtain ⟨valid,eq⟩ := join_exact va vb
        refine ⟨valid, ?_, ?_⟩
        · rw [eq, ea, eb]
          simp only [edit, List.take_append_of_le_length short,
            List.drop_append_of_le_length short, List.drop_append, len,
            List.take_zero, List.drop_zero, List.nil_append, List.append_assoc]
        · rw [ga,gb,List.drop_append_of_le_length short,List.take_append,len]
          rfl
    · rename_i after
      obtain ⟨vb,eb,gb⟩ := ihr {e with offset := e.offset - size l}
      obtain ⟨valid,eq⟩ := join_exact vl vb
      have long : (entries l).length ≤ e.offset := by omega
      refine ⟨valid, ?_, ?_⟩
      · rw [eq,eb]
        simp only [edit, List.take_append, List.drop_append, List.take_of_length_le long,
          List.drop_eq_nil_of_le long, List.nil_append, List.append_assoc, sz]
      · rw [gb,List.drop_append,List.drop_eq_nil_of_le long,List.nil_append,sz]

def prepare (t : Tree α) : List (Splice (Entry α)) → Tree α × List (Entry α)
  | [] => (t, [])
  | e :: es =>
    let (next, gone) := splice t e
    let (final, rest) := prepare next es
    (final, (gone ++ e.insert) ++ rest)

theorem prepare_exact {t : Tree α} (h : Valid t) (es : List (Splice (Entry α))) :
    Valid (prepare t es).1 ∧ entries (prepare t es).1 = (Incremental.prepare (entries t) es).1 ∧
    (prepare t es).2 = (Incremental.prepare (entries t) es).2 := by
  induction es generalizing t with
  | nil => exact ⟨h,rfl,rfl⟩
  | cons e es ih =>
    obtain ⟨v,eq,removed⟩ := splice_exact h e
    obtain ⟨w,rest,dirty⟩ := ih v
    simp only [prepare, Incremental.prepare, w, rest, dirty, eq, removed, and_self]

/-- A negative mask test prunes a whole subtree. At the leaves we still
apply the exact predicate, including when two different keys share a bit. -/
def search (i : Nat) (pick : Entry α → Option β) : Tree α → List β
  | .leaf m xs => if m.testBit i then xs.filterMap pick else []
  | .node _ m l r => if m.testBit i then search i pick l ++ search i pick r else []

private theorem marked (i : Nat) (xs : List (Entry α)) (e : Entry α)
    (mem : e ∈ xs) (hit : (marks e).testBit i = true) :
    (xs.foldr (fun a m => marks a ||| m) 0).testBit i = true := by
  induction xs with
  | nil => contradiction
  | cons a xs ih =>
    rcases List.mem_cons.mp mem with rfl | rest
    · simp [Nat.testBit_or, hit]
    · simp [Nat.testBit_or, ih rest]

theorem search_exact (i : Nat) (pick : Entry α → Option β)
    (cover : ∀ e, pick e ≠ none → (marks e).testBit i = true)
    {t : Tree α} (h : Valid t) :
    search i pick t = (entries t).filterMap pick := by
  induction h with
  | tip xs small =>
    simp only [tip, search, entries]
    split
    · rfl
    · rename_i miss
      symm
      apply List.filterMap_eq_nil_iff.mpr
      intro e mem
      exact Classical.byContradiction fun hit => miss (marked i xs e mem (cover e hit))
  | @link l r hl hr _ _ il ir =>
    simp only [link, entries, search, Nat.testBit_or, List.filterMap_append]
    split
    · rw [il,ir]
    · rename_i miss
      rw [← il, ← ir]
      cases l <;> cases r <;> simp_all [mask, search]

@[simp] private theorem bit_self (i : Nat) : (bit i).testBit i = true := by
  simp [bit, Nat.shiftLeft_eq]

def inputs (t : Tree α) (k : String) := search (tokenBit k) (atToken k) t
def count (t : Tree α) (i : Nat) := (search (handleBit i) (Indexed.matching i) t).length
def live (t : Tree α) (k : String) := !(search (ownerBit k) (Incremental.mentions k) t).isEmpty

theorem inputs_exact {t : Tree α} (h : Valid t) (k : String) :
    inputs t k = (entries t).filterMap (atToken k) := by
  refine search_exact _ _ ?_ h
  rintro (d | ⟨i, key, x⟩) hit
  · contradiction
  · by_cases eq : key = k <;> simp [atToken, marks, eq, Nat.testBit_or] at *

theorem count_exact {t : Tree α} (h : Valid t) (i : Nat) :
    count t i = (Indexed.handles (entries t)).count i := by
  unfold count
  rw [Indexed.matches_count, search_exact _ _ _ h]
  rintro (d | ⟨j, key, x⟩) hit
  · contradiction
  · by_cases eq : j = i <;> simp [Indexed.matching, marks, eq, Nat.testBit_or] at *

private theorem captured (ks : List String) (k : String) (mem : k ∈ ks) :
    (ks.foldr (fun a m => bit (ownerBit a) ||| m) 0).testBit (ownerBit k) = true := by
  induction ks with
  | nil => contradiction
  | cons a ks ih =>
    rcases List.mem_cons.mp mem with rfl | rest
    · simp [Nat.testBit_or]
    · simp [Nat.testBit_or, ih rest]

theorem live_exact {t : Tree α} (h : Valid t) (k : String) :
    live t k = true ↔ k ∈ liveKeys (roots (entries t)) := by
  unfold live
  rw [search_exact _ _ _ h]
  · have absent := Incremental.absent (entries t) k
    cases he : (entries t).filterMap (Incremental.mentions k) <;> simp [he] at absent ⊢ <;> grind
  · rintro (d | row) hit
    · apply captured
      simp [Incremental.mentions, or_comm] at hit ⊢
      grind
    · contradiction

end Plankton.Measured
