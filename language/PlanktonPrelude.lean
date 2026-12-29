import PlanktonPrelude.Forms

namespace Plankton.Prelude

/-- Precompose a reusable reduction with a list transformation. -/
def after (step : ListStep) (r : Reduction) : Reduction :=
  { r with steps := step :: r.steps }

def collect : Reduction := {}
def reverse := after .reverse collect
def rest := after .dropFirst collect
def first : Reduction := { result := .head }
def last := after .reverse first
def count : Reduction := { result := .length }
def nonempty : Reduction := { result := .nonempty }

theorem collect_eq (xs : List α) : collect.eval xs = xs := rfl
theorem first_eq (xs : List α) : first.eval xs = xs.head? := rfl
theorem last_eq (xs : List α) : last.eval xs = xs.getLast? := by
  change xs.reverse.head? = xs.getLast?
  simp

theorem count_append (xs ys : List α) :
    count.eval (xs ++ ys) = xs.length + ys.length := List.length_append

theorem nonempty_iff (xs : List α) : nonempty.eval xs = true ↔ xs ≠ [] := by
  change (!xs.isEmpty) = true ↔ xs ≠ []
  simp

theorem after_reverse (r : Reduction) (xs : List α) :
    (after .reverse r).eval xs = r.eval xs.reverse := rfl

theorem after_dropFirst (r : Reduction) (xs : List α) :
    (after .dropFirst r).eval xs = r.eval (xs.drop 1) := rfl

end Plankton.Prelude

namespace Plankton

/-- The input is the sequence *after* precedence and per-key selection.
Two providers conflict even when they supply identical values. -/
inductive Resolution (α : Type) where
  | missing
  | ready (value : α)
  | conflict (first second : α) (rest : List α)
  deriving DecidableEq, Repr

/-- Resolve the collected provider list without losing conflicts or their order. -/
def Prelude.resolve (xs : List α) : Resolution α :=
  match (Prelude.collect.eval xs : List α) with
  | [] => .missing
  | [x] => .ready x
  | x :: y :: rest => .conflict x y rest

end Plankton
