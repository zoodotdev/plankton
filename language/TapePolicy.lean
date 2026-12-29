import Adaptive
import Platforms

namespace Plankton.Tape

/-- The policy sees only natural numbers, never application values.
Interpret it with Lean arithmetic or emit expressions for a target. -/
structure Arithmetic (E : Type) where
  lit : Nat → E
  add : E → E → E
  mul : E → E → E
  sub : E → E → E
  log : E → E
  less : E → E → E → E → E

def credit {E} (a : Arithmetic E) (width here atIndex prior : E) : E :=
  let travel := a.add (a.sub here atIndex) (a.sub atIndex here)
  let bound := a.mul (a.lit 3) (a.add (a.log width) (a.lit 1))
  a.less bound travel (a.add prior (a.sub travel bound)) (a.lit 0)

-- A replacement implies a nonempty sequence.
def threshold {E} (a : Arithmetic E) (width : E) :=
  a.sub (a.mul (a.lit 2) width) (a.lit 1)

def choose {E} (a : Arithmetic E) (width next stay promote : E) :=
  a.less next (threshold a width) stay promote

def natural : Arithmetic Nat :=
  ⟨id, Nat.add, Nat.mul, Nat.sub, Nat.log2, fun x y l r => if x < y then l else r⟩

/-- The generated decision has the same inputs as the adaptive store's
singleton replacement case. Out-of-range requests stay outside this API. -/
theorem credit_exact {α} (c : Indexed.Cursor α) (i k : Nat) (x : Change.Entry α)
    (h : i < Cost.width c) :
    credit natural (Cost.width c) (Indexed.top c.left).size i k =
      Adaptive.nextCredit c k [⟨i,1,[x]⟩] := by
  simp only [Adaptive.nextCredit, ite_eq_left h, Cost.advance, Cost.distance,
    Nat.min_eq_right (Nat.le_of_lt h)]
  rfl

theorem threshold_exact (n : Nat) (h : 0 < n) :
    threshold natural n = Cost.startup n := by
  change 2*n-1 = max 1 (2*n-1)
  omega

theorem choose_exact (n next stay promote : Nat) (h : 0 < n) :
    choose natural n next stay promote =
      if Cost.startup n ≤ next then promote else stay := by
  rw [choose, threshold_exact n h]
  change (if next < Cost.startup n then stay else promote) = _
  split <;> split <;> omega

private def infixOp (op x y : String) := "(" ++ x ++ " " ++ op ++ " " ++ y ++ ")"

private def emit (t : Target) : Arithmetic String where
  lit := toString
  add x y := if t == .rust then "usize::saturating_add(" ++ x ++ ", " ++ y ++ ")"
    else infixOp "+" x y
  mul x y := if t == .rust then "usize::saturating_mul(" ++ x ++ ", " ++ y ++ ")"
    else infixOp "*" x y
  sub x y := match t with
    | .rust => "usize::saturating_sub(" ++ x ++ ", " ++ y ++ ")"
    | .elm => "(max 0 (" ++ x ++ " - " ++ y ++ "))"
    | .ts => "Math.max(0, " ++ x ++ " - " ++ y ++ ")"
  log x := match t with
    | .rust => x ++ ".ilog2() as usize"
    | .elm => "(logFloor " ++ x ++ ")"
    | .ts => "(31 - Math.clz32(" ++ x ++ "))"
  less x y l r := match t with
    | .rust => "if " ++ x ++ " < " ++ y ++ " { " ++ l ++ " } else { " ++ r ++ " }"
    | .elm => "if " ++ x ++ " < " ++ y ++ " then " ++ l ++ " else " ++ r
    | .ts => x ++ " < " ++ y ++ " ? " ++ l ++ " : " ++ r

def source (t : Target) : String :=
  let k := credit (emit t) "width" "here" "index" "prior"
  let pick := choose (emit t) "width" "next"
  match t with
  | .rust => "fn decide(width: usize, here: usize, index: usize, prior: usize) -> Option<usize> {
    let next = " ++ k ++ ";
    " ++ pick "Some(next)" "None" ++ "
}\n"
  | .ts => "export function decide(width: number, here: number, index: number, prior: number): number | null {
  const next = " ++ k ++ "
  return " ++ pick "next" "null" ++ "
}\n"
  | .elm => "module TapePolicy exposing (decide)

logFloor : Int -> Int
logFloor n =
    if n < 2 then 0 else 1 + logFloor (n // 2)

decide : Int -> Int -> Int -> Int -> Maybe Int
decide width here index prior =
    let
        next = " ++ k ++ "
    in
    " ++ pick "Just next" "Nothing" ++ "
"

end Plankton.Tape
