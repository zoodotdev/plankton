import CBackend
import Forth
import ChangeCases
import TapePolicy

open Plankton Change

private def item (i x : Nat) : Entry Nat := .contribution (i,"items",⟨.normal,none,x⟩)

-- Every version, including the original, is observed after the edits.
private def trace (n : Nat) (indices : List Nat) : List String := Id.run do
  let initial : Adaptive.Cache Nat :=
    Adaptive.interpret {} [.ok [⟨0,0,(List.range n).map fun i => item i i⟩]]
  let mut versions := [initial]
  let mut current := initial
  for (i,j) in indices.zipIdx do
    current := (Adaptive.execute current (.ok [⟨i,1,[item i (1000+j)]⟩])).1
    versions := current :: versions
  let fork := fun (c : Adaptive.Cache Nat) =>
    if n == 0 then [c] else [c,(Adaptive.execute c (.ok [⟨0,1,[item 0 2000]⟩])).1]
  return (versions.reverse.flatMap fork).map fun c =>
    let mode := match c.pos with
      | .cursor _ k => toString k
      | .tree _ => "tree"
    mode ++ ":" ++ String.intercalate "," ((c.read "items").map toString)

private def generate (dir : System.FilePath) (target : Target) : IO Unit := do
  let name := match target with
    | .ts => "typescript"
    | .rust => "rust"
    | .elm => "elm"
  let src := "../targets/" ++ name ++ "/ordered/"
  let storage := if target == .elm then src else "../libraries/" ++ name ++ "/src/ordered/"
  let (policy,store) := match target with
    | .ts => ("policy.ts","tape.ts")
    | .rust => ("policy.rs","tape.rs")
    | .elm => ("TapePolicy.elm","Tape.elm")
  IO.FS.createDirAll dir
  IO.FS.writeFile (dir / policy) (Tape.source target)
  IO.FS.writeFile (dir / store) (← IO.FS.readFile (storage ++ store))

  if target != .elm then
    let avl := if target == .ts then "avl.ts" else "avl.rs"
    IO.FS.writeFile (dir / avl) (← IO.FS.readFile (storage ++ avl))
  else
    IO.FS.writeFile (dir / "Ranked.elm") (← IO.FS.readFile (src ++ "Ranked.elm"))
  let moduleName := match target with
    | .ts => "changes.ts"
    | .rust => "changes.rs"
    | .elm => "Changes.elm"
  let support ← IO.FS.readFile (src ++ moduleName ++ ".in")
  IO.FS.writeFile (dir / moduleName) (support ++ Ordered.source target)

def main (args : List String) : IO Unit := do
  if args == ["--libraries"] then
    for (name, target) in [("typescript", Target.ts), ("rust", .rust), ("elm", .elm)] do
      generate (".lake/libraries/" ++ name ++ "/ordered") target
    CBackend.library ".lake/libraries/c"
    return ← Forth.library ".lake/libraries/forth"
  let dir := ".lake/tape/"
  IO.FS.createDirAll dir
  let cases := [(0,[]), (1,[0,0]), (8,[7,0,7,0]), (96,[21,43,44,95,0,95,48,47,0]),
    (96,[95,0,64]), (97,[96,0,96,0,48,49,96]), (128,[127,0,1,127,0,127,64,0]),
    (257,(List.range 40).map fun i => (i * 113 + 41) % 257)]
  match args with
  | ["forth"] => return ← Forth.generate dir cases
  | ["ts"] => return ← generate dir .ts
  | ["rust"] => return ← generate dir .rust
  | ["elm"] => return ← generate dir .elm
  | ["--emit", name] =>
    match name with
    | "typescript" => return ← generate (dir ++ name) .ts
    | "rust" => return ← generate (dir ++ name) .rust
    | "c" => return ← CBackend.library (dir ++ name)
    | "forth" => return ← Forth.generate (dir ++ name) cases
    | "elm" => return ← generate (dir ++ name) .elm
    | _ => throw (IO.userError s!"No native emitter for {name}")
  | ["--fixtures"] => pure ()
  | ["--check"] =>
    Forth.generate dir cases
    for t in [Target.ts,.rust,.elm] do generate dir t
  | _ => throw (IO.userError "Expected ts, rust, elm, forth, --emit <name>, --fixtures or --check")
  let rows := cases.map fun (n,is) => toString (n :: is)
  IO.FS.writeFile (dir ++ "cases.ts") ("export const cases = [" ++ String.intercalate "," rows ++ "]\n")
  IO.FS.writeFile (dir ++ "cases.rs") ("&[&" ++ String.intercalate ",&" rows ++ "]\n")
  IO.FS.writeFile (dir ++ "Cases.elm") ("module Cases exposing (cases)\ncases = [" ++
    String.intercalate "," rows ++ "]\n")
  let versions := cases.flatMap fun (n,is) => trace n is
  let transactions := Ordered.Cases.expected
  let fixtures := Lean.Json.mkObj [
    ("version", Lean.toJson 1),
    ("cases", Lean.toJson (cases.map fun (n,is) => n :: is)),
    ("batches", Ordered.Cases.json),
    ("adaptiveFrames", Lean.toJson versions.length),
    ("orderedFrames", Lean.toJson transactions.length)]
  IO.FS.writeFile (dir ++ "inputs.json") fixtures.compress
  IO.FS.writeFile (dir ++ "expected") (String.intercalate "\n" (versions ++ transactions) ++ "\n")
  let inputs := Ordered.Cases.casesFor
  IO.FS.writeFile (dir ++ "batches.ts") ("import type {Splice} from './changes'\nexport const batches: (Splice<number>[] | null)[] = " ++ inputs .ts)
  IO.FS.writeFile (dir ++ "batches.rs") (inputs .rust)
  IO.FS.writeFile (dir ++ "Batches.elm") ("module Batches exposing (batches)\nimport Changes exposing (Entry(..),Rank(..))\nbatches = " ++ inputs .elm ++ "\n")
