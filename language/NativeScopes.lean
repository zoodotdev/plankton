import Rust
import Elm
import SharedOwnership

namespace Plankton.NativeScopes
open VersionScope SharedOwnership

/-- A token is pooled for leases and local to one view for observations.
A token held by another view cannot cross the pool's empty boundary. -/
def boundary (before after elsewhere : Bool) : Action :=
  match transition before after with
  | .start => joinAction (!elsewhere)
  | .stop => leaveAction (!elsewhere)
  | a => a

theorem boundaryCorrect (before after elsewhere : Bool) :
    (boundary before after elsewhere = .start ↔
      transition (before || elsewhere) (after || elsewhere) = .start) ∧
    (boundary before after elsewhere = .stop ↔
      transition (before || elsewhere) (after || elsewhere) = .stop) := by
  cases before <;> cases after <;> cases elsewhere <;> decide

/-- Both targets run these phases on each publication. The host interprets
the resulting ordered effects, including the cleanup for each subscription. -/
inductive Phase where
  | acquire | unsubscribe | release | subscribe | deliver
  deriving DecidableEq

def phases := [Phase.acquire, .unsubscribe, .release, .subscribe, .deliver]

private def bits := [false,true].flatMap fun a => [false,true].flatMap fun b =>
  [false,true].map fun c => (a,b,c)

private def decision (a b c : Bool) : Int :=
  match boundary a b c with
  | .start => 1
  | .stop => -1
  | _ => 0

def decisions := bits.map fun (a,b,c) => decision a b c

/-- Verify the three-bit index used in both emitted lookups. -/
theorem lookupCorrect (a b c : Bool) :
    decisions[4 * a.toNat + 2 * b.toNat + c.toNat]? = some (decision a b c) := by
  cases a <;> cases b <;> cases c <;> decide

/-- The same collection, traversal order and ownership key on both targets.
Only leases consult the other views. Each watcher belongs to its own view. -/
private def phaseArgs (phase : Phase) :=
  let entering := phase == .acquire || phase == .subscribe
  let pooled := phase == .acquire || phase == .release
  (if entering then "enter" else "leave", if pooled then "leases" else "watches", pooled)

private def rustPhase (phase : Phase) : String :=
  if phase == .deliver then "if let Some(v)=next {out.extend(v.frames.iter().cloned());}"
  else
    let (fn,field,pooled) := phaseArgs phase
    let peers := if pooled then "&others,None" else "&[],Some(view)"
    s!"{fn}(view,&old.{field},&new.{field},{peers},&mut self.stops,&mut out);"

private def rustLease (x : SharedOwner) :=
  "if let Some(v)=&values.p_" ++ x.name ++
  "{ leases.push(((\"" ++ x.name ++ "\",Rc::as_ptr(v) as usize),host::" ++ x.hook ++ "(v))); }"

private def rustWatch (p : Checked) (n : String) : Decl → String
  | .own _ _ _ (some w) .. =>
    let args := w.inputs.map fun input =>
      let method := match p.declarations.lookup input with
        | some (.single ..) => "resolve"
        | _ => "get"
      "registry." ++ method ++ "::<P" ++ input ++ ">()"
    "if let Some(v)=&values.p_" ++ n ++ "{watches.push(((\"" ++ n ++
      "\",Rc::as_ptr(v) as usize),host::subscription(\"" ++ n ++ "\")));frames.push(host::" ++
      w.hook ++ "(" ++ String.intercalate "," ("v" :: args) ++ "));}"
  | _ => ""

def rust (linked : Linked rustScoped) :=
  let p := linked.graph
  let table := String.intercalate "," (decisions.map toString)
  Rust.versionGraph p ++ "
use std::collections::BTreeMap;
type Key=(&'static str,usize);
type Hooks=Vec<(Key,host::Lease)>;
type Stops=BTreeMap<(Option<usize>,Key),host::Stop>;
#[derive(Default)]
struct HooksByKind {leases:Hooks,watches:Hooks}
pub struct Version {values:Values,hooks:HooksByKind,frames:Vec<String>}
impl Version {pub fn values(&self)->Values{self.values.clone()}}
pub async fn version(previous:Values,roots:impl FnOnce(Graph)->Vec<Extension>,
  replace:impl FnMut(&str,Vec<Extension>)->Vec<Extension>)->HookResult<Rc<Version>>{
 let live=Rc::new(RefCell::new(Values::default()));
 let graph=graph(Rc::new(previous),live.clone(),replace);
 let mut registry=Registry::new();
 registry.configure(roots(graph)).await?;
 let values=live.borrow().clone();
 let (mut leases,mut watches,mut frames)=(vec![],vec![],vec![]);
 " ++ String.join ((sharedOwners p.declarations).map rustLease) ++
 String.join (p.declarations.map fun (n,d) => rustWatch p n d) ++ "
 registry.dispose().await?;
 Ok(Rc::new(Version{values,hooks:HooksByKind{leases,watches},frames}))
}

fn has(xs:&Hooks,k:Key)->bool{xs.iter().any(|x|x.0==k)}
fn action(a:bool,b:bool,c:bool)->i8{
 [" ++ table ++ "][4*a as usize+2*b as usize+c as usize]
}
fn enter(view:usize,old:&Hooks,new:&Hooks,others:&[Key],local:Option<usize>,stops:&mut Stops,out:&mut Vec<String>){
 for (k,h) in new {
  if action(has(old,*k),true,others.contains(k))==1 {
      let (event,stop)=h.start(view);
      assert!(stops.insert((local,*k),stop).is_none());
      out.push(event);
  }
 }
}
fn leave(_view:usize,old:&Hooks,new:&Hooks,others:&[Key],local:Option<usize>,stops:&mut Stops,out:&mut Vec<String>){
 for (k,_) in old.iter().rev(){
  if action(true,has(new,*k),others.contains(k))== -1 {
      let stop=stops.remove(&(local,*k)).expect(\"active resource\");
      out.push(stop());
  }
 }
}
#[derive(Default)]
pub struct Session {views:BTreeMap<usize,Rc<Version>>,stops:Stops}
impl Drop for Session {fn drop(&mut self){self.close();}}
impl Session {
 pub fn publish(&mut self,view:usize,next:Option<&Rc<Version>>)->Vec<String>{
   if let (Some(a),Some(b))=(self.views.get(&view),next) {
      if Rc::ptr_eq(a,b){return vec![]}
   }
   let previous=self.views.remove(&view);
   let empty=HooksByKind::default();
   let old=previous.as_ref().map_or(&empty,|v|&v.hooks);
   let new=next.map_or(&empty,|v|&v.hooks);
   let others:Vec<Key>=self.views.values().flat_map(|v|v.hooks.leases.iter().map(|x|x.0)).collect();
   let mut out=vec![];
   " ++ String.join (phases.map rustPhase) ++ "
   if let Some(v)=next {self.views.insert(view,v.clone());}
   out
 }
 pub fn close(&mut self)->Vec<String>{
   let ids:Vec<_>=self.views.keys().copied().rev().collect();
   ids.into_iter().flat_map(|id|self.publish(id,None)).collect()
 }
}
"
private def elmPhase (phase : Phase) : String :=
  if phase == .deliver then "deliver new.frames"
  else
    let (fn,field,pooled) := phaseArgs phase
    let peers := if pooled then "others (always \"\")" else "[] String.fromInt"
    s!"{fn} view old.{field} new.{field} {peers}"

private def elmLease (x : SharedOwner) :=
  "hook \"" ++ x.name ++ "\" Host." ++ x.hook

private def elmWatch (n : String) : Decl → Option String
  | .own _ _ _ (some _) .. => some n
  | _ => none

private def array (xs : List String) := "[ " ++ String.intercalate ", " xs ++ " ]"

def elm (linked : Linked elmScoped) :=
  let p := linked.graph
  let watchers := p.declarations.filterMap fun (n,d) => elmWatch n d
  let table := array (decisions.map toString)
  let leases := array ((sharedOwners p.declarations).map elmLease)
  let tracked := array (watchers.map fun n => "hook \"" ++ n ++ "\" (always (Host.subscription \"" ++ n ++ "\"))")
  let frames := array (watchers.map fun n => "watch_" ++ n ++ " registry")
  (Elm.declarations p).replace "module Generated" "module Scoped" |>.replace "import Host" "import Dict\nimport Host" |>.append ("

type alias Key = ( String, Int )
type alias Hook = ( Key, Host.Lease )
type alias Hooks = { leases : List Hook, watches : List Hook, frames : List String }
type alias Version = { graph : Graph, revision : Int, hooks : Hooks }
type alias Session = { views : Dict.Dict Int Version, next : Int, stops : Dict.Dict ( String, Key ) Host.Stop }

empty = { views = Dict.empty, next = 1, stops = Dict.empty }

-- Thread the revision supply through all branches of a session. InstanceId
-- detects remounts, while a value update changes only its own token.
build previous changed registry session =
    let
        inherited name =
            previous |> Maybe.andThen (\\v ->
                if Just name == changed || Plankton.instance name v.graph /= Plankton.instance name registry then
                    Nothing
                else
                    v.hooks.leases ++ v.hooks.watches
                        |> List.filter (\\((n,_),_) -> n == name)
                        |> List.head |> Maybe.map (Tuple.first >> Tuple.second))
        hook name make =
            lookupState registry name |> Maybe.map (\\value ->
                ( (name, Maybe.withDefault session.next (inherited name)), make value ))
        hooks =
            { leases = List.filterMap identity " ++ leases ++ "
            , watches = List.filterMap identity " ++ tracked ++ "
            , frames = List.filterMap identity " ++ frames ++ "
            }
    in
    ( { graph = registry, hooks = hooks, revision = session.next }, { session | next = session.next + 1 } )

configure roots session =
    Plankton.configure roots Plankton.empty |> Result.map (\\g -> build Nothing Nothing g session)

replace name children base session =
    Plankton.instance name base.graph |> Result.fromMaybe \"Missing slot\"
        |> Result.andThen (\\id -> Plankton.replace id children base.graph |> Result.mapError (always \"Replacement failed\"))
        |> Result.map (\\g -> build (Just base) Nothing g session)

update name value base session =
    Plankton.instance name base.graph |> Result.fromMaybe \"Missing owner\"
        |> Result.andThen (\\id -> Plankton.update id (always value) base.graph |> Result.mapError (always \"Update failed\"))
        |> Result.map (\\g -> build (Just base) (Just name) g session)

action a b c =
    let
        bit flag = if flag then 1 else 0
    in
    " ++ table ++ " |> List.drop (4 * bit a + 2 * bit b + bit c) |> List.head |> Maybe.withDefault 0

has key hooks = List.any (\\(k,_) -> k == key) hooks

enter view old new others scope initial =
    let
        step (key, acquire) (stops, events) =
            if action (has key old) True (List.member key others) == 1 then
                let
                    (event, stop) = acquire view
                in
                (Dict.insert (scope view,key) stop stops, event :: events)
            else
                (stops, events)
    in
    List.foldl step initial new

leave view old new others scope initial =
    let
        step (key, _) (stops, events) =
            if action True (has key new) (List.member key others) == -1 then
                case Dict.get (scope view,key) stops of
                    Just stop ->
                        (Dict.remove (scope view,key) stops, stop () :: events)

                    Nothing ->
                        (stops, \"missing cleanup\" :: events)
            else
                (stops, events)
    in
    List.foldr step initial old

deliver frames (stops,events) = (stops, List.reverse frames ++ events)

publish view next session =
    let
        previous = Dict.get view session.views
        remaining = Dict.remove view session.views
        others = Dict.values remaining |> List.concatMap (\\v -> List.map Tuple.first v.hooks.leases)
        hooks v = Maybe.map .hooks v |> Maybe.withDefault { leases = [], watches = [], frames = [] }
        old = hooks previous
        new = hooks next
        views = Maybe.map (\\v -> Dict.insert view v remaining) next |> Maybe.withDefault remaining
    in
    if Maybe.map .revision previous == Maybe.map .revision next then
        (session, [])
    else
        let
            (stops,events) =
                (session.stops, [])
                |> " ++ String.intercalate "\n                |> " (phases.map elmPhase) ++ "
        in
        ( {session | views = views, stops = stops}, List.reverse events )

close session =
    Dict.keys session.views |> List.foldr
        (\\view (state,events) ->
            let
                (next,more) = publish view Nothing state
            in
            (next,events ++ more))
        (session,[])
")

end Plankton.NativeScopes
