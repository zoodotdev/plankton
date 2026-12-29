import PlanktonPrelude
import TypeScript
import Rust
import Elm

open Plankton

-- Application code composes a new reducer without registering an emitter.
private def second := Prelude.after .dropFirst Prelude.first

private def exampleProgram := plankton% {
  Σ ordered : Reading via Prelude.collect
  Σ backwards : Reading via Prelude.reverse
  Σ remaining : Reading via Prelude.rest
  Σ winner : Reading via Prelude.first
  Σ terminal : Reading via Prelude.last
  Σ total : Reading via Prelude.count
  Σ active : Reading via Prelude.nonempty
  Σ runnerup : Reading via second
  ⚙ meter : Meter := init() ∿ report(ordered, winner, total, active) []
}

#guard (do
  let graph ← check exampleProgram
  Interface.infer graph).toOption == some [
    ("init", Interface.Port.acquire [] "Meter"),
    ("report", .observe "Meter" ["List<Reading>", "Option<Reading>", "Nat", "Bool"])]

-- The long form always requests a host function, even with a library name.
#guard (do
  let graph ← check plankton% { Σ labels : Label → Labels via collect }
  Interface.infer graph).toOption == some [("collect", Interface.Port.combine "Label" "Labels")]

private def inputs : List (List Nat) := [[], [0], [3,1], [5,2,5,0], [9,8,7,6,5]]

private def expected (target : Target) : (p : Projection) → p.Value Nat → String
  | .items, xs => (if target == .rust then "vec!" else "") ++ @toString (List Nat) _ xs
  | .length, n => @toString Nat _ n
  | .nonempty, b => if target == .elm then (match b with | true => "True" | false => "False") else @toString Bool _ b
  | .head, v => match target, (v : Option Nat) with
    | .rust, none => "None"
    | .rust, some x => s!"Some({x})"
    | .elm, none => "Nothing"
    | .elm, some x => s!"Just {x}"
    | .ts, none => "{kind:'none'}"
    | .ts, some x => "{kind:'some',value:" ++ toString x ++ "}"

def main : IO Unit := do
  let mut ts := "import assert from 'node:assert/strict'\n"
  let mut rust := "fn main(){\n"
  let mut elm := "port module PreludeCases exposing (main)\nport report : Bool -> Cmd msg\n"
  let mut assertions := #[]
  for (name,d) in exampleProgram do
    let .fold _ (.portable r) := d | continue
    let (t,fn) := TypeScript.reduction "number" r
    ts := ts ++ s!"const {name}:(values:readonly number[])=>{t} = {fn};\n"
    let (t,fn) := Rust.reduction "usize" r
    rust := rust ++ s!"fn {name}(xs:Vec<usize>)->{t}" ++ "{" ++ fn ++ "}\n"
    let (t,fn) := Elm.reduction "Int" r
    elm := elm ++ s!"{name} : List Int -> {t}\n{name} = {fn}\n"
    for xs in inputs do
      let want := fun lang => expected lang r.result (r.eval xs)
      ts := ts ++ s!"assert.deepEqual({name}(Object.freeze({xs})),{want .ts});\n"
      rust := rust ++ s!"assert_eq!({name}(vec!{xs}),{want .rust});\n"
      assertions := assertions.push s!"{name} {xs} == {want .elm}"
  elm := elm ++ "main : Program () () Never\nmain = Platform.worker\n    { init = \\() -> ( (), report (List.all identity [ " ++
    String.intercalate ", " assertions.toList ++
    " ]) )\n    , update = \\msg _ -> never msg\n    , subscriptions = \\_ -> Sub.none\n    }\n"
  IO.FS.writeFile ".lake/prelude.ts" ts
  IO.FS.writeFile ".lake/prelude.rs" (rust ++ "}\n")
  IO.FS.writeFile ".lake/PreludeCases.elm" elm
  IO.println s!"Generated {assertions.size} reduction checks per target."
