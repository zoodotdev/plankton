import StableOrder
import Platforms

namespace Plankton.Ordered
open Laws

private def call (t : Target) (f : String) (args : List String) :=
  if t == .elm then "(" ++ String.intercalate " " (f :: args) ++ ")"
  else f ++ "(" ++ String.intercalate ", " args ++ ")"

private abbrev backend (t : Target) : Runtime where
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
  submit b no bump yes := match t with
    | .ts => "if (" ++ b ++ " === null || !valid(" ++ b ++ ")) return " ++ no () ++
      "\nif (!" ++ b ++ ".length) return " ++ bump () ++ "\n" ++ yes b
    | .rust => "match " ++ b ++ " { Err(_) => " ++ no () ++ ", Ok([]) => " ++ bump () ++
      ", Ok(edits) => " ++ yes "edits" ++ " }"
    | .elm => "case Maybe.andThen valid " ++ b ++ " of\n        Nothing -> " ++ no () ++
      "\n        Just [] -> " ++ bump () ++ "\n        Just edits ->\n            " ++ yes "edits"
  bump s := match t with
    | .ts => "[{..." ++ s ++ ",revision:" ++ s ++ ".revision+1},{facets:[],owners:[]}]"
    | .rust => "(Cache{revision:" ++ s ++ ".revision+1,.." ++ s ++ ".clone()},Work::default())"
    | .elm => "( { " ++ s ++ " | revision = " ++ s ++ ".revision + 1 }, Work [] [] )"
  start s := call t "begin" [s]
  step d e := call t "apply" [d,e]
  fold es f start := match t with
    | .ts => es ++ ".reduce((d,e) => " ++ f "d" "e" ++ "," ++ start ++ ")"
    | .rust => es ++ ".iter().fold(" ++ start ++ ",|d,e| " ++ f "d" "e" ++ ")"
    | .elm => "(List.foldl (\\e d -> " ++ f "d" "e" ++ ") " ++ start ++ " " ++ es ++ ")"
  validate draft no yes :=
    match t with
    | .ts => "const draft = check(" ++ draft ++ ")\nif (!draft) return " ++ no () ++
      "\nconst [xs, work] = draft\nreturn " ++ yes "xs" "work"
    | .rust => "match check(" ++ draft ++ ") { None => " ++ no () ++
      ", Some((ref xs, ref work)) => " ++ yes "xs" "work" ++ " }"
    | .elm => "case check " ++ draft ++ " of\n                Nothing -> " ++ no () ++
      "\n                Just ( xs, work ) -> " ++ yes "xs" "work"
  facets s xs w := call t (if t == .rust then "refresh_facets" else "refreshFacets") [s,xs,w]
  births s xs w := call t (if t == .rust then "refresh_births" else "refreshBirths") [s,xs,w]
  publish s _ xs w f b := call t "publish" [s,xs,w,f,b]
  reject s := call t "reject" [s]

def rankName : Rank → String
  | .highest => "Highest" | .high => "High" | .normal => "Normal"
  | .low => "Low" | .lowest => "Lowest"

private def bool (t : Target) (v : Bool) :=
  if t == .elm then (if v then "True" else "False") else toString v

private def stamp (t : Target) (live present : Bool) : String :=
  match birth live present with
  | .retain => "prior"
  | .erase => match t with
    | .ts => "undefined"
    | .rust => "None"
    | .elm => "Nothing"
  | .create => match t with
    | .ts => "revision + 1"
    | .rust => "Some(revision + 1)"
    | .elm => "Just (revision + 1)"

/-- Lower one projection to the matching persistent dictionary operation.
The replacement program always retracts the displaced row first. -/
private def projection (t : Target) (p : IndexIR.Projection) : String :=
  let name := match p with
    | .handle => "handle"
    | .bucket => "bucket"
    | .membership => "membership"
  match t with
  | .ts => match p with
    | .handle => "handle(idx,x.handle,add)"
    | .bucket => "bucket(idx,i,x.token,x,add)"
    | .membership => "membership(idx,x.captures,x.owner,add)"
  | .rust => match p with
    | .handle => "handle(idx,*id,add);"
    | .bucket => "bucket(idx,i,token,x,add);"
    | .membership => "membership(idx,cs,owner,add);"
  | .elm => " |> " ++ name ++ (match p with
    | .handle => " id add"
    | .bucket => " i token x add"
    | .membership => " cs owner add")

private def indexSource (t : Target) : String :=
  let project := fun ps => String.join (List.map (fun p => projection t p ++ if t == .ts then ";" else "") ps)
  let inputs := project (IndexIR.input false)
  let stable := project (IndexIR.input true)
  let owners := project IndexIR.demand
  let delta := String.join (IndexIR.replace.map fun op =>
    let (row,add) := match op with
      | .erase => ("before",false)
      | .insert => ("after",true)
    match t with
    | .ts => "indexRow(idx,i," ++ row ++ "," ++ bool t add ++ ",same);"
    | .rust => "index_row(idx,i," ++ row ++ "," ++ bool t add ++ ",same);"
    | .elm => " |> indexRow i " ++ row ++ " " ++ bool t add ++ " same")
  match t with
  | .ts => "
function indexRow<T>(idx:Index<T>,i:string,x:Entry<T>,add:boolean,same=false) {
  if ('owner' in x) {" ++ owners ++ "} else if(same) {" ++ stable ++ "} else {" ++ inputs ++ "}
}
function delta<T>(idx:Index<T>,i:string,before:Entry<T>,after:Entry<T>) {
  const same='handle' in before && 'handle' in after && before.handle===after.handle
  " ++ delta ++ "
}
"
  | .rust => "
fn index_row<T:Clone>(idx:&mut Index<T>,i:&Key,x:&Entry<T>,add:bool,same:bool) {
    match x {
        Entry::Input{handle:id,token,..}=>{if same {" ++ stable ++ "} else {" ++ inputs ++ "}}
        Entry::Owner(owner,cs)=>{" ++ owners ++ "}
    }
}
fn delta<T:Clone>(idx:&mut Index<T>,i:&Key,before:&Entry<T>,after:&Entry<T>){
    let same=matches!((before,after),(Entry::Input{handle:a,..},Entry::Input{handle:b,..}) if a==b);
    " ++ delta ++ "
}
"
  | .elm => "
indexRow i x add same idx =
    case x of
        Input id token _ _ _ -> if same then idx" ++ stable ++ " else idx" ++ inputs ++ "
        Owner owner cs -> idx" ++ owners ++ "

delta i before after idx =
    let
        same =
            case ( before, after ) of
                ( Input a _ _ _ _, Input b _ _ _ _ ) -> a == b
                _ -> False
    in
    idx" ++ delta ++ "
"

/-- Native storage supplies the containers. The fold stages edits
against the evolving rank tree. Only its final handle counts are checked. -/
def source (t : Target) : String :=
  let bound := toString StableOrder.limit
  let pivot := toString StableOrder.pivot
  let body := transaction (backend t) "old" (if t == .ts then "edits" else "batch")
  let ranks := String.intercalate ", " (priorityOrder.map fun r => match t with
    | .ts => "\"" ++ rankName r ++ "\""
    | .rust => "Rank::" ++ rankName r
    | .elm => rankName r)
  let stampFor := stamp t
  let absent := bool t (keep none)
  let fresh := bool t (keep (some false))
  let seen := bool t (keep (some true))
  indexSource t ++ match t with
  | .ts => "
function birth(live:boolean, prior:number|undefined, revision:number) {
  return live ? (prior === undefined ? " ++ stampFor true false ++ " : " ++ stampFor true true ++ ")
    : (prior === undefined ? " ++ stampFor false false ++ " : " ++ stampFor false true ++ ")
}
const ranks = [" ++ ranks ++ "] as const
export type Rank = typeof ranks[number]
function keep(hit:boolean | undefined) {
  return hit === undefined ? " ++ absent ++ " : hit ? " ++ seen ++ " : " ++ fresh ++ "
}
const limit = " ++ bound ++ "
const pivot = " ++ pivot ++ "
export function execute<T>(old:Cache<T>, edits:readonly Splice<T>[] | null):Result<T> {
" ++ body ++ "
}
"
  | .rust => "
fn birth(live:bool,prior:Option<usize>,revision:usize)->Option<usize>{
    match (live,prior.is_some()) {
        (true,true) => " ++ stampFor true true ++ ", (true,false) => " ++ stampFor true false ++ ",
        (false,true) => " ++ stampFor false true ++ ", (false,false) => " ++ stampFor false false ++ "
    }
}
const RANKS: &[Rank] = &[" ++ ranks ++ "];
fn keep(hit: Option<bool>) -> bool {
  match hit { None => " ++ absent ++ ", Some(true) => " ++ seen ++ ", Some(false) => " ++ fresh ++ " }
}
const LIMIT:u16 = " ++ bound ++ ";
const PIVOT:u16 = " ++ pivot ++ ";
pub fn execute<T:Clone>(old:&Cache<T>,batch:Result<&[Splice<T>],&str>)->(Cache<T>,Work){
" ++ body ++ "
}
"
  | .elm => "
birth live prior revision =
    case ( live, prior ) of
        ( True, Just _ ) -> " ++ stampFor true true ++ "
        ( True, Nothing ) -> " ++ stampFor true false ++ "
        ( False, Just _ ) -> " ++ stampFor false true ++ "
        ( False, Nothing ) -> " ++ stampFor false false ++ "

ranks = [" ++ ranks ++ "]

keep hit =
    case hit of
        Nothing -> " ++ absent ++ "
        Just True -> " ++ seen ++ "
        Just False -> " ++ fresh ++ "

limit = " ++ bound ++ "
pivot = " ++ pivot ++ "

execute : Cache a -> Maybe (List (Splice a)) -> ( Cache a, Work )
execute old batch =
    " ++ body ++ "
"

end Plankton.Ordered
