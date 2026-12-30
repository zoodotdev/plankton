import Lifecycle
import ResourceOrder
import PersistentCleanup
import Rust

open Plankton.Machine
open Plankton Plankton.Laws Plankton.Lifecycle Plankton.Planning

private def lines := String.intercalate "\n"

private def rustResolution (n : Nat) :=
  match (cardinality Nat).resolve (List.range n) with
  | .missing => "Self::Missing"
  | .ready i => s!"Self::Ready(ServiceHandle::new(providers.swap_remove({i}).1))"
  | .conflict .. => "Self::Conflict(providers.into_iter().map(|(origin, _)| origin).collect())"

private def rustPolicy :=
  "#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord)]
  pub enum Precedence {" ++ lines (priorityOrder.map fun r =>
    (if r == .normal then "#[default] " else "") ++ Rust.rank r ++ ",") ++ "}
  fn accept_key(seen: &mut HashSet<String>, key: Option<&String>) -> bool {
    match key {
      None => " ++ toString (keep none) ++ ",
      Some(k) if seen.insert(k.clone()) => " ++ toString (keep (some false)) ++ ",
      Some(_) => " ++ toString (keep (some true)) ++ ",
    }
  }
  impl<T: ?Sized> Resolution<T> {
    pub(crate) fn from_providers(mut providers: Vec<(Origin, Rc<T>)>) -> Self {
      match providers.len() {
        0 => " ++ rustResolution 0 ++ ",
        1 => " ++ rustResolution 1 ++ ",
        _ => " ++ rustResolution 2 ++ ",
      }
    }
  }"

/-- The two native visitors share the planner's guard tree. Rust counts a
repeated active factory key as a cycle even for distinct definitions. Elm
has one definition per key, so its shadow guard specializes away. -/
private def visitor (rust : Bool) (expand : String) : Rule → String
  | .stop .skip => if rust then "Ok(())" else "Ok draft"
  | .stop .cycle => if rust then "Err(back_edge.expect(\"active key has a cycle path\"))" else "Err (Cycle requested.key)"
  | .stop .expand => expand
  | .guard t yes no =>
    let a := visitor rust expand yes
    let b := visitor rust expand no
    if rust then
      let test := match t with
        | .shadowed => "back_edge.is_none() && !Rc::ptr_eq(&winner.0, &item.0)"
        | .active => "back_edge.is_some()"
        | .completed => "self.complete.contains(&key)"
      "if " ++ test ++ " {" ++ a ++ "} else {" ++ b ++ "}"
    else
      match t with
      | .shadowed => b
      | _ =>
        let test := match t with
          | .active => "Set.member requested.key ancestors"
          | _ => "Dict.member requested.key draft.mounted"
        "if " ++ test ++ " then\n                " ++ a ++ "\n\n            else" ++ (if b.startsWith "\n" then b else " " ++ b)

private def rustVisit :=
  "impl Plan {
    fn factory(&mut self, item: &FactoryItem, path: ItemPath, selected: &mut HashMap<FactoryKey, FactoryItem>) -> Result<(), RegistryError> {
      let key = item.key();
      let back_edge = cycle(&self.active, &key, &path);
      let winner = selected.entry(key.clone()).or_insert_with(|| item.clone());
      " ++ visitor true "
        self.active.push((key.clone(), path.clone()));
        for edge in &item.0.edges {
          if self.complete.contains(&edge.item.key()) { continue; }
          self.factory(&edge.item, path.at(PathStep::Dependency(edge.name.clone())), selected)?;
        }
        self.active.pop();
        self.complete.insert(key);
        self.entries.push(PlannedItem {path, item: Planned::Factory(item.clone())});
        Ok(())" visitRule ++ "
    }
  }"

private def rustOwner : Lifecycle.Acquisition → String
  | .create => "Ok(None)"
  | .reuse => "Ok(Some(owner))"
  | .reject => "Err(RegistryError::RetainedFactoryChanged(owner.instance.origin.clone()))"

private def rustCleanup : Cleanup → String
  | .stop => "(HookPhase::Stop, stop)"
  | .dispose => "(HookPhase::Dispose, dispose)"

private def rustEffect : Instruction .managed → String
  | .create => rustOwner .create
  | .publish => "self.published.publish(snapshot);"
  | .release .retired => "for instance in removed {instance.release(&mut failures).await;}"
  | .start => "for instance in added {instance.start(&mut failures);}"
  | .release .provisional => "for instance in acquired {instance.release(&mut failures).await;}"

private def rustEdge (kind : Lifecycle.Link) (other : String) :=
  let (a,b) := precedence kind "key.clone()" other
  "before.entry(" ++ b ++ ").or_default().push(" ++ a ++ ");"

private def rustLifecycle (code : Script String) :=
  "fn readable(acquiring: bool) -> bool {
      if acquiring {" ++ toString (readable .acquiring) ++ "} else {" ++ toString (readable .idle) ++ "}
  }
  fn select_owner(current: Option<&Mounted>, changed: impl FnOnce(&Mounted) -> bool) -> Result<Option<&Mounted>, RegistryError> {
    match current {
      None => " ++ code.create ++ ",
      Some(owner) => if changed(owner) {" ++ rustOwner (acquire true true) ++ "} else {" ++ rustOwner (acquire true false) ++ "}
    }
  }
  fn apply_replacement(mounted: &mut Mounted, key: &FactoryKey, replacement: Option<&(FactoryKey,Vec<Extension>)>) {
    if let Some((owner, children)) = replacement && owner == key {
      " ++ replaceChildren true "" "mounted.children.clone_from(children);" ++ "
    }
  }
  fn cleanup_order(stop:Option<Cleanup>, dispose:Option<Cleanup>) -> [(HookPhase,Option<Cleanup>);2] {
    [" ++ String.intercalate ", " (cleanup.map rustCleanup) ++ "]
  }
  // Keys only. Reused pages cannot keep old instances or hooks alive.
  type CleanupPages = Vec<Rc<[FactoryKey]>>;
  fn pages(keys:impl Iterator<Item=FactoryKey>)->CleanupPages {
    keys.collect::<Vec<_>>().chunks(" ++ toString PersistentCleanup.width ++ ").map(Rc::<[FactoryKey]>::from).collect()
  }
  struct CleanupEdit {
    pages: CleanupPages,
    removed: std::ops::Range<usize>,
    inserted: std::ops::Range<usize>,
  }
  impl Draft {
    fn cleanup_edit(&self, previous: &CleanupPages) -> Result<CleanupEdit, RegistryError> {
      const WIDTH: usize = " ++ toString PersistentCleanup.width ++ ";
      let mut repaired;
      let keys = if self.needs_repair {
        repaired = self.disposal_order()?;
        repaired.reverse();
        &repaired
      } else { &self.order };
      let (mut left,mut right,mut start,mut end)=(0,previous.len(),0,keys.len());
      while left<right {
        let page=&previous[left];
        if start+page.len()>end || (page.len()<WIDTH && start+page.len()!=end)
          || keys[start..start+page.len()] != **page {break;}
        left+=1;
        start+=page.len();
      }
      while right>left {
        let page=&previous[right-1];
        if end-start<page.len() || (page.len()<WIDTH && right<previous.len() && end-start>page.len()) || keys[end-page.len()..end] != **page {break;}
        right-=1;
        end-=page.len();
      }
      let mut pages=previous[..left].to_vec();
      pages.extend(keys[start..end].chunks(WIDTH).map(Rc::<[FactoryKey]>::from));
      pages.extend_from_slice(&previous[right..]);
      let inserted=if self.needs_repair {0..keys.len()} else {start..end};
      Ok(CleanupEdit{pages,removed:left..right,inserted})
    }
    fn disposal_order(&self) -> Result<Vec<FactoryKey>, RegistryError> {
      // Captures precede their consumers. Only a child already in the
      // registration prefix can invalidate the reverse traversal.
      let mut seen = HashSet::new();
      let mut children = Vec::new();
      let mut repair = HashSet::new();
      for key in &self.order {
        seen.insert(key);
        self.add_children(&self.mounted[key].children, &mut children);
        for child in children.drain(..) {
          if seen.contains(&child) { repair.insert(child); }
        }
      }
      if repair.is_empty() {
        return Ok(self.order.iter()" ++ ResourceOrder.traversal .retire "" ".rev()" ++ ".cloned().collect());
      }
      // Marks propagate to consumers and owned children in registration order.
      let mut before = HashMap::<FactoryKey, Vec<FactoryKey>>::new();
      for key in &self.order {
        let mounted = &self.mounted[key];
        for dependency in &mounted.instance.dependencies {
          let dep = dependency.definition.key();
          if " ++ Repair.condition .dependency "repair.contains(&dep)" "repair.contains(key)" ++ " {
            repair.insert(key.clone());
            " ++ rustEdge .dependency "dep" ++ "
          }
        }
        self.add_children(&mounted.children, &mut children);
        for child in children.drain(..) {
          if " ++ Repair.condition .child "repair.contains(key)" "repair.contains(&child)" ++ " {
            repair.insert(child.clone());
            " ++ rustEdge .child "child" ++ "
          }
        }
      }
      let mut order = ReleaseOrder {draft:self, before, active:Vec::new(),complete:HashSet::new(),result:Vec::new()};
      for key in self.order.iter().rev() {
        if repair.contains(key) || order.before.contains_key(key) { order.visit(key)?; }
        else { order.result.push(key.clone()); }
      }
      Ok(order.result)
    }
  }
  impl Registry {
    fn settle_draft(&mut self, roots: Rc<[Extension]>, draft: Draft, result: Result<(CleanupEdit,Snapshot),RegistryError>) -> Settlement {
      let (disposal,snapshot) = match result {
        Ok(pair) => pair,
        Err(cause) => {
          let acquired = draft.disposal_order()
            // A rejected lifetime cycle cannot satisfy all child edges.
            // Dependencies were acquired first, so unwind in reverse instead.
            .unwrap_or_else(|_| draft.order.iter()" ++ ResourceOrder.traversal .rollback "" ".rev()" ++ ".cloned().collect()).into_iter()
            .filter(|key| " ++ filterBy .rollback "self.mounted.contains_key(key)" ++ ")
            .map(|key| draft.mounted[&key].instance.clone()).collect();
          return Settlement::Rollback {cause, acquired};
        }
      };
      let removed = self.disposal[disposal.removed].iter().rev().flat_map(|page| page.iter().rev()).filter(|&key| " ++ filterBy .retire "draft.mounted.contains_key(key)" ++ ")
          .map(|key| self.mounted[key].instance.clone()).collect();
      let added = draft.order[disposal.inserted].iter().filter(|&key| " ++ filterBy .start "self.mounted.contains_key(key)" ++ ")
          .map(|key| draft.mounted[key].instance.clone()).collect();
      self.roots = roots;
      if self.frame.is_some(){
        for page in &self.disposal {for key in page.iter(){self.mounted.remove(key);}}
        self.mounted.extend(draft.mounted);
      }else{
        self.mounted = draft.mounted;
      }
      self.disposal = disposal.pages;
      " ++ code.publish ++ "
      Settlement::Commit {removed,added}
    }
  }
  impl Settlement {
    async fn finish(self) -> Result<(), RegistryError> {
      let mut failures = Vec::new();
      match self {
        Self::Commit {removed, added} => {
          " ++ lines code.afterPublish ++ "
          if failures.is_empty() { Ok(()) } else { Err(RegistryError::Settling(failures)) }
        }
        Self::Rollback {cause, acquired} => {
          " ++ lines code.rollback ++ "
          if failures.is_empty() {Err(cause)} else {Err(RegistryError::Rollback {cause:Box::new(cause),failures})}
        }
      }
    }
  }"

private def writeRust (script : Script String) : IO Unit := do
  for (name, code) in [("policy",rustPolicy),("visit",rustVisit),("lifecycle",rustLifecycle script)] do
    IO.FS.writeFile s!".lake/libraries/rust/{name}.rs" ("// Generated from Plankton's Lean models.\n" ++ code ++ "\n")

private def elmResolution (n : Nat) :=
  match (cardinality Nat).resolve (List.range n) with
  | .missing => "Missing"
  | .ready _ => "Ready one"
  | .conflict .. => "Conflict providers"

private def elmKeep (member : Option Bool) :=
  let seen := if member == some false then "Set.insert name seen" else "seen"
  let kept := if keep member then "source :: kept" else "kept"
  s!"( {seen}, {kept} )"

private def elmRuntime := r#"module Runtime exposing (Resolution(..), effective, resolve, supply)

-- Generated from Plankton's Lean models.
import Dict
import Set


type Resolution a
    = Missing
    | Ready a
    | Conflict (List a)


resolve providers =
    case providers of
        [] ->
            "# ++ elmResolution 0 ++ "

        [ one ] ->
            " ++ elmResolution 1 ++ "

        _ ->
            " ++ elmResolution 2 ++ r#"


supply deps key constructor =
    Dict.get key deps
        |> Result.fromMaybe ("Missing dependency " ++ key)
        |> Result.map2 (<|) constructor


effective entries =
    let
        step ( _, ( _, key, source ) ) ( seen, kept ) =
            case key of
                Nothing ->
                    "# ++ elmKeep none ++ "

                Just name ->
                    if Set.member name seen then
                        " ++ elmKeep (some true) ++ "

                    else
                        " ++ elmKeep (some false) ++ r#"
    in
    entries
        |> List.indexedMap Tuple.pair
        |> List.sortBy (\( index, ( rank, _, _ ) ) -> ( rank, index ))
        |> List.foldl step ( Set.empty, [] )
        |> Tuple.second
        |> List.reverse
        |> List.filterMap (\source -> source ())
"#

private def elmAcquire : Lifecycle.Acquisition → String
  | .create => "construct factory draft"
  | .reuse => "Ok ( mounted, { draft | mounted = Dict.insert definition.key mounted draft.mounted } )"
  | .reject => "Err (ConstructionFailed definition.key \"changed dependency\")"

private def elmExpand := r#"
                let
                    retained =
                        Dict.get requested.key previous

                    ((Factory definition) as selected) =
                        retained |> Maybe.map .factory |> Maybe.withDefault factory

                    path =
                        Set.insert definition.key ancestors
                in
                visitDependencies previous path definition.dependencies draft
                    |> Result.andThen (acquire selected retained)
                    |> Result.andThen
                        (\( mounted, withInstance ) ->
                            visitAll previous path mounted.children withInstance
                        )"#

/-- A pure snapshot has no external start/stop hooks. Dropping the draft
is rollback, and the only effect of commit is returning a new registry. -/
private def elmEffect : Instruction .snapshot → String
  | .create => elmAcquire .create
  | .publish => "Result.map"

private def elmRegistry (code : Script String) :=
  r#"

-- Generated from Plankton's Lean models.
configure : List (Extension state contribution) -> Registry state contribution -> Result Error (Registry state contribution)
configure roots (Registry registry) =
    visitAll registry.mounted Set.empty roots
        { mounted = Dict.empty, newest = [], reversedContributions = [], nextId = registry.nextId }
        |> "# ++ code.publish ++ r#"
            (\draft ->
                Registry
                    { roots = roots
                    , mounted = draft.mounted
                    , registered =
                        List.filter (\key -> Dict.member key draft.mounted) registry.registered
                            ++ List.reverse draft.newest
                    , contributions = List.reverse draft.reversedContributions
                    , nextId = draft.nextId
                    }
            )


replace : InstanceId -> List (Extension state contribution) -> Registry state contribution -> Result Error (Registry state contribution)
replace ((InstanceId key _) as id) children (Registry registry) =
    find id registry.mounted
        |> Result.fromMaybe (InstanceMissing id)
        |> Result.andThen
            (\owner ->
                configure registry.roots
                    (Registry { registry | mounted = Dict.insert key "# ++
                    replaceChildren true "owner" "{ owner | children = children }" ++ r#" registry.mounted })
            )


-- Ancestors can already be mounted while their children are being built.
-- A completed dependency can be skipped only outside that active path.
visitDependencies previous ancestors dependencies draft =
    let
        step ((Factory definition) as dependency) current =
            if Dict.member definition.key current.mounted && not (Set.member definition.key ancestors) then
                Ok current

            else
                visit previous ancestors (Mount dependency) current
    in
    List.foldl (\dependency -> Result.andThen (step dependency)) (Ok draft) dependencies


visitAll :
    Dict String (Mounted state contribution)
    -> Set String
    -> List (Extension state contribution)
    -> Draft state contribution
    -> Result Error (Draft state contribution)
visitAll previous ancestors extensions draft =
    List.foldl
        (\extension result -> Result.andThen (visit previous ancestors extension) result)
        (Ok draft)
        extensions


visit :
    Dict String (Mounted state contribution)
    -> Set String
    -> Extension state contribution
    -> Draft state contribution
    -> Result Error (Draft state contribution)
visit previous ancestors extension draft =
    case extension of
        Binding contribution ->
            Ok { draft | reversedContributions = contribution :: draft.reversedContributions }

        Mount ((Factory requested) as factory) ->
            "# ++ visitor false elmExpand visitRule ++ "


acquire :
    Factory state contribution
    -> Maybe (Mounted state contribution)
    -> Draft state contribution
    -> Result Error ( Mounted state contribution, Draft state contribution )
acquire ((Factory definition) as factory) retained draft =
    case retained of
        Just mounted ->
            " ++ elmAcquire (acquire true false) ++ "

        Nothing ->
            " ++ code.create ++ "
"

def main : IO Unit := do
  let rust ← IO.ofExcept (Machine.compile rustBackend.platform.mode rustEffect)
  let elm ← IO.ofExcept (Machine.compile elmBackend.platform.mode elmEffect)
  let registry := elmRegistry elm
  IO.FS.createDirAll ".lake/libraries/rust"
  IO.FS.createDirAll ".lake/libraries/elm"
  writeRust rust
  IO.FS.writeFile ".lake/libraries/elm/Policy.elm" (elmRuntime.replace "module Runtime " "module Plankton.Policy ")
  let host ← IO.FS.readFile "../targets/elm/registry/Plankton.elm.in"
  IO.FS.writeFile ".lake/libraries/elm/Plankton.elm" ("-- Generated from targets/elm/registry/Plankton.elm.in and GenerateNative.lean.\n" ++ host ++ registry)
