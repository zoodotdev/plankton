import ChangeCases
import TapePolicy

namespace Plankton.Forth
open Change Ordered Laws

private def stack : Tape.Arithmetic String where
  lit := toString
  add a b := a ++ " " ++ b ++ " +"
  mul a b := a ++ " " ++ b ++ " *"
  sub a b := a ++ " " ++ b ++ " - 0 max"
  log a := a ++ " log-floor"
  less a b t f := a ++ " " ++ b ++ " < if " ++ t ++ " else " ++ f ++ " then"

private def stamp (live prior : Bool) :=
  match birth live prior with
  | .retain => "prior"
  | .erase => "0"
  | .create => "revision 1+"

/-- Each intermediate draft is a local pointer. Only the successful path
publishes its refreshed roots. A null batch and an empty batch are distinct. -/
private abbrev backend : Runtime where
  State := String
  Request := String
  Edits := String
  Edit := String
  Draft := String
  Checked := String
  Dirty := String
  Facets := String
  Births := String
  Result := String
  submit b no bump yes := b ++ " -1 = if " ++ no () ++ " exit then\n  " ++ b ++
    " 0= if " ++ bump () ++ " exit then\n  " ++ yes b
  reject s := s ++ " reject"
  bump s := s ++ " draft publish"
  start s := s ++ " draft"
  step d e := d ++ " " ++ e ++ " apply-edit"
  fold es f d := d ++ " { d } " ++ es ++ " begin dup while dup @ { e } " ++
    f "d" "e" ++ " tail repeat drop"
  validate xs no yes := xs ++ "\n  d conflicts @ if " ++ no () ++ " exit then\n  " ++ yes "d" "d"
  facets _ d _ := d ++ " refresh-facets"
  births _ d _ := d ++ " refresh-births"
  publish _ _ d _ f b := f ++ " " ++ b ++ " " ++ d ++ " publish"

def policy :=
  let ranks := priorityOrder.zipIdx.map fun (r,i) => s!"{i} constant {rankName r}"
  String.intercalate "\n" ranks ++ "\n" ++
  s!"{priorityOrder.length} constant #ranks\n{StableOrder.limit} constant max-digit\n{StableOrder.pivot} constant pivot\n" ++
  ": decide { width pos idx prior -- credit }\n  " ++
    Tape.credit stack "width" "pos" "idx" "prior" ++ " { cost }\n  " ++
    Tape.choose stack "width" "cost" "cost" "-1" ++ " ;\n" ++
  ": keep? { keyed seen -- flag } keyed if seen if " ++ toString (keep (some true)) ++
    " else " ++ toString (keep (some false)) ++ " then else " ++ toString (keep none) ++ " then ;\n" ++
  ": birth { live prior revision -- stamp } live if prior if " ++ stamp true true ++
    " else " ++ stamp true false ++ " then else prior if " ++ stamp false true ++
    " else " ++ stamp false false ++ " then then ;\n"

/-- Emit only numerical literals for user strings. Interning distinguishes
the empty key from the zero sentinel used for an absent key. -/
private def symbol (s : String) :=
  let bytes := s.toUTF8.data.toList
  String.join (bytes.map fun b => toString b ++ " ") ++ toString bytes.length ++ " intern"

private def chain (xs : List String) :=
  "0 " ++ String.join (xs.reverse.map fun x => x ++ " cons\n")

private def entry : Entry Nat → String
  | .owner d => symbol d.owner ++ " " ++ chain (d.captures.map symbol) ++ " owner"
  | .contribution (i,t,x) => String.intercalate " "
    [toString i, symbol t, rankName x.rank, (x.key.map symbol).getD "0", toString x.value, "input"]

private def batch : Batch Nat → String
  | .error _ => "-1 "
  | .ok edits => chain (edits.map fun (e : Splice (Entry Nat)) =>
    s!"{e.offset} {e.remove} " ++ chain (e.insert.map entry) ++ " splice")

def library (dir : System.FilePath) : IO Unit := do
  IO.FS.createDirAll dir
  IO.FS.writeFile (dir / "policy.fs") policy
  IO.FS.writeFile (dir / "commit.fs") (": commit { old batch -- snapshot }\n  " ++
    transaction backend "old" "batch" ++ " ;\n")

def generate (dir : System.FilePath) (cases : List (Nat × List Nat)) : IO Unit := do
  library dir
  let adaptive := cases.map fun (n,is) => toString n ++ " " ++ chain (is.map toString) ++ " adaptive-case\n"
  let ordered := Cases.log.map fun b => batch b ++ " save-batch\n"
  IO.FS.writeFile (dir / "cases.fs") (String.join adaptive ++ String.join ordered ++
    batch Cases.probe ++ " replay\n")

end Plankton.Forth
