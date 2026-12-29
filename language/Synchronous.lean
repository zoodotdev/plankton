import Platform

namespace Plankton

/-- An owner can forward reads to a live resource or retain its initial export. -/
inductive Exports where
  | live | captured
  deriving DecidableEq

/-- Explicit refresh is independent of transaction settlement. -/
inductive RefreshErrors where
  | failFast | collect

namespace Exports

/-- These steps describe a single owner within the machine's create operation.
Stage transfers cleanup responsibility to the draft before user getters run. -/
inductive Mount where
  | inputs | construct | stage | capture | children | finish
  deriving DecidableEq

def mount (s : Exports) : List Mount :=
  [.inputs, .construct, .stage] ++
    (match s with | .live => [] | .captured => [.capture]) ++
    [.children, .finish]

theorem stagedBeforeReads (s : Exports) :
    ∃ rest, s.mount = [.inputs, .construct, .stage] ++ rest ∧
      .children ∈ rest ∧ .stage ∉ rest ∧ (.capture ∈ rest ↔ s = .captured) := by
  cases s
  · exact ⟨[.children,.finish], by simp [mount]⟩
  · exact ⟨[.capture,.children,.finish], by simp [mount]⟩

end Exports
end Plankton
