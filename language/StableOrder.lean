import IndexIR

namespace Plankton.StableOrder
open Change

/-- Lexicographic digit strings. The empty list is a boundary sentinel.
A real key ends in a nonzero digit, leaving room below every key. -/
abbrev Key := List Nat
def limit := 32767
def pivot := 16384

def Valid : Key → Prop
  | [] => False
  | a :: xs => a ≤ limit ∧ (if xs = [] then a > 0 else Valid xs)

def above : Key → Key
  | [] => [1]
  | a :: xs => if a < limit then [a+1] else a :: above xs

def between : Key → Key → Key
  | l, [] => above l
  | [], b :: ys =>
    if b = 0 then 0 :: between [] ys else
    if b = 1 then [0,pivot] else [b/2]
  | a :: xs, b :: ys =>
    if a = b then a :: between xs ys else a :: above xs

private theorem prepend {x : Nat} {xs : Key} (h : x ≤ limit) (v : Valid xs) :
    Valid (x :: xs) := by
  have ne : xs ≠ [] := by rintro rfl; contradiction
  simp [Valid, ne, h, v]

theorem above_spec (l : Key) (h : l = [] ∨ Valid l) :
    Valid (above l) ∧ l < above l := by
  induction l with
  | nil => exact ⟨by simp [above, Valid, limit], List.Lex.nil⟩
  | cons a xs ih =>
    have v := h.resolve_left (by simp)
    rw [Valid] at v
    rw [above]
    split
    · exact ⟨by simp [Valid]; omega, List.Lex.rel (by omega)⟩
    · obtain ⟨ok,lt⟩ := ih (by split at v <;> simp_all)
      exact ⟨prepend v.1 ok, List.Lex.cons lt⟩

theorem between_spec (l r : Key) (hl : l = [] ∨ Valid l)
    (hr : Valid r) (h : l < r) :
    Valid (between l r) ∧ l < between l r ∧ between l r < r := by
  induction r generalizing l with
  | nil => contradiction
  | cons b ys ih =>
    rw [Valid] at hr
    cases l with
    | nil =>
      rw [between]
      split
      · subst b
        have v : Valid ys := by split at hr <;> simp_all
        have pos : ([] : Key) < ys := by cases ys <;> first | contradiction | exact List.Lex.nil
        obtain ⟨ok,_,lt⟩ := ih [] (Or.inl rfl) v pos
        exact ⟨prepend (by omega) ok, List.Lex.nil, List.Lex.cons lt⟩
      split
      · exact ⟨by simp [Valid,limit,pivot],List.Lex.nil,List.Lex.rel (by omega)⟩
      · exact ⟨by simp [Valid]; omega,List.Lex.nil,List.Lex.rel (by omega)⟩
    | cons a xs =>
      have v := hl.resolve_left (by simp)
      rw [Valid] at v
      have vl : xs = [] ∨ Valid xs := by split at v <;> simp_all
      rw [between]
      change List.Lex (· < ·) (a :: xs) (b :: ys) at h
      cases h with
      | rel hab =>
        rw [ite_eq_right (by omega)]
        obtain ⟨ok,lt⟩ := above_spec xs vl
        exact ⟨prepend v.1 ok,List.Lex.cons lt,List.Lex.rel hab⟩
      | cons lt =>
        rw [ite_eq_left rfl]
        have vr : Valid ys := by
          by_cases e : ys = []
          · subst ys; cases lt
          · simpa [e] using hr.2
        obtain ⟨ok,lo,hi⟩ := ih xs vl vr lt
        exact ⟨prepend v.1 ok,List.Lex.cons lo,List.Lex.cons hi⟩


variable {α : Type}
abbrev Row (α : Type) := Key × α

structure Ordered (xs : List (Row α)) : Prop where
  valid : ∀ x ∈ xs, Valid x.1
  sorted : xs.Pairwise fun a b => a.1 < b.1

def lower (xs : List (Row α)) := (xs.getLast?.map Prod.fst).getD []
def upper (xs : List (Row α)) := (xs.head?.map Prod.fst).getD []

private theorem gap (l r : List (Row α)) (h : Ordered (l ++ r)) (v : α) :
    Ordered ((l ++ [(between (lower l) (upper r), v)]) ++ r) := by
  let k := between (lower l) (upper r)
  obtain ⟨sl,sr,cross⟩ := List.pairwise_append.mp h.sorted
  have vl : lower l = [] ∨ Valid (lower l) := by
    unfold lower
    cases e : l.getLast? with
    | none => exact Or.inl rfl
    | some x => exact Or.inr (h.valid x (List.mem_append_left _ (List.mem_of_getLast? e)))
  have bounds : Valid k ∧ lower l < k ∧ ∀ x ∈ r, k < x.1 := by
    cases r with
    | nil =>
      obtain ⟨valid,lt⟩ := above_spec _ vl
      exact ⟨valid,lt,by simp⟩
    | cons b bs =>
      have vb := h.valid b (by simp)
      have lt : lower l < b.1 := by
        unfold lower
        cases e : l.getLast? with
        | some x => exact cross x (List.mem_of_getLast? e) b (by simp)
        | none =>
          change ([] : Key) < b.1
          cases eb : b.1 with
          | nil => rw [eb] at vb; contradiction
          | cons => exact List.Lex.nil
      obtain ⟨ok,lo,hi⟩ := between_spec _ _ vl vb lt
      refine ⟨ok,lo,?_⟩
      intro x hx
      rcases List.mem_cons.mp hx with eq | mem
      · subst x; exact hi
      · exact List.lt_trans hi ((List.pairwise_cons.mp sr).1 x mem)
  have left : ∀ x ∈ l, x.1 < k := by
    intro x hx
    obtain ⟨last,el⟩ := Option.ne_none_iff_exists'.mp
      (show l.getLast? ≠ none by simp; intro e; simp [e] at hx)
    have lt := bounds.2.1
    simp [lower,el] at lt
    obtain ⟨p,ep⟩ := List.getLast?_eq_some_iff.mp el
    rw [ep] at hx sl
    rcases List.mem_append.mp hx with mem | eq
    · exact List.lt_trans ((List.pairwise_append.mp sl).2.2 x mem last (by simp)) lt
    · simp at eq; subst x; exact lt
  constructor
  · intro x hx
    simp only [List.mem_append,List.mem_singleton] at hx
    rcases hx with (mem | eq) | mem
    · exact h.valid x (by simp [mem])
    · subst x; exact bounds.1
    · exact h.valid x (by simp [mem])
  · rw [List.append_assoc, List.singleton_append]
    exact List.pairwise_append.mpr ⟨sl,List.pairwise_cons.mpr ⟨bounds.2.2,sr⟩,by
      intro a ha b hb
      rcases List.mem_cons.mp hb with eq | mem
      · subst b; exact left a ha
      · exact cross a ha b mem⟩

def fill (l r : List (Row α)) : List α → List (Row α)
  | [] => l ++ r
  | x :: xs => fill (l ++ [(between (lower l) (upper r), x)]) r xs

theorem fill_exact (l r : List (Row α)) (h : Ordered (l ++ r)) (xs : List α) :
    Ordered (fill l r xs) ∧ ∃ mid, fill l r xs = l ++ mid ++ r ∧ mid.map Prod.snd = xs := by
  induction xs generalizing l with
  | nil => exact ⟨h,[],by simp [fill]⟩
  | cons x xs ih =>
    obtain ⟨ok,mid,eq,values⟩ := ih _ (gap l r h x)
    exact ⟨ok, (between (lower l) (upper r),x) :: mid, by simp [fill,eq,values]⟩

private theorem ordered_keys {xs ys : List (Row α)} (h : Ordered xs)
    (same : ys.map Prod.fst = xs.map Prod.fst) : Ordered ys := by
  constructor
  · intro y hy
    have mem := List.mem_map_of_mem (f := Prod.fst) hy
    rw [same] at mem
    obtain ⟨x,hx,eq⟩ := List.mem_map.mp mem
    exact eq ▸ h.valid x hx
  · apply (List.pairwise_map (R := (· < ·)) (f := Prod.fst)).mp
    rw [same]
    exact List.pairwise_map.mpr h.sorted

/-- Point replacement can reuse the displaced label. Every other edit
allocates between the last surviving left and first surviving right row. -/
def splice (xs : List (Row α)) (e : Splice α) :=
  let l := xs.take e.offset
  let rest := xs.drop e.offset
  match e.remove, e.insert, rest with
  | 1, [x], (k,_) :: r => l ++ (k,x) :: r
  | _, _, _ => fill l (rest.drop e.remove) e.insert

theorem splice_exact (xs : List (Row α)) (h : Ordered xs) (e : Splice α) :
    Ordered (splice xs e) ∧ (splice xs e).map Prod.snd = edit (xs.map Prod.snd) e := by
  have sub := (List.drop_sublist e.remove (xs.drop e.offset)).append_left (xs.take e.offset)
  rw [List.take_append_drop] at sub
  obtain ⟨ok,mid,eq,values⟩ := fill_exact _ _ ⟨fun x m => h.valid x (sub.subset m),
    h.sorted.sublist sub⟩ e.insert
  have join := List.take_append_drop e.offset xs
  unfold splice
  dsimp only
  split
  · rename_i x k old r n ins rest
    rw [rest] at join
    constructor
    · apply ordered_keys h
      conv => rhs; rw [← join]
      simp
    · simp only [edit, ← List.map_drop, ← List.map_take, rest, n, ins]
      simp
  · exact ⟨ok,by rw [eq]; simp [values,edit]⟩

/-- Retain the exact removed-then-inserted dirty stream, including
entries that only exist between two splices of one transaction. -/
def prepare (xs : List (Row α)) : List (Splice α) → List (Row α) × List α
  | [] => (xs, [])
  | e :: es =>
    let (ys,dirty) := prepare (splice xs e) es
    (ys, ((xs.drop e.offset).take e.remove).map Prod.snd ++ e.insert ++ dirty)

theorem prepare_exact (xs : List (Row α)) (h : Ordered xs) (es : List (Splice α)) :
    Ordered (prepare xs es).1 ∧
    ((prepare xs es).1.map Prod.snd, (prepare xs es).2) = Incremental.prepare (xs.map Prod.snd) es := by
  induction es generalizing xs with
  | nil => exact ⟨h,rfl⟩
  | cons e es ih =>
    obtain ⟨ok,values⟩ := splice_exact xs h e
    obtain ⟨ord,eq⟩ := ih _ ok
    rw [values] at eq
    refine ⟨ord,?_⟩
    simp only [prepare, Incremental.prepare, ← eq]
    simp

/-- Count indexes can consume just the removed and inserted entries.
The formula also holds on drafts with duplicate occurrence handles. -/
theorem splice_count {β : Type} [BEq β] (f : Entry α → List β) (k : β)
    (xs : List (Entry α)) (e : Splice (Entry α)) :
    IndexIR.count f k xs -
      IndexIR.count f k ((xs.drop e.offset).take e.remove) +
      IndexIR.count f k e.insert = IndexIR.count f k (edit xs e) := by
  have parts : xs = xs.take e.offset ++
      ((xs.drop e.offset).take e.remove ++ (xs.drop e.offset).drop e.remove) := by
    rw [List.take_append_drop, List.take_append_drop]
  conv => lhs; lhs; lhs; rw [parts]
  simp only [IndexIR.count,edit,List.flatMap_append,List.count_append]
  omega

/-- The checked publication consumes precisely the two observations of
the labelled draft. Rollback and the worklists agree as well as reads. -/
def publish (s : Incremental.Cache α) (xs : List (Row (Entry α)))
    (es : List (Splice (Entry α))) :=
  let (draft,dirty) := prepare xs es
  match makeTape (draft.map Prod.snd) with
  | .error _ => (s, ({} : Incremental.Work))
  | .ok t =>
    let w := Incremental.affected dirty
    (Incremental.commit s t w,w)

theorem publish_exact (s : Incremental.Cache α) (xs : List (Row (Entry α)))
    (h : Ordered xs) (same : xs.map Prod.snd = s.tape.entries)
    (es : List (Splice (Entry α))) :
    publish s xs es = Incremental.execute s (.ok es) := by
  have eq := prepare_exact xs h es
  rw [same] at eq
  rw [Incremental.execute_ok, Incremental.runEdits, ← eq.2]
  rfl

/-- A retained root pairs the materialized observations with the order
labels that will be used by the next transaction on this branch. -/
abbrev Version (α : Type) := Incremental.Cache α × List (Row (Entry α))

def Represents (v : Version α) : Prop :=
  Ordered v.2 ∧ v.2.map Prod.snd = v.1.tape.entries

def execute (v : Version α) : Batch α → Version α
  | .error _ => v
  | .ok es =>
    let (draft,dirty) := prepare v.2 es
    match makeTape (draft.map Prod.snd) with
    | .error _ => v
    | .ok t => (Incremental.commit v.1 t (Incremental.affected dirty),draft)

theorem execute_exact (v : Version α) (h : Represents v) (b : Batch α) :
    Represents (execute v b) ∧ (execute v b).1 = (Incremental.execute v.1 b).1 := by
  cases b with
  | error => exact ⟨h,rfl⟩
  | ok es =>
    rw [← publish_exact _ _ h.1 h.2]
    simp only [execute,publish]
    cases ht : makeTape ((prepare v.2 es).1.map Prod.snd) with
    | error => exact ⟨h,rfl⟩
    | ok t =>
      refine ⟨⟨(prepare_exact _ h.1 es).1,?_⟩,rfl⟩
      unfold makeTape at ht
      split at ht
      · cases ht; rfl
      · contradiction

theorem interpret_exact (v : Version α) (h : Represents v) (log : List (Batch α)) :
    (log.foldl execute v).1 = Incremental.interpret v.1 log := by
  induction log generalizing v with
  | nil => rfl
  | cons b bs ih =>
    obtain ⟨valid,eq⟩ := execute_exact v h b
    rw [List.foldl_cons, ih _ valid, eq]
    rfl

theorem replay_exact (log : List (Batch α)) :
    Incremental.observe (log.foldl execute (Incremental.init,[])).1 =
      Change.observe (replay empty log) := by
  rw [interpret_exact _ (by exact ⟨⟨by simp,by simp⟩,rfl⟩)]
  exact Incremental.replay_exact log

end Plankton.StableOrder
