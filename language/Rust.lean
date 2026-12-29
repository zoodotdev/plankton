import Link

namespace Plankton.Rust

private def comma := String.intercalate ", "
private def varName (s : String) := "p_" ++ s
private def token (s : String) := "P" ++ s
private def literal (s : String) : String :=
  "\"" ++ String.join (s.toList.map fun c =>
    if c == '"' || c == '\\' then "\\" ++ String.singleton c
    else if c.toNat < 32 then
      "\\u{" ++ String.ofList (Nat.toDigits 16 c.toNat) ++ "}"
    else String.singleton c) ++ "\""

def rank : Rank → String
  | .highest => "Highest"
  | .high => "High"
  | .normal => "Default"
  | .low => "Low"
  | .lowest => "Lowest"

private def items (xs : List Item) (owned := false) (versioned := false) : String := Id.run do
  let entries := xs.map fun
    | .use n => varName n ++ ".clone().into()"
    | .offer n => s!"Binding::provide::<{token n}>(value.clone()).into()"
    | .send f src r key =>
      let k := key.elim "None" fun s => s!"Some({literal s}.into())"
      let args := if owned then (if versioned then "value.clone(), live.clone(), " else "value.clone(), ") else ""
      s!"host::{src}::<{token f}>({args}BindingOptions " ++
        "{ key: " ++ k ++ ", precedence: Precedence::" ++ rank r ++ " }).into()"
  return "vec![" ++ comma entries ++ "]"

/-- Consume the owned inputs directly. Reversing or dropping inputs
does not require a Clone bound on the payload. -/
def reduction (input : String) (r : Reduction) : String × String :=
  let iter := r.steps.foldl (fun xs step => xs ++ match step with
    | .reverse => ".rev()"
    | .dropFirst => ".skip(1)") "xs.into_iter()"
  match r.result with
  | .items => (s!"Vec<{input}>", if r.steps.isEmpty then "xs" else iter ++ ".collect()")
  | .length => ("usize", iter ++ ".count()")
  | .nonempty => ("bool", iter ++ ".next().is_some()")
  | .head => (s!"Option<{input}>", iter ++ ".next()")

private def marker (n : String) : Decl → String
  | .fold i c =>
    let (output, body) := match c with
      | .host o fn => ("host::" ++ o, "host::" ++ fn ++ "(xs)")
      | .portable r => reduction ("host::" ++ i) r
    s!"pub struct {token n}; impl Facet for {token n} " ++
    "{ type Input = host::" ++ i ++ "; type Output = " ++ output ++
    "; fn combine(xs: Vec<Self::Input>) -> Self::Output { " ++ body ++ " } }"
  | .single t => s!"pub struct {token n}; impl Service for {token n} " ++
    "{ type Capability = host::" ++ t ++ "; }"
  | _ => ""

private def field (n : String) (d : Decl) : Option (String × String) := do
  let ty ← match d with
    | .own t .. => some s!"Factory<Rc<host::{t}>>"
    | .region .. => some "Factory<()>"
    | .group .. => some "Vec<Extension>"
    | _ => none
  return (varName n, ty)

private def zipped (xs : List String) (empty : String) (join : String → String → String) :=
  match xs with
  | [] => empty
  | a :: rest => rest.foldl join a

private def build (p : Checked) (n : String) (d : Decl) (versioned := false) : String := Id.run do
  let lhs := "let " ++ varName n ++ " = "
  match d with
  | .group xs => return lhs ++ items xs ++ ";"
  | .region xs =>
    let children := if versioned then s!"replace({literal n}, {items xs})" else items xs
    return lhs ++ "slot(" ++ children ++ ");"
  | .own t m deps watch xs _ =>
    let inputs := deps.map fun dep => s!"{varName dep}.dependency({literal dep})"
    let names := (List.range deps.length).map fun i => s!"d{i}"
    let ds := zipped inputs "Dependencies::none()" fun a b => s!"{a}.zip({b})"
    let pat := zipped names "()" fun a b => s!"({a}, {b})"
    let args := comma (names.map (· ++ ".as_ref().clone()"))
    let captures := (xs.filterMap fun | .use x => some (varName x) | _ => none).eraseDups
    let copies := String.join (captures.map fun v => s!"let {v} = {v}.clone();")
    if versioned then
      let key := varName n
      let handles := comma (deps.map fun dep => match p.declarations.lookup dep with
        | some (.region ..) => "|_: &Values| ()"
        | _ => s!"|values: &Values| values.{varName dep}.as_ref().expect(\"mounted dependency\").clone()")
      return lhs ++ "{ " ++ copies ++ "let old=old.clone(); let live=live.clone();" ++
        s!"Factory::new({ds}, move |_, _| " ++
        "{ let value=match &old." ++ key ++ "{Some(v)=>v.clone(),None=>host::" ++ m ++
        "(" ++ handles ++ ")?}; live.borrow_mut()." ++ key ++ "=Some(value.clone());" ++
        "Ok(Instance::new(value.clone()).with_children(" ++ items xs true true ++ ")) }) };"
    let start := watch.elim "" fun ⟨h, obs, _⟩ =>
      let signals := obs.map fun name =>
        let method := match p.declarations.lookup name with
          | some (.single ..) => "observe_service"
          | _ => "observe"
        s!"scope.{method}::<{token name}>()"
      ".on_start_with_cleanup(move || host::" ++ h ++ "(" ++ comma ("value" :: signals) ++ "))"
    let sc := if watch.isSome then "scope" else "_scope"
    return lhs ++ "{ " ++ copies ++ s!"Factory::new({ds}, move |{pat}, {sc}| " ++
      "{ " ++ s!"let value: Rc<host::{t}> = host::{m}({args})?;" ++
      "Ok(Instance::new(value.clone()).with_children(" ++ items xs true ++ ")" ++ start ++ ") }) };"
  | _ => return ""

def generate (linked : Linked rustBackend) : String :=
  let p := linked.graph
  let fields := p.declarations.filterMap fun (n,d) => field n d
  "use plankton_rust::*; use std::rc::Rc; use super::host;\n" ++
  String.intercalate "\n" (p.declarations.map fun (n,d) => marker n d) ++
  "\npub struct Graph { " ++ comma (fields.map fun (n,t) => s!"pub {n}: {t}") ++
  " } pub fn graph() -> Graph {\n" ++
  String.intercalate "\n" (p.declarations.map fun (n,d) => build p n d) ++
  "Graph { " ++ comma (fields.map Prod.fst) ++ " } }\n"

/-- Immutable versions reuse typed values. Dependencies are stable owner
accessors resolved against the version at read time, as in the Elm backend. -/
def versionGraph (p : Checked) :=
  let fields := p.declarations.filterMap fun (n,d) => field n d
  let owners := p.declarations.filterMap fun
    | (n, .own t ..) => some s!"pub {varName n}:Option<Rc<host::{t}>>"
    | _ => none
  "use plankton_rust::*; use std::{rc::Rc,cell::RefCell}; use super::host;\n" ++
  String.intercalate "\n" (p.declarations.map fun (n,d) => marker n d) ++
  "#[derive(Clone,Default)] pub struct Values {" ++ comma owners ++ "}" ++
  "pub struct Graph {" ++ comma (fields.map fun (n,t) => s!"pub {n}: {t}") ++
  "} fn graph(old:Rc<Values>,live:Rc<RefCell<Values>>,mut replace:impl FnMut(&str,Vec<Extension>)->Vec<Extension>)->Graph{" ++
  String.intercalate "\n" (p.declarations.map fun (n,d) => build p n d true) ++
  "Graph {" ++ comma (fields.map Prod.fst) ++ "}}\n"

end Plankton.Rust
