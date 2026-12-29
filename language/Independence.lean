import RegistryLaws

namespace Plankton.Independence
open Laws

/-- Recovery allows *any* pure decoder. A pair of indistinguishable inputs
therefore rules out even decoders outside the Plankton syntax. -/
def Recoverable (available : W → A) (wanted : W → B) : Prop :=
  ∃ decode : A → B, ∀ w, decode (available w) = wanted w

private theorem separate {available : W → A} {wanted : W → B} (x y : W)
    (same : available x = available y) (different : wanted x ≠ wanted y) :
    ¬ Recoverable available wanted := by
  rintro ⟨decode, h⟩
  exact different ((h x).symm.trans ((congrArg decode same).trans (h y)))

/-- After planning, each contribution occurrence has a unique handle. The
handle is opaque, independent of traversal order and of the owner's birth.
Input includes rank, optional shadowing key and an already sampled value. -/
abbrev Route (α : Type) := String × Input α
abbrev Rows (α : Type) := List (Nat × Route α)

structure Scene (α : Type) where
  rows : Rows α
  unique : (rows.map Prod.fst).Nodup
  roots : List Demand := []
  previous : List (List Demand) := []

variable {α : Type}

def composition (s : Scene α) := (s.previous.length + 1, s.roots, s.rows.map Prod.fst)
def binding (s : Scene α) (i : Nat) := s.rows.lookup i

private def selectValues (entries : List (Route α)) (token : String) :=
  let inputs := entries.filterMap fun (t, x) => if t = token then some x else none
  (effective inputs).map Input.value

/-- Expose the entire ordered list at every token, before any final projection. -/
def aggregation (s : Scene α) := selectValues (s.rows.map Prod.snd)

def history (s : Scene α) := s.previous ++ [s.roots]

private def run (m : RegistryModel Unit) (frames : List (List Demand)) :=
  frames.foldl (fun old roots => m.settle old (.ok ⟨roots, ()⟩)) (⟨0, fun _ => none, ()⟩ : Published Unit)

def identity (s : Scene α) := (run (atomic Unit) (history s)).birth

private theorem lookup_row (xs : Rows α) (unique : (xs.map Prod.fst).Nodup)
    (row : Nat × Route α) (member : row ∈ xs) : xs.lookup row.1 = some row.2 := by
  induction xs with
  | nil => contradiction
  | cons a xs ih =>
    obtain ⟨id, route⟩ := a
    obtain ⟨fresh, tail⟩ := List.nodup_cons.mp unique
    rcases List.mem_cons.mp member with rfl | h
    · simp
    · have ne : row.1 ≠ id := fun eq => fresh (List.mem_map.mpr ⟨row, h, eq⟩)
      have neq : (row.1 == id) = false := by simp [ne]
      simpa only [List.lookup_cons, neq] using ih tail h

/-- Materialize the ordered inputs by joining occurrence handles to routes.
All precedence and per-key selection then comes from the existing pure law. -/
def aggregate (order : List Nat) (routes : Nat → Option (Route α)) :=
  selectValues (order.filterMap routes)

theorem aggregation_from_order_and_routes :
    Recoverable (fun s : Scene α => ((composition s).2.2, binding s)) aggregation := by
  refine ⟨fun (order, routes) => aggregate order routes, ?_⟩
  intro s
  have h : s.rows.map (binding s ∘ Prod.fst) = s.rows.map (some ∘ Prod.snd) :=
    List.map_congr_left (lookup_row s.rows s.unique)
  change selectValues ((s.rows.map Prod.fst).filterMap (id ∘ binding s)) = _
  rw [← List.filterMap_map (g := id) (f := binding s), List.map_map, h,
      List.filterMap_map, Function.id_comp, List.filterMap_eq_map]
  rfl

private def plain (x : α) : Input α := ⟨.normal, none, x⟩

/-- Two distinct tokens cannot expose the interleaving between them. -/
theorem composition_independent :
    ¬ Recoverable (fun s : Scene Nat => (binding s, aggregation s, identity s)) composition := by
  let a : Nat × Route Nat := (0, "a", plain 7)
  let b : Nat × Route Nat := (1, "b", plain 8)
  let x : Scene Nat := { rows := [a,b], unique := by decide +revert }
  let y : Scene Nat := { rows := [b,a], unique := by decide +revert }
  apply separate x y
  · refine Prod.ext ?_ (Prod.ext ?_ rfl)
    · funext i
      change [a,b].lookup i = [b,a].lookup i
      match i with
      | 0 | 1 | _ + 2 => rfl
    · funext t
      by_cases h : "a" = t
      · subst t; rfl
      · by_cases hb : "b" = t <;> simp [aggregation, selectValues, x, y, a, b, h, hb]
  · intro eq
    have : [0,1] = [1,0] := congrArg (fun c => c.2.2) eq
    contradiction

/-- Equal sampled values hide which occurrence went to which token. -/
theorem binding_independent :
    ¬ Recoverable (fun s : Scene Nat => (composition s, aggregation s, identity s)) binding := by
  let x : Scene Nat := { rows := [(0,"a",plain 7),(1,"b",plain 7)], unique := by decide }
  let y : Scene Nat := { rows := [(0,"b",plain 7),(1,"a",plain 7)], unique := by decide }
  apply separate x y
  · refine Prod.ext rfl (Prod.ext ?_ rfl)
    funext t
    by_cases h : "a" = t
    · subst t; rfl
    · by_cases hb : "b" = t <;> simp [aggregation, selectValues, x, y, h, hb]
  · intro eq
    have : some ("a",plain 7) = some ("b",plain 7) := congrFun eq 0
    simp at this

/-- Both graphs are at revision three with the same live owner. Only one
history removed the owner at revision two. -/
theorem identity_independent :
    ¬ Recoverable (fun s : Scene Nat => (composition s, binding s, aggregation s)) identity := by
  let live : List Demand := [⟨"paper", []⟩]
  let x : Scene Nat := { rows := [], unique := by simp, roots := live, previous := [live,live] }
  let y : Scene Nat := { x with previous := [live,[]] }
  apply separate x y rfl
  intro eq
  have : some 1 = some 3 := congrFun eq "paper"
  contradiction

/-- If the observation of a binding omits precedence, even retaining
its token, key and value does not determine the ordered aggregate. -/
def unranked (s : Scene α) (i : Nat) :=
  (binding s i).map fun (token, x) => (token, x.key, x.value)

theorem rank_required :
    ¬ Recoverable (fun s : Scene Nat => (composition s, unranked s, identity s)) aggregation := by
  let scene (r : Rank) : Scene Nat :=
    { rows := [(0,"a",plain 7),(1,"a",⟨r,none,8⟩)], unique := by simp }
  apply separate (scene .normal) (scene .high)
  · refine Prod.ext rfl (Prod.ext ?_ rfl)
    funext i
    match i with
    | 0 | 1 | _ + 2 => rfl
  · intro eq
    have : [7,8] = [8,7] := congrFun eq "a"
    contradiction

/-- Publishing a private, uniform, unkeyed contribution alongside every
occurrence preserves the entire stream, including normally shadowed rows. -/
private theorem trace_select (xs : List α) :
    select [] (xs.map plain) = xs.map plain := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp only [List.map_cons, select, plain] at *; rw [ih]

theorem trace_exact (f : FacetModel α) (old : f.State) (xs : List α) :
    f.read (f.publish old (xs.map plain)) = xs := by
  rw [f.publishLaw]
  have order : ordered (xs.map plain) = xs.map plain := by
    have bucket (r : Rank) : (xs.map plain).filter (·.rank == r) =
        if r = .normal then xs.map plain else [] := by
      induction xs with
      | nil => simp
      | cons x xs ih => cases r <;> simp [plain] at ih ⊢ <;> exact ih
    simp [ordered, priorityOrder, bucket]
  unfold effective
  rw [order, trace_select]
  simp [List.map_map, Function.comp_def, plain]

theorem instrumented (f : FacetModel (Nat × Route α)) (old : f.State) :
    Recoverable (fun s : Scene α => f.read (f.publish old (s.rows.map plain)))
      (fun s => ((composition s).2.2, binding s)) := by
  refine ⟨fun rows => (rows.map Prod.fst, fun i => rows.lookup i), ?_⟩
  intro s
  simp only [trace_exact]
  rfl

/-- Replay needs only the live keys of each successful revision. An absent
key loses its birth stamp. A retained key keeps the original stamp. -/
private def advance (key : String) (state : Nat × Option Nat) (keys : List String) :=
  (state.1 + 1, if key ∈ keys then some (state.2.getD (state.1 + 1)) else none)

def replay (frames : List (List String)) (key : String) : Option Nat :=
  (frames.foldl (advance key) (0, none)).2

theorem replay_exact (m : RegistryModel Unit) (frames : List (List Demand)) (key : String) :
    replay (frames.map liveKeys) key = (run m frames).birth key := by
  unfold replay run
  suffices ∀ old : Published Unit,
      ((frames.map liveKeys).foldl (advance key)
          (old.revision, old.birth key)).2 =
      (frames.foldl (fun acc roots => m.settle acc (.ok ⟨roots, ()⟩)) old).birth key from
    this ⟨0, fun _ => none, ()⟩
  induction frames with
  | nil => intro old; rfl
  | cons roots frames ih =>
    intro old
    simp only [List.map_cons, List.foldl_cons, m.commit]
    simpa only [m.commit, publish, advance] using ih (publish old ⟨roots, ()⟩)

theorem identity_from_history :
    Recoverable (fun s : Scene α => (history s).map liveKeys) identity :=
  ⟨replay, fun s => funext (replay_exact (atomic Unit) (history s))⟩

/-- One extra facet of occurrence records and the sequence of committed
owner demands suffice for all four observations in this model. -/
theorem recover_all (f : FacetModel (Nat × Route α)) (old : f.State) :
    Recoverable (fun s : Scene α =>
      (f.read (f.publish old (s.rows.map plain)), s.previous, s.roots))
      (fun s => (composition s, binding s, aggregation s, identity s)) := by
  obtain ⟨readRows, rows⟩ := instrumented f old
  obtain ⟨collect, values⟩ := aggregation_from_order_and_routes (α := α)
  obtain ⟨birth, stamps⟩ := identity_from_history (α := α)
  refine ⟨fun (trace, previous, roots) =>
    let ordered := readRows trace
    ((previous.length + 1, roots, ordered.1), ordered.2, collect ordered,
      birth ((previous ++ [roots]).map liveKeys)), ?_⟩
  intro s
  simp only [rows, values]
  exact congrArg (fun b => (composition s, binding s, aggregation s, b)) (stamps s)

end Plankton.Independence
