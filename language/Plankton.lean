import Lean

namespace Plankton
open Lean

inductive Rank where
  | lowest | low | normal | high | highest
  deriving ToJson, Repr, DecidableEq

/-- A binding either reads a host source or captures the enclosing export.
Only host sources accept precedence and binding keys in the surface language. -/
inductive Source where
  | read (name : String) (rank : Rank) (key : Option String)
  | self
  deriving ToJson, Repr, BEq

inductive Item where
  | use (name : String)
  | bind (token : String) (source : Source)
  deriving ToJson, Repr, BEq

inductive Delivery where
  | live | subscription
  deriving ToJson, Repr, BEq, DecidableEq

/-- A plain watcher may be sampled. A subscription needs a cleanup callback. -/
structure Watch where
  hook : String
  inputs : List String
  delivery : Delivery
  deriving ToJson, Repr, BEq

/-- Portable reductions operate on the inputs remaining after precedence
and binding-key selection. A pipeline preserves the element type until
the final projection, which determines its result without a host symbol. -/
inductive ListStep where
  | reverse | dropFirst
  deriving ToJson, Repr, BEq

inductive Projection where
  | items | head | length | nonempty
  deriving ToJson, Repr, BEq

structure Reduction where
  steps : List ListStep := []
  result : Projection := .items
  deriving ToJson, Repr, BEq

def Projection.output (input : String) : Projection → String
  | .items => s!"List<{input}>"
  | .head => s!"Option<{input}>"
  | .length => "Nat"
  | .nonempty => "Bool"

def Projection.Value (α : Type) : Projection → Type
  | .items => List α
  | .head => Option α
  | .length => Nat
  | .nonempty => Bool

def Projection.eval (xs : List α) : (p : Projection) → p.Value α
  | .items => xs
  | .head => xs.head?
  | .length => xs.length
  | .nonempty => !xs.isEmpty

def Reduction.eval (r : Reduction) (xs : List α) : r.result.Value α :=
  let values := r.steps.foldl (fun acc step => match step with
    | .reverse => acc.reverse
    | .dropFirst => acc.drop 1) xs
  r.result.eval values

inductive Combiner where
  | host (output name : String)
  | portable (reduction : Reduction)
  deriving ToJson, Repr, BEq

def Combiner.outputType (input : String) : Combiner → String
  | .host output _ => output
  | .portable r => r.result.output input

/-- The output policy also determines which sources the contract admits. -/
inductive Policy where
  | reduce (combine : Combiner)
  | resolve
  deriving ToJson, Repr, BEq

/-- A unit acquisition owns replaceable children without calling any host port. -/
inductive Acquisition where
  | unit
  | host (exports make : String) (deps : List String) (watch : Option Watch) (lease : Option String)
  deriving ToJson, Repr, BEq

/-- A contract consumes bindings. A composition preserves ordered children,
optionally giving them a mount identity. Even an empty mount is observable. -/
inductive Decl where
  | contract (input : String) (policy : Policy)
  | compose (mount : Option Acquisition) (items : List Item)
  deriving ToJson, Repr, BEq

abbrev Program := List (String × Decl)

/-- Only backward references are in scope, so a graph has a construction order. -/
structure Checked where
  private mk ::
  declarations : Program
  deriving ToJson

private def expectRef (env : Program) (name kind : String) (accept : Decl → Bool) :
    Except String Decl := do
  let some d := env.lookup name | throw s!"unknown or forward reference '{name}'"
  unless accept d do throw s!"expected {kind} at '{name}'"
  return d

private def checkItems (env : Program) (owner : Option String) (xs : List Item) :
    Except String Unit := do
  for x in xs do
    match x with
    | .use n =>
      discard <| expectRef env n "extension" fun
        | .compose .. => true
        | _ => false
    | .bind f (.read ..) =>
      discard <| expectRef env f "facet" fun | .contract _ (.reduce _) => true | _ => false
    | .bind n .self =>
      let some t := owner | throw "self needs an enclosing factory"
      let .contract cap .resolve ← expectRef env n "service" (fun | .contract _ .resolve => true | _ => false)
        | throw "expected service"
      unless t == cap do throw s!"'{n}' needs {cap}, got {t}"

def check (p : Program) : Except String Checked := do
  let mut env : Program := []
  for (n, d) in p do
    if (env.lookup n).isSome then throw s!"duplicate declaration '{n}'"
    match d with
    | .compose (some (.host t _ deps watch _)) xs =>
      for dep in deps do
        discard <| expectRef env dep "factory" fun | .compose (some _) _ => true | _ => false
      if let some ⟨_, obs, _⟩ := watch then
        for token in obs do
          discard <| expectRef env token "contract" fun
            | .contract .. => true
            | _ => false
      checkItems env (some t) xs
    | .compose _ xs => checkItems env none xs
    | _ => pure ()
    env := (n, d) :: env
  return ⟨p⟩

end Plankton
