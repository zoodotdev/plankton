import Platforms
import Interface

namespace Plankton
open Interface

/-- The application surfaces that an application driver uses. -/
inductive Entry where
  | group | slot | service (capability : String) | owner (exports : String)
  | watcher (exports hook : String)
  deriving Repr, DecidableEq

/-- A two-way application contract shared by drivers using the same entry points. -/
structure Adapter where
  requires : List (String × Entry)
  provides : Requirements

namespace Syntax
open Lean
declare_syntax_cat planktonEntry
declare_syntax_cat planktonPort
scoped syntax unicode("≡ ", "group ") ident : planktonEntry
scoped syntax unicode("⊔ ", "slot ") ident : planktonEntry
scoped syntax unicode("★ ", "service ") ident " : " ident : planktonEntry
scoped syntax unicode("⚙ ", "factory ") ident " : " ident : planktonEntry
scoped syntax unicode("∿ ", "~ ") ident " : " ident " via " ident : planktonEntry
scoped syntax "combine " ident "(" ident ")" unicode(" → ", " -> ") ident : planktonPort
scoped syntax "acquire " ident "(" ident,* ")" unicode(" → ", " -> ") ident : planktonPort
scoped syntax "source " ident "(" (ident)? ")" unicode(" → ", " -> ") ident : planktonPort
declare_syntax_cat liveType
scoped syntax ident : liveType
scoped syntax "List<" ident ">" : liveType
scoped syntax "Option<" ident ">" : liveType
scoped syntax "Resolution<" ident ">" : liveType
scoped syntax "lease " ident "(" ident ")" : planktonPort
scoped syntax "observe " ident "(" ident ("," liveType)* ")" : planktonPort
scoped syntax "entry% " planktonEntry : term
scoped syntax "port% " planktonPort : term
scoped syntax "live% " liveType : term
scoped syntax "adapter% " "{" "requires" "[" planktonEntry,* "]"
  "offers" "[" planktonPort,* "]" "}" : term

macro_rules
  | `(entry% ≡ $n:ident) => do `(($(← sym n), Entry.group))
  | `(entry% ⊔ $n:ident) => do `(($(← sym n), Entry.slot))
  | `(entry% ★ $n:ident : $t:ident) => do `(($(← sym n), Entry.service $(← sym t)))
  | `(entry% ⚙ $n:ident : $t:ident) => do `(($(← sym n), Entry.owner $(← sym t)))
  | `(entry% ∿ $n:ident : $t:ident via $h:ident) => do
    `(($(← sym n), Entry.watcher $(← sym t) $(← sym h)))
  | `(live% $t:ident) => sym t
  | `(live% List< $t:ident >) => do `("List<" ++ $(← sym t) ++ ">")
  | `(live% Option< $t:ident >) => do `("Option<" ++ $(← sym t) ++ ">")
  | `(live% Resolution< $t:ident >) => do `("Resolution<" ++ $(← sym t) ++ ">")
  | `(port% combine $n:ident ($i:ident) → $o:ident) => do
    `(($(← sym n), Port.combine $(← sym i) $(← sym o)))
  | `(port% acquire $n:ident ($ds:ident,*) → $t:ident) => do
    let args ← ds.getElems.mapM sym
    `(($(← sym n), Port.acquire [$args,*] $(← sym t)))
  | `(port% source $n:ident ($[$i:ident]?) → $o:ident) => do
    let owner ← match i with
      | some t => do `(some $(← sym t))
      | none => `(none)
    `(($(← sym n), Port.source $owner $(← sym o)))
  | `(port% lease $n:ident ($t:ident)) => do
    `(($(← sym n), Port.lease $(← sym t)))
  | `(port% observe $n:ident ($t:ident $[, $os:liveType]*)) => do
    `(($(← sym n), Port.observe $(← sym t) [$[live% $os],*]))
  | `(adapter% { requires [$es:planktonEntry,*] offers [$ps:planktonPort,*] }) =>
    `(Adapter.mk [$[entry% $es],*] [$[port% $ps],*])
end Syntax

def exportsOf (p : Checked) : List (String × Entry) :=
  p.declarations.flatMap fun (n,d) => match d with
    | .fold .. => []
    | .single t => [(n, .service t)]
    | .group .. => [(n, .group)]
    | .region .. => [(n, .slot)]
    | .own t _ _ watch _ _ =>
      (n, .owner t) :: watch.elim [] (fun ⟨h,_,_⟩ => [(n, .watcher t h)])

/-- Exact logical signatures in both directions. Additional host operations are harmless,
but two host definitions under one name would make code generation ambiguous. -/
def Satisfies (p : Checked) (ports : Requirements) (host : Adapter) : Prop :=
  (host.provides.map Prod.fst).Nodup ∧
  (∀ op ∈ ports, host.provides.lookup op.1 = some op.2) ∧
  (∀ e ∈ host.requires, e ∈ exportsOf p)

instance (p : Checked) (ports : Requirements) (h : Adapter) :
    Decidable (Satisfies p ports h) := by
  unfold Satisfies
  infer_instance

/-- Emitters require evidence about precisely the graph and platform being lowered. -/
structure Linked (backend : Backend) where
  graph : Checked
  host : Adapter
  supported : Supports backend.platform graph.declarations
  ports : Requirements
  inferred : infer graph = .ok ports
  valid : Satisfies graph ports host

theorem Linked.providesEvery (l : Linked t) {op} (used : op ∈ l.ports) :
    l.host.provides.lookup op.1 = some op.2 := l.valid.2.1 op used

theorem Linked.providesLease (l : Linked t) {x : SharedOwner}
    (used : x ∈ sharedOwners l.graph.declarations) :
    l.host.provides.lookup x.hook = some (.lease x.exports) :=
  l.providesEvery (leaseRequired l.inferred used)

/-- Even two unrelated owners must agree about the signature of a shared operation. -/
theorem Linked.consistent (l : Linked t) {name a b}
    (first : (name, a) ∈ l.ports) (second : (name, b) ∈ l.ports) : a = b :=
  Option.some.inj ((l.providesEvery first).symm.trans (l.providesEvery second))

theorem Linked.exportsEvery (l : Linked t) {e} (used : e ∈ l.host.requires) :
    e ∈ exportsOf l.graph := l.valid.2.2 e used

private def mismatch (p : Checked) (ports : Requirements) (h : Adapter) : String := Id.run do
  if ¬ (h.provides.map Prod.fst).Nodup then return "duplicate host operation"
  for op in ports do
    if op ∉ h.provides then
      let found := h.provides.filter (·.1 == op.1)
      return "expected " ++ describe [op] ++ if found.isEmpty then " (missing)" else ", found " ++ describe found
  for e in h.requires do
    if e ∉ exportsOf p then return s!"missing application export {e.1} of kind {repr e.2}"
  return "incompatible application adapter"

def link (p : Checked) (backend : Backend) (h : Adapter) : Except String (Linked backend) :=
  if supported : Supports backend.platform p.declarations then
    match eq : infer p with
    | .error msg => .error msg
    | .ok ports =>
      if valid : Satisfies p ports h then .ok ⟨p,h,supported,ports,eq,valid⟩
      else .error (mismatch p ports h)
  else
    .error (backend.platform.name ++ " lacks support — " ++
      String.intercalate ", " (missing backend.platform p.declarations))

end Plankton
