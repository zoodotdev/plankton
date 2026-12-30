import Local
import Incremental

namespace Plankton.Local
open Laws Independence

variable {α : Type}

def pick (k : String) : Change.Entry α → Option (Item α)
    | .owner _ => none
    | .contribution (i,t,x) => if t = k then some (i,x) else none

/-- Agreement ignores enumeration of the finite directory. -/
structure Matches (a : Layout α) (xs : List (Change.Entry α)) : Prop where
  owners : a.owners = graph (Change.roots xs)
  buckets : ∀ k, a.get k = xs.filterMap (pick k)

private def label (k : String) (x : Item α) : Nat × Route α := (x.1,k,x.2)

/-- An arbitrary serialization for proofs only. The interpreter never
reconstructs a sequence of routes, even during validation. -/
private def groupRows (keys : List String) (f : String → List (Item α)) :=
  keys.flatMap fun k => (f k).map (label k)

private theorem one_more (ks : List String) (unique : ks.Nodup)
    (f : String → List (Item α)) (t : String) (x : Item α) :
    (groupRows ks (fun k => if t = k then x :: f k else f k)).Perm
      (if t ∈ ks then label t x :: groupRows ks f else groupRows ks f) := by
  induction ks with
  | nil => simp [groupRows]
  | cons k ks ih =>
    obtain ⟨fresh, tail⟩ := List.nodup_cons.mp unique
    specialize ih tail
    by_cases h : t = k
    · subst t
      simp only [ite_eq_right fresh] at ih
      simp only [groupRows, List.flatMap_cons, List.mem_cons, true_or,
        ite_true, List.map_cons, List.cons_append]
      exact (ih.append_left _).cons _
    · have a := ih.append_left ((f k).map (label k))
      by_cases g : t ∈ ks
      · rw [ite_eq_left g] at a
        simp only [groupRows, List.flatMap_cons, List.mem_cons, h, g, ite_false, or_true, ite_true]
        exact a.trans List.perm_middle
      · simp only [groupRows, List.flatMap_cons, List.mem_cons, h, g, ite_false, or_self]
        simpa [g,groupRows] using a

private theorem regroup_rows (ks : List String) (unique : ks.Nodup)
    (xs : List (Change.Entry α))
    (covers : ∀ i t x, Change.Entry.contribution (i,t,x) ∈ xs → t ∈ ks) :
    (groupRows ks (fun k => xs.filterMap (pick k))).Perm (Change.rows xs) := by
  induction xs with
  | nil => simp [groupRows, Change.rows]
  | cons e xs ih =>
    specialize ih (fun i t x h => covers i t x (List.mem_cons_of_mem _ h))
    cases e with
    | owner => exact ih
    | contribution row =>
      obtain ⟨i,t,x⟩ := row
      have h := one_more ks unique (fun k => xs.filterMap (pick k)) t (i,x)
      rw [ite_eq_left (covers i t x (by simp))] at h
      have eq : (fun k => (Change.Entry.contribution (i,t,x) :: xs).filterMap (pick k)) =
          fun k => if t = k then (i,x) :: xs.filterMap (pick k) else xs.filterMap (pick k) := by
        funext k
        by_cases e : t = k <;> simp [pick,e]
      rw [eq]
      exact h.trans (ih.cons _)

variable {a : Layout α} {xs : List (Change.Entry α)}

private theorem Matches.perm (m : Matches a xs) :
    (groupRows (distinct a.names) a.get).Perm (Change.rows xs) := by
  rw [funext m.buckets]
  apply regroup_rows _ (nodup_distinct _)
  intro i t x mem
  rw [mem_distinct]
  apply Classical.byContradiction
  intro h
  have hit : (i,x) ∈ a.get t := by
    rw [m.buckets]
    exact List.mem_filterMap.mpr ⟨_,mem,by simp [pick]⟩
  simp [Layout.get,h] at hit

theorem Matches.valid (m : Matches a xs) :
    a.handles.Nodup ↔ ((Change.rows xs).map Prod.fst).Nodup := by
  simpa [Layout.handles, groupRows, List.map_flatMap, Function.comp_def, label] using
    (m.perm.map Prod.fst).nodup_iff

theorem Matches.read (m : Matches a xs) (k : String) :
    a.read k = (effective (xs.filterMap (Change.atToken k))).map Input.value := by
  unfold Layout.read
  rw [m.buckets, List.map_filterMap]
  have h : (fun e : Change.Entry α => (pick k e).map Prod.snd) = Change.atToken k := by
    funext e
    rcases e with d | ⟨i,t,x⟩
    · rfl
    · by_cases g : t = k <;> simp [pick, Change.atToken, g]
  rw [h]

private theorem grouped_lookup (ks : List String) (f : String → List (Item α)) (i : Nat) :
    (groupRows ks f).lookup i =
      ks.findSome? fun k => ((f k).lookup i).map (k, ·) := by
  induction ks with
  | nil => rfl
  | cons k ks ih =>
    have one (items : List (Item α)) : (items.map (label k)).lookup i =
        (items.lookup i).map (k, ·) := by
      induction items with
      | nil => rfl
      | cons a xs tail =>
        obtain ⟨j,x⟩ := a
        by_cases h : i = j
        · subst j; simp [label]
        · have ne : (i == j) = false := by simp [h]
          change ((j,(k,x)) :: xs.map (label k)).lookup i = _
          simpa only [List.lookup_cons, ne] using tail
    change ((f k).map (label k) ++ groupRows ks f).lookup i = _
    rw [List.lookup_append, one, ih, List.findSome?_cons]
    cases (f k).lookup i <;> rfl

private theorem lookup_perm {r s : Rows α} (perm : r.Perm s)
    (unique : (r.map Prod.fst).Nodup) (i : Nat) : r.lookup i = s.lookup i := by
  induction perm with
  | nil => rfl
  | cons a _ ih =>
    simp only [List.map_cons, List.nodup_cons] at unique
    cases a
    simp only [List.lookup_cons, ih unique.2]
  | swap a b xs =>
    obtain ⟨u,x⟩ := a
    obtain ⟨v,y⟩ := b
    have ne : v ≠ u := by simp at unique; exact unique.1.1
    by_cases h : i = v
    · subst i
      have diff : (v == u) = false := by simp [ne]
      simp [List.lookup_cons,diff]
    · have diff : (i == v) = false := by simp [h]
      simp only [List.lookup_cons,diff]
  | trans h _ ih jh => exact (ih unique).trans (jh ((h.map Prod.fst).nodup_iff.mp unique))

theorem Matches.binding (m : Matches a xs) (unique : ((Change.rows xs).map Prod.fst).Nodup)
    (i : Nat) : a.bind i = (Change.rows xs).lookup i := by
  unfold Layout.bind
  rw [← grouped_lookup]
  exact lookup_perm m.perm ((m.perm.map Prod.fst).nodup_iff.mpr unique) _

/-- The positional adapter must see the source before it can project
offsets. Each subsequent splice refers to its own evolving local draft. -/
def translate (xs : List (Change.Entry α)) (es : List (Change.Splice (Change.Entry α))) :
    Patch α :=
  let ys := Change.applyEdits xs es
  { names := (Change.rows (xs ++ ys)).map (·.2.1)
    edits := fun k => Change.projectEdits (pick k) xs es
    owners := some (graph (Change.roots ys)) }

private theorem missing (k : String) (xs : List (Change.Entry α))
    (absent : k ∉ (Change.rows xs).map (·.2.1)) : xs.filterMap (pick k) = [] := by
  apply List.filterMap_eq_nil_iff.mpr
  rintro (d | ⟨i,t,x⟩) h
  · rfl
  · have ne : t ≠ k := by
      rintro rfl
      exact absent (List.mem_map.mpr ⟨(i,t,x), List.mem_filterMap.mpr ⟨_,h,rfl⟩,rfl⟩)
    simp [pick,ne]

theorem Matches.prepare (m : Matches a xs) (es : List (Change.Splice (Change.Entry α))) :
    Matches (Local.prepare a (translate xs es)) (Change.applyEdits xs es) := by
  refine ⟨rfl, fun k => ?_⟩
  rw [prepare_get, m.buckets]
  split
  · exact Change.project_edits_exact _ _ _
  · rename_i h
    simp only [translate, Change.rows, List.filterMap_append, List.map_append,
      List.mem_append, not_or] at h
    rw [missing k xs h.1, missing k (Change.applyEdits xs es) h.2]

/-- Same publication, modulo cross-facet order and the enumeration of roots. -/
structure Related (l : State α) (s : Change.State α) : Prop where
  revision : l.revision = s.revision
  births : l.birth = s.birth
  layout : Matches l.value.layout s.value.entries

variable {l : State α} {s : Change.State α}

theorem initial : Related (empty (α := α)) Change.empty :=
  ⟨rfl, rfl, rfl, fun _ => by simp [empty, Change.empty, Layout.get]⟩

def visible (s : Change.State α) :=
  (s.revision, binding (Change.current s.value), aggregation (Change.current s.value), s.birth)

theorem Related.observe (r : Related l s) : Local.observe l = visible s := by
  refine Prod.ext r.revision (Prod.ext (funext (r.layout.binding s.value.unique))
    (Prod.ext (funext fun k => ?_) r.births))
  change l.value.layout.read k = aggregation (Change.current s.value) k
  rw [r.layout.read]
  have accepted : Change.stage s.value (.ok []) = .ok s.value := by
    have u := s.value.unique
    simp [Change.stage, Change.makeTape, Change.applyEdits, u]
  exact Change.facet_exact (Laws.snapshot α) [] k s.value s.value [] accepted

private def commitRows (s : Change.State α) (ys : List (Change.Entry α)) :=
  match Change.makeTape ys with
  | .error _ => s
  | .ok t => Change.advance s t

private theorem Related.publish (r : Related l s) (m : Matches a xs) :
    Related (Local.publish l a) (commitRows s xs) := by
  unfold Local.publish commitRows Change.makeTape
  by_cases h : ((Change.rows xs).map Prod.fst).Nodup
  · rw [dite_eq_left (m.valid.mpr h), dite_eq_left h]
    refine ⟨congrArg (· + 1) r.revision, ?_, m⟩
    funext k
    simp [Change.advance, m.owners, r.revision, r.births]
  · rw [dite_eq_right (mt m.valid.mp h), dite_eq_right h]
    exact r

def project (s : Change.State α) : Change.Batch α → Batch α
  | .error msg => .error msg
  | .ok es => .ok (translate s.value.entries es)

theorem Related.step (r : Related l s) (b : Change.Batch α) :
    Related (Local.step l (project s b)) (Change.step s b) := by
  cases b with
  | error => exact r
  | ok es => exact r.publish (r.layout.prepare es)

def compile (s : Change.State α) : List (Change.Batch α) → List (Batch α)
  | [] => []
  | b :: bs => project s b :: compile (Change.step s b) bs

theorem Related.replay (r : Related l s) (log : List (Change.Batch α)) :
    Related (Local.replay l (compile s log)) (Change.replay s log) := by
  induction log generalizing l s with
  | nil => exact r
  | cons b bs ih => exact ih (r.step b)

theorem replay_exact (log : List (Change.Batch α)) :
    observe (replay empty (compile Change.empty log)) =
      visible (Change.replay Change.empty log) :=
  (initial.replay log).observe

private def extractRow (k : String) (r : Nat × Route α) :=
  pick k (.contribution r)

private theorem extract_group (ks : List String) (unique : ks.Nodup)
    (f : String → List (Item α)) (k : String) :
    (groupRows ks f).filterMap (extractRow k) = if k ∈ ks then f k else [] := by
  induction ks with
  | nil => simp [groupRows]
  | cons t ts ih =>
    obtain ⟨fresh,tail⟩ := List.nodup_cons.mp unique
    change ((f t).map (label t) ++ groupRows ts f).filterMap _ = _
    rw [List.filterMap_append, ih tail]
    by_cases h : t = k
    · subst t
      have eq : extractRow k ∘ label k = (some : Item α → _) := by
        funext x; simp [extractRow, label, pick]
      simp [List.filterMap_map, eq, fresh]
    · simp [List.filterMap_map, Function.comp_def, extractRow, label, pick, h, Ne.symm h]

/-- Every family admits a positional realization. No choice of enumeration
is needed in the local interpreter. This includes invalid drafts. -/
theorem realize (a : Layout α) : ∃ xs, Matches a xs := by
  obtain ⟨ds, h⟩ := Quot.exists_rep a.owners
  refine ⟨Change.pack ds (groupRows (distinct a.names) a.get), ?_, fun k => ?_⟩
  · rw [Change.pack_roots]; exact h.symm
  · have dropOwners : (ds.map (Change.Entry.owner (α := α))).filterMap (pick k) = [] := by
      simp [List.filterMap_map, Function.comp_def, pick]
    unfold Change.pack
    rw [List.filterMap_append, dropOwners, List.nil_append, List.filterMap_map]
    change a.get k = (groupRows (distinct a.names) a.get).filterMap (extractRow k)
    rw [extract_group _ (nodup_distinct _)]
    by_cases h : k ∈ a.names <;> simp [Layout.get,h]

theorem Related.simulate (r : Related l s) (b : Batch α) :
    ∃ old, Related (Local.step l b) (Change.step s old) := by
  cases b with
  | error msg => exact ⟨.error msg,r⟩
  | ok p =>
    obtain ⟨ys,m⟩ := realize (prepare l.value.layout p)
    refine ⟨Change.replace s.value ys, ?_⟩
    have eq : Change.step s (Change.replace s.value ys) = commitRows s ys := by
      simp [Change.step, Change.replace, Change.stage, Change.applyEdits, Change.edit, commitRows]
      cases Change.makeTape ys <;> rfl
    rw [eq]
    exact r.publish m

/-- The reverse simulation uses one atomic replacement per successful host
request, with exactly the same duplicate check and revision behavior. -/
theorem Related.simulate_log (r : Related l s) (log : List (Batch α)) :
    ∃ old, old.length = log.length ∧ Related (Local.replay l log) (Change.replay s old) := by
  induction log generalizing l s with
  | nil => exact ⟨[],rfl,r⟩
  | cons b bs ih =>
    obtain ⟨a,ha⟩ := r.simulate b
    obtain ⟨as,len,hs⟩ := ih ha
    exact ⟨a :: as, by simp [len], hs⟩

theorem simulate_exact (log : List (Batch α)) :
    ∃ old : List (Change.Batch α), old.length = log.length ∧
      visible (Change.replay Change.empty old) = observe (replay empty log) := by
  obtain ⟨old,len,r⟩ := initial.simulate_log log
  exact ⟨old,len,r.observe.symm⟩

/-- An implementation may enumerate facet names in any order, or keep
an empty bucket after deletion. Neither affects future local commands. -/
structure Equivalent (a b : State α) : Prop where
  revision : a.revision = b.revision
  birth : a.birth = b.birth
  owners : a.value.layout.owners = b.value.layout.owners
  buckets : ∀ k, a.value.layout.get k = b.value.layout.get k

variable {x y : State α}

theorem Equivalent.observe (e : Equivalent x y) : Local.observe x = Local.observe y := by
  obtain ⟨xs,h⟩ := realize x.value.layout
  have g : Matches y.value.layout xs :=
    ⟨e.owners.symm.trans h.owners, fun k => (e.buckets k).symm.trans (h.buckets k)⟩
  have ok := h.valid.mp x.value.unique
  refine Prod.ext e.revision (Prod.ext ?_ (Prod.ext ?_ e.birth))
  · exact funext fun i => (h.binding ok i).trans (g.binding ok i).symm
  · exact funext fun k => (h.read k).trans (g.read k).symm

theorem Equivalent.step (e : Equivalent x y) (b : Batch α) :
    Equivalent (Local.step x b) (Local.step y b) := by
  cases b with
  | error => exact e
  | ok p =>
    let a := prepare x.value.layout p
    let c := prepare y.value.layout p
    have same : ∀ k, a.get k = c.get k := by
      intro k
      simp only [a,c,prepare_get,e.buckets]
    have graphEq : a.owners = c.owners := by simp [a,c,prepare,e.owners]
    obtain ⟨xs,h⟩ := realize a
    have g : Matches c xs :=
      ⟨graphEq.symm.trans h.owners, fun k => (same k).symm.trans (h.buckets k)⟩
    have ok := h.valid.trans g.valid.symm
    change Equivalent (publish x a) (publish y c)
    unfold publish
    by_cases good : a.handles.Nodup
    · rw [dite_eq_left good,dite_eq_left (ok.mp good)]
      exact ⟨congrArg (· + 1) e.revision, by simp [e.birth,graphEq,e.revision], graphEq, same⟩
    · rw [dite_eq_right good,dite_eq_right (mt ok.mpr good)]
      exact e

theorem Equivalent.future (e : Equivalent x y) (log : List (Batch α)) :
    Local.observe (replay x log) = Local.observe (replay y log) := by
  induction log generalizing x y with
  | nil => exact e.observe
  | cons b bs ih => exact ih (e.step b)

/-- Connect the new observations directly to the existing cache theorem. -/
theorem incremental_exact (log : List (Change.Batch α)) :
    let c := Incremental.interpret Incremental.init log
    observe (replay empty (compile Change.empty log)) =
      (c.revision, binding (Change.current c.tape), c.read, c.birth) := by
  rw [replay_exact]
  exact (congrArg (fun z => (z.1.1, z.2)) (Incremental.replay_exact log)).symm

/-- No uniform command on local states implements deletion by global
offset. Even two rows on different facets suffice to distinguish it. -/
private def left : Change.Entry Nat := .contribution (0,"a",⟨.normal,none,7⟩)
private def right : Change.Entry Nat := .contribution (1,"b",⟨.normal,none,8⟩)
private def mount (xs : List (Change.Entry Nat)) : Change.State Nat :=
  Change.step Change.empty (.ok [⟨0,0,xs⟩])
private def firstA := mount [left,right]
private def firstB := mount [right,left]
private def both : State Nat := step empty (.ok {
  names := ["a","b"]
  edits := fun k => if k = "a" then [⟨0,0,[(0,⟨.normal,none,7⟩)]⟩]
                    else [⟨0,0,[(1,⟨.normal,none,8⟩)]⟩] })

private theorem ambiguous : Related both firstA ∧ Related both firstB := by
  have h (k : String) : both.value.layout.get k = [left,right].filterMap (pick k) := by
    by_cases a : k = "a"
    · subst k; rfl
    by_cases b : k = "b"
    · subst k; rfl
    have absent : k ∉ both.value.layout.names := by
      change k ∉ ["a","b"]
      simp [a,b]
    rw [Layout.get, ite_eq_right absent]
    simp [left,right,pick,Ne.symm a,Ne.symm b]
  refine ⟨⟨rfl,rfl,rfl,h⟩, ⟨rfl,rfl,rfl,fun k => ?_⟩⟩
  rw [h]
  change _ = [right,left].filterMap (pick k)
  by_cases a : "a" = k
  · subst k; rfl
  · by_cases b : "b" = k <;> simp [left,right,pick,a,b]

theorem global_order_unrecoverable :
    ¬ ∃ order : State Nat → List Nat, ∀ l s, Related l s →
      order l = (Change.rows s.value.entries).map Prod.fst := by
  rintro ⟨order,h⟩
  have eq := (h _ _ ambiguous.1).symm.trans (h _ _ ambiguous.2)
  exact (by decide : [0,1] ≠ [1,0]) eq

theorem global_delete_unrecoverable :
    ¬ ∃ delete : State Nat → List Nat, ∀ l s, Related l s →
      delete l = aggregation (Change.current (Change.step s (.ok [⟨0,1,[]⟩])).value) "a" := by
  rintro ⟨delete,h⟩
  have eq := (h _ _ ambiguous.1).symm.trans (h _ _ ambiguous.2)
  exact (by decide : ([] : List Nat) ≠ [7]) eq

end Plankton.Local
