import Repair
import ResourceOrder

namespace Plankton.PersistentCleanup
open CleanupOrder Lifecycle Planning Repair

/-- Pages contain only stable identities. The order within the pages is
the reverse of cleanup order, so aligned drafts can use acquisition order. -/
abbrev Pages := List (List Nat)

def width : Nat := 64

structure Edit where
  left : Pages
  removed : Pages
  inserted : Pages
  right : Pages

def Edit.old (e : Edit) := e.left ++ e.removed ++ e.right
def Edit.next (e : Edit) := e.left ++ e.inserted ++ e.right
def release (pages : Pages) := pages.flatten.reverse

/-- Candidate selection still tests the entire opposite membership set.
A key moved across the edit boundary must never be restarted. -/
def delta (pages : Pages) (live : List Nat) :=
  pages.flatten.filter fun k => !live.contains k

private theorem skipShared (l m r n : Pages) :
    delta (l ++ m ++ r) (l ++ n ++ r).flatten =
    delta m (l ++ n ++ r).flatten := by
  let live := (l ++ n ++ r).flatten
  have drop (p : Pages) (sub : p.flatten ⊆ live) : delta p live = [] := by
    apply List.filter_eq_nil_iff.mpr
    intro a h
    simp [sub h]
  have left := drop l (by intro a h; simp [live,h])
  have right := drop r (by intro a h; simp [live,h])
  change delta _ live = delta _ live
  unfold delta at *
  simp only [List.flatten_append, List.filter_append, left, right, List.nil_append, List.append_nil]

theorem retireExact (e : Edit) :
    (delta e.removed e.next.flatten).reverse =
    retiring (release e.old) e.next.flatten := by
  rw [← show delta e.old e.next.flatten = delta e.removed e.next.flatten from
    skipShared e.left e.removed e.right e.inserted]
  simp [delta, retiring, release, List.filter_reverse]

/-- Only aligned drafts use page order to enumerate starts. Repaired
drafts always enumerate starts in the original acquisition order. -/
theorem startExact (e : Edit) :
    delta e.inserted e.old.flatten = delta e.next e.old.flatten :=
  (skipShared e.left e.inserted e.right e.removed).symm

/-- A matcher may stop at either boundary (for example to coalesce a short
page). A reused page must match every key on that side of the new sequence.
The middle can be repacked with any page boundaries. -/
inductive Match : Pages → List Nat → Edit → Prop where
  | rebuild (old middle : Pages) : Match old middle.flatten ⟨[],old,middle,[]⟩
  | front {old keys e} (page : List Nat) : Match old keys e →
      Match (page :: old) (page ++ keys) {e with left := page :: e.left}
  | back {old keys e} (page : List Nat) : Match old keys e →
      Match (old ++ [page]) (keys ++ page) {e with right := e.right ++ [page]}

theorem Match.exactPlans {old keys e} (h : Match old keys e) :
    e.old = old ∧ e.next.flatten = keys := by
  induction h with
  | rebuild => simp [Edit.old,Edit.next]
  | front page _ ih =>
    simp [Edit.old,Edit.next] at ih ⊢
    exact ⟨ih.1, by rw [ih.2]⟩
  | back page _ ih =>
    simp [Edit.old,Edit.next] at ih ⊢
    rw [← ih.1, ← ih.2]
    simp

/-- The result can become the input to the next edit. No previous history
is needed, even after insertions, moves or changes to page boundaries. -/
theorem Match.transition {old keys e} (h : Match old keys e) :
    release e.next = keys.reverse ∧
    (delta e.removed keys).reverse = retiring (release old) keys ∧
    delta e.inserted old.flatten = keys.filter (fun k => !old.flatten.contains k) := by
  obtain ⟨rfl,rfl⟩ := h.exactPlans
  exact ⟨rfl, retireExact e, startExact e⟩

/-- Number of candidate keys inspected by the retirement filter.
This excludes discovery, page matching and publishing the registry. -/
theorem candidates (pages : Pages) (bounded : ∀ p ∈ pages, p.length ≤ width) :
    pages.flatten.length ≤ pages.length * width := by
  induction pages with
  | nil => simp
  | cons p rest ih =>
    have a := bounded p (by simp)
    have b := ih (fun q m => bounded q (by simp [m]))
    simp only [List.flatten_cons,List.length_append,List.length_cons,Nat.add_mul,Nat.one_mul]
    omega

/-- Exact equivalence to full traversal followed by full retirement
filtering, including independent sibling order, for a published plan. -/
theorem plannedRetire (e : Edit) {edges keep roots fuel done}
    (closed : ClosedRepair edges keep) (earlier : Earlier edges keep roots)
    (finished : walk (releaseGraph edges) fuel roots [] [] ≠ .error .exhausted)
    (planned : walk (localGraph edges keep) fuel roots [] [] = .ok done)
    (stored : e.old.flatten = done) :
    walk (releaseGraph edges) fuel roots [] [] = .ok done ∧
    (delta e.removed e.next.flatten).reverse = retiring done.reverse e.next.flatten := by
  rw [equivalent closed earlier finished] at planned
  exact ⟨planned, by rw [retireExact,release,stored]⟩

end Plankton.PersistentCleanup
