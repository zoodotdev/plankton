import Lean.Data.Json
import OrderedCode

namespace Plankton.Ordered.Cases
open Change

private def row (id v : Nat) (token := "a") (rank := Rank.normal) (key : Option String := none) :
    Entry Nat := .contribution (id,token,⟨rank,key,v⟩)
private def root (k : String) (cs : List String) : Entry Nat := .owner ⟨k,cs⟩

/-- Offset 2 in the second splice refers to the shifted original row.
The first draft has a duplicate handle which the second splice removes. -/
private def examples : List (Batch Nat) :=
  [.ok [], .error "host",
   .ok [⟨99,9,[root "x" ["z","z"],row 1 10 "a" .low (some "k"),
     row 2 20 "b" .normal (some "k"),row 3 30 "a" .highest (some "k"),
     row 4 40 "a" .lowest,row 5 50 "a" .high,row 6 60 "a" .high]⟩],
   .ok [⟨0,0,[row 1 11 "a" .normal (some "k")]⟩,⟨2,1,[]⟩],
   .ok [⟨1,1,[root "y" []]⟩,⟨2,0,[row 1 200]⟩],
   .error "discard", .ok [⟨3,1,[]⟩],
   .ok [⟨1,1,[root "y" ["z","x"]]⟩],
   .ok [⟨1,1,[]⟩,⟨90,0,[root "x" ["z"]]⟩],
   .ok [⟨1,1,[row 2 22 "a" .normal (some "")]⟩],
   .ok [⟨0,999,[]⟩], .ok [⟨0,0,[root "x" []]⟩], .ok [],
   .ok [⟨0,99,(List.range 96).map fun i => row i i⟩],
   .ok [⟨95,1,[row 95 201]⟩], .ok [⟨0,1,[row 0 202]⟩],
   .ok [⟨95,1,[row 0 203]⟩], .ok [⟨95,1,[row 95 204]⟩],
   .ok [⟨42,1,[row 42 205 "b"]⟩], .ok [⟨0,999,[]⟩]]

-- Cover saturating offsets and deletions on both sides of an owner.
-- The middle insertion is removed before commit. It still dirties b.
private def boundaries : List (Batch Nat) :=
  [0,1,2,3,4,99].flatMap fun offset => [0,1,2,99].flatMap fun remove =>
  [ .ok [⟨0,999,[row 0 10,root "x" ["y"],row 1 11,root "z" ["y"]]⟩],
    .ok [⟨offset,remove,[row 7 20 "b"]⟩,⟨min 4 offset,1,[row 8 30]⟩],
    .ok [⟨0,0,[row 8 99]⟩] ]

-- Alternate deletion and insertion in all three persistent dictionaries.
-- Repeated demands retain z until the final capture is gone.
private def points : List (Batch Nat) :=
  let initial := (List.range 64).map fun i => row i i "a" .normal (some (toString (i%4)))
  [.ok [⟨0,999,initial⟩]] ++ (List.range 128).map fun j =>
    let i := (j * 37) % 64
    let x := if j < 64 then root (if i%2 == 0 then "x" else "y") ["z","z"]
      else row (i+100) j (if i%3 == 0 then "a" else "b")
    .ok [⟨i,1,[x]⟩]

-- Narrow the same interior gap beyond one digit, then cross its
-- boundaries. A count of three can return to one before validation.
private def growth : List (Batch Nat) :=
  [.ok [⟨0,999,[row 0 0, root "x" ["y"], row 1 1]⟩]] ++
  ((List.range 64).map fun j => .ok [⟨1,0,[row (j+10) (j+10)]⟩]) ++
  [.ok [⟨0,0,[row 0 2,row 0 3]⟩,⟨1,2,[]⟩],
   .ok [⟨0,0,[row 0 4,row 0 5]⟩,⟨1,1,[]⟩],
   .ok [⟨2,62,[root "z" ["y"],row 300 4]⟩,⟨1,0,[row 301 5]⟩],
   .ok [⟨0,1,[]⟩,⟨999,0,[row 0 9]⟩]]

def log := examples ++ boundaries ++ points ++ growth

-- The first generated batch is a probe for forking each retained cache.
private def probe : Batch Nat := .ok [⟨1,1,[row 0 900 "b"]⟩]

private def csv (ns : List Nat) := String.intercalate "," (ns.map toString)

private def advanceCase (s : Incremental.Cache Nat) (xs : List (StableOrder.Row (Entry Nat)))
    (b : Batch Nat) :=
  let (v,w) := transaction (model Nat) s b
  let ys := (StableOrder.execute (s,xs) b).2
  (v,w,ys)

def expected : List String := Id.run do
  let mut s := Incremental.init (α := Nat)
  let mut xs := []
  let mut versions := []
  for b in log do
    let (next,w,ys) := advanceCase s xs b
    s := next
    xs := ys
    versions := (s,w,xs) :: versions
  let frames := versions.reverse.flatMap fun (v,w,keys) => [(v,w,keys), advanceCase v keys probe]
  return frames.map fun (v,w,keys) =>
    String.intercalate "|" [toString v.revision, String.intercalate "," w.facets,
      String.intercalate "," w.owners, csv (v.read "a"), csv (v.read "b"),
      csv (["x","y","z"].map fun k => (v.birth k).getD 0),
      csv ((rows v.tape.entries).map Prod.fst), String.intercalate "/" (keys.map (csv ∘ Prod.fst))]

private def arr (t : Target) (xs : List String) :=
  (if t == .rust then "vec!" else "") ++ "[" ++ String.intercalate "," xs ++ "]"

private def str (t : Target) (k : String) :=
  reprStr k ++ if t == .rust then ".into()" else ""

private def entry (t : Target) : Entry Nat → String
  | .owner d =>
    let k := str t d.owner
    let cs := arr t (d.captures.map (str t))
    match t with
    | .ts => "{owner:" ++ k ++ ",captures:" ++ cs ++ "}"
    | .rust => "Entry::Owner(" ++ k ++ "," ++ cs ++ ")"
    | .elm => "Owner " ++ k ++ " " ++ cs
  | .contribution (i,token,x) =>
    let id := toString i
    let v := toString x.value
    let k := str t token
    let r := rankName x.rank
    match t with
    | .ts => "{handle:" ++ id ++ ",token:" ++ k ++ ",rank:" ++ reprStr r ++
        (x.key.map (fun key => ",key:" ++ str t key)).getD "" ++ ",value:" ++ v ++ "}"
    | .rust => "Entry::Input{handle:" ++ id ++ ",token:" ++ k ++ ",rank:Rank::" ++ r ++
        ",key:" ++ (x.key.map (fun key => "Some(" ++ str t key ++ ")")).getD "None" ++ ",value:" ++ v ++ "}"
    | .elm => "Input " ++ id ++ " " ++ k ++ " " ++ r ++ " " ++
        (x.key.map (fun key => "(Just " ++ str t key ++ ")")).getD "Nothing" ++ " " ++ v

private def editCase (t : Target) (e : Splice (Entry Nat)) :=
  let sep := if t == .elm then " = " else ":"
  (if t == .rust then "Splice" else "") ++ "{offset" ++ sep ++ toString e.offset ++
    ",remove" ++ sep ++ toString e.remove ++ ",insert" ++ sep ++ arr t (e.insert.map (entry t)) ++ "}"

def casesFor (t : Target) := arr t ((probe :: log).map fun b => match b with
  | .error _ => match t with
    | .rust => "Err(\"host\")"
    | .elm => "Nothing"
    | .ts => "null"
  | .ok es =>
    let xs := arr t (es.map (editCase t))
    match t with
    | .rust => "Ok(" ++ xs ++ ")"
    | .elm => "Just " ++ xs
    | .ts => xs)

-- A new interpreter can consume the corpus before it has a native emitter.
open Lean (Json toJson)

private def jsonEntry : Entry Nat → Json
  | .owner d => Json.mkObj [("owner", toJson d.owner), ("captures", toJson d.captures)]
  | .contribution (i, token, x) =>
    Json.mkObj [("handle", toJson i), ("token", toJson token), ("rank", toJson (rankName x.rank)),
      ("key", toJson x.key), ("value", toJson x.value)]

def json : Json := toJson ((probe :: log).map fun b => match b with
  | .error _ => Json.null
  | .ok edits => toJson (edits.map fun (e : Splice (Entry Nat)) => Json.mkObj [
      ("offset", toJson e.offset), ("remove", toJson e.remove),
      ("insert", toJson (e.insert.map jsonEntry))]))

end Plankton.Ordered.Cases
