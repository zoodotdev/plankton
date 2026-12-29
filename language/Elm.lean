import Link
import Laws

namespace Plankton.Elm

private def list (xs : List String) := "[ " ++ String.intercalate ", " xs ++ " ]"
private def ref (n : String) := "p_" ++ n
private def tag (n : String) := "C" ++ n
private def lit (s : String) := (Lean.Json.str s).compress

private def rank (r : Rank) := toString (Laws.priorityOrder.idxOf r)

private def variant (n : String) : Decl → Option String
  | .fold i .. => some s!"{tag n} Int (Maybe String) (Lookup -> Read -> Maybe Host.{i})"
  | .single .. => some s!"{tag n} String"
  | _ => none

private def items (p : Checked) (n : String) (owned : Bool) (xs : List Item) :=
  "List.concat " ++ list (xs.map fun
    | .use name => match p.declarations.lookup name with
      | some (.group ..) => ref name
      | _ => s!"[ Mount {ref name} ]"
    | .offer name => s!"[ Binding ({tag name} {lit n}) ]"
    | .send f src r key =>
      let k := key.elim "Nothing" fun s => s!"(Just {lit s})"
      let source := if owned then
          s!"\\lookup read -> lookup {lit n} |> Maybe.andThen (\\v -> Host.{src} v read)"
        else s!"\\_ read -> Host.{src} read"
      s!"[ Binding ({tag f} {rank r} {k} ({source})) ]")

private def emitFactory (n : String) (deps : List String) (make children : String) :=
  let args := String.join (deps.map fun dep => " |> Runtime.supply deps " ++ lit dep)
  let binder := if deps.isEmpty then "_" else "deps"
  ref n ++ " : Factory Host.State Contribution\n" ++ ref n ++ " =\n    Factory\n" ++
  "        { key = " ++ lit n ++ "\n        , dependencies = " ++ list (deps.map ref) ++
  "\n        , create = \\" ++ binder ++ " ->\n            Ok Host." ++ make ++ args ++
  "\n                |> Result.map (\\state -> { state = state, children = " ++ children ++ " })\n        }"

def reduction (input : String) (r : Reduction) : String × String :=
  let steps := r.steps.map fun
    | .reverse => "List.reverse"
    | .dropFirst => "List.drop 1"
  let (output, finish) := match r.result with
    | .items => ("List " ++ input, "identity")
    | .length => ("Int", "List.length")
    | .nonempty => ("Bool", "List.isEmpty >> not")
    | .head => ("Maybe " ++ input, "List.head")
  (output, String.intercalate " >> " (steps ++ [finish]))

private def emit (p : Checked) (fallback n : String) (d : Decl) : String :=
  let project := ref n ++ " registry =\n    Plankton.collect\n" ++
    "        (\\read contribution ->\n            case contribution of\n                " ++ tag n
  match d with
  | .fold i c =>
    let (output, combine) := match c with
      | .host o fn => ("Host." ++ o, "Host." ++ fn)
      | .portable r => reduction ("Host." ++ i) r
    ref n ++ " : Graph -> " ++ output ++ "\n" ++ project ++
    " priority key source ->\n                    Just ( priority, key, \\() -> source (lookupState registry) read )" ++
    fallback ++ "\n        )\n        (Runtime.effective >> " ++ combine ++ ") registry"
  | .single .. =>
    ref n ++ " : Graph -> Runtime.Resolution InstanceId\n" ++ project.replace "\\read " "\\_ " ++
    " name ->\n                    Plankton.instance name registry" ++ fallback ++
    "\n        )\n        Runtime.resolve registry"
  | .group xs => ref n ++ " : List (Extension Host.State Contribution)\n" ++
    ref n ++ " =\n    " ++ items p n false xs
  | .region xs => emitFactory n [] "Slot" (items p n false xs)
  | .own _ make deps watch xs _ =>
    let render := watch.elim "" fun ⟨h, obs, _⟩ =>
      let args := String.join (obs.map fun name => s!" ({ref name} registry)")
      s!"\n\nwatch_{n} registry =\n    lookupState registry {lit n}" ++
        s!"\n        |> Maybe.map (\\v -> Host.{h} v{args})"
    emitFactory n deps make (items p n true xs) ++ render

def declarations (p : Checked) : String :=
  let variants := p.declarations.filterMap fun (n,d) => variant n d
  let fallback := if variants.length > 1 then "\n\n                _ ->\n                    Nothing" else ""
  "module Generated exposing (..)\n\nimport Host\nimport Plankton exposing (Extension(..), Factory(..), InstanceId)\nimport Runtime\n\n" ++
  "type alias Graph = Plankton.Registry Host.State Contribution\n" ++
  "type alias Lookup = String -> Maybe Host.State\ntype alias Read = InstanceId -> Maybe Host.State\n\n" ++
  "type Contribution\n    = " ++ String.intercalate "\n    | " (if variants.isEmpty then ["Empty"] else variants) ++
  "\n\nlookupState registry name =\n    Plankton.instance name registry |> Maybe.andThen (\\id -> Plankton.get id registry)\n\n" ++
  String.intercalate "\n\n" (p.declarations.map fun (n,d) => emit p fallback n d) ++ "\n"

def generate (linked : Linked elmBackend) := declarations linked.graph

end Plankton.Elm
