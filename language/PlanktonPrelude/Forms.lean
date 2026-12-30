import Plankton

namespace Plankton
open Lean

/-- These builders double as patterns for backends with specialized native APIs. -/
@[match_pattern] def Decl.fold (input : String) (c : Combiner) : Decl :=
  .contract input (.reduce c)

@[match_pattern] def Decl.single (input : String) : Decl :=
  .contract input .resolve

@[match_pattern] def Decl.group (xs : List Item) : Decl :=
  .compose none xs

@[match_pattern] def Decl.region (xs : List Item) : Decl :=
  .compose (some .unit) xs

@[match_pattern] def Decl.own (t make : String) (deps : List String)
    (watch : Option Watch) (xs : List Item) (leaseHook : Option String) : Decl :=
  .compose (some (.host t make deps watch leaseHook)) xs

@[match_pattern] def Item.offer (service : String) : Item := .bind service .self

@[match_pattern] def Item.send (facet source : String) (rank : Rank) (key : Option String) : Item :=
  .bind facet (.read source rank key)

/-- A proof or interpreter for the five surface forms covers every core declaration. -/
@[elab_as_elim] def Decl.byForm {motive : Decl → Sort u} (d : Decl)
    (fold : ∀ i c, motive (.fold i c))
    (single : ∀ i, motive (.single i))
    (group : ∀ xs, motive (.group xs))
    (region : ∀ xs, motive (.region xs))
    (own : ∀ t m ds w xs leaseHook, motive (.own t m ds w xs leaseHook)) : motive d :=
  match d with
  | .contract i (.reduce c) => fold i c
  | .contract i .resolve => single i
  | .compose none xs => group xs
  | .compose (some .unit) xs => region xs
  | .compose (some (.host t m ds w leaseHook)) xs => own t m ds w xs leaseHook

/-- One pool entry per marked factory, independent of how often it is referenced. -/
structure SharedOwner where
  name : String
  exports : String
  hook : String
  deriving Repr, DecidableEq

def sharedOwners (p : Program) : List SharedOwner :=
  p.filterMap fun
    | (n, .own t _ _ _ _ (some h)) => some ⟨n,t,h⟩
    | _ => none

theorem sharedOwners_iff (p : Program) (x : SharedOwner) :
    x ∈ sharedOwners p ↔ ∃ make deps watch xs,
      (x.name, .own x.exports make deps watch xs (some x.hook)) ∈ p := by
  simp only [sharedOwners, List.mem_filterMap]
  constructor
  · rintro ⟨⟨n,d⟩, mem, eq⟩
    cases d using Decl.byForm <;> try contradiction
    rename_i t m ds w xs leaseHook
    cases leaseHook <;> try contradiction
    cases eq
    exact ⟨m, ds, w, xs, mem⟩
  · rintro ⟨m,ds,w,xs,mem⟩
    exact ⟨_, mem, rfl⟩

declare_syntax_cat planktonItem
declare_syntax_cat planktonDecl
declare_syntax_cat planktonWatch
scoped syntax unicode(" ∿ ", " ~ ") : planktonWatch
scoped syntax unicode(" ∿! ", " ~! ") : planktonWatch
scoped syntax ident : planktonItem
scoped syntax ident unicode(" ← ", " <- ") ident (" @" ident)? (" #" str)? : planktonItem
scoped syntax "self" unicode(" ↦ ", " |- ") ident : planktonItem
scoped syntax unicode("Σ ", "facet ") ident " : " ident unicode(" → ", " -> ") ident " via " ident : planktonDecl
scoped syntax unicode("Σ ", "facet ") ident " : " ident " via " term:max : planktonDecl
scoped syntax unicode("★ ", "service ") ident " : " ident : planktonDecl
scoped syntax unicode("⚙ ", "factory ") ident " : " ident " := " ident "(" ident,* ")"
  (unicode(" ∞ ", " lease ") ident)? (planktonWatch ident "(" ident,* ")")? "[" planktonItem,* "]" : planktonDecl
scoped syntax unicode("⊔ ", "slot ") ident " [" planktonItem,* "]" : planktonDecl
scoped syntax unicode("≡ ", "group ") ident " [" planktonItem,* "]" : planktonDecl

def sym (i : Ident) : MacroM (TSyntax `term) := do
  let s := i.getId.toString
  unless (s.toList.head?.any Char.isAlpha && s.toList.all (·.isAlphanum)) do
    Macro.throwErrorAt i "expected a portable symbol (letters and digits)"
  return quote s

scoped syntax "item% " planktonItem : term
scoped syntax "decl% " planktonDecl : term
scoped syntax "plankton% " "{" planktonDecl* "}" : term

macro_rules
  | `(item% $n:ident) => do `(Item.use $(← sym n))
  | `(item% self ↦ $n:ident) => do `(Item.offer $(← sym n))
  | `(item% $f:ident ← $s:ident $[@ $r:ident]? $[# $k:str]?) => do
    let rank ← match r with
      | none => `(Rank.normal)
      | some i => match i.getId.toString with
        | "highest" => `(Rank.highest)
        | "high" => `(Rank.high)
        | "low" => `(Rank.low)
        | "lowest" => `(Rank.lowest)
        | _ => Macro.throwErrorAt i "expected highest, high, low or lowest"
    let key ← match k with
      | none => `(none)
      | some v => `(some $v)
    `(Item.send $(← sym f) $(← sym s) $rank $key)
  | `(decl% Σ $n:ident : $i:ident → $o:ident via $c:ident) => do
    `(($(← sym n), Decl.fold $(← sym i) (.host $(← sym o) $(← sym c))))
  | `(decl% Σ $n:ident : $i:ident via $r:term) => do
    `(($(← sym n), Decl.fold $(← sym i) (.portable $r)))
  | `(decl% ★ $n:ident : $t:ident) => do
    `(($(← sym n), Decl.single $(← sym t)))
  | `(decl% ⚙ $n:ident : $t:ident := $m:ident ($ds:ident,*)
        $[∞ $leaseHook:ident]? $[$mode:planktonWatch $h:ident ($os:ident,*)]? [$xs:planktonItem,*]) => do
    let deps ← ds.getElems.mapM sym
    let resource ← match leaseHook with
      | none => `(none)
      | some fn => do `(some $(← sym fn))
    let watch ← match mode, h, os with
      | some m, some fn, some args => do
        let names ← args.getElems.mapM sym
        let delivery ← match m with
          | `(planktonWatch| ∿!) => `(Delivery.subscription)
          | _ => `(Delivery.live)
        `(some (Watch.mk $(← sym fn) [$names,*] $delivery))
      | _, _, _ => `(none)
    `(($(← sym n), Decl.own $(← sym t) $(← sym m) [$deps,*] $watch [ $[item% $xs],* ] $resource))
  | `(decl% ⊔ $n:ident [$xs:planktonItem,*]) => do
    `(($(← sym n), Decl.region [ $[item% $xs],* ]))
  | `(decl% ≡ $n:ident [$xs:planktonItem,*]) => do
    `(($(← sym n), Decl.group [ $[item% $xs],* ]))
  | `(plankton% { $ds:planktonDecl* }) => `(([ $[decl% $ds],* ] : Program))

end Plankton
