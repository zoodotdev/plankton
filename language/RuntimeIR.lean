namespace Plankton.RuntimeIR

/-- Native expressions and types are opaque leaves. Control flow and mutations
are explicit so lowering never has to parse a host-language statement. -/
abbrev Expr := String

inductive Storage where
  | table (key value : String)
  | weakTable (key value : String)
  | members (key : String)
  | buffer (value : String)

inductive Iteration where
  | each (item : String) (source : Expr)
  | indexed (item index : String) (source : Expr)
  | reverseKeys (key : String) (table : Expr)

/-- The host owns the effect implementation. Returning an awaited release
and continuing after one have different failure and cleanup behavior. -/
inductive Effect where
  | invoke (call : Expr)
  | waitFor (call : Expr)
  | returnAfter (call : Expr)

inductive Code where
  | skip
  | seq (first second : Code)
  | alloc (name : String) (kind : Storage)
  | declare (name typeName : String)
  | bind (name : String) (value : Expr)
  | assign (place value : Expr)
  | put (table key value : Expr)
  | insert (members key : Expr)
  | erase (collection key : Expr)
  | append (buffer value : Expr)
  | loop (iteration : Iteration) (body : Code)
  | branch (test : Expr) (yes no : Code)
  | effect (action : Effect)
  | handle (body onError : Code)
  | ensure (body cleanup : Code)
  | raise (error : Expr)
  | exit (value : Expr)
  | procedure (name arguments : String) (body : Code)

def block (xs : List Code) := xs.foldr Code.seq .skip
def guardIf (test : Expr) (body : Code) := Code.branch test body .skip
def invoke (call : Expr) := Code.effect (.invoke call)

/-- A syntactic check for explicit suspension. Native calls remain opaque. -/
def Code.suspends : Code → Bool
  | .effect (.waitFor _) | .effect (.returnAfter _) => true
  | .seq a b | .branch _ a b | .handle a b | .ensure a b => a.suspends || b.suspends
  | .loop _ body | .procedure _ _ body => body.suspends
  | _ => false

theorem block_suspends (xs : List Code) : (block xs).suspends = xs.any Code.suspends := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp [block, Code.suspends] at ih ⊢; rw [ih]

end Plankton.RuntimeIR
