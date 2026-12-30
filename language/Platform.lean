import PlanktonPrelude.Forms
import Instructions
import SharedOwnership

namespace Plankton

/-- Observable obligations of the runtime, independent of representation or language. -/
inductive Capability where
  | facets | services | owners | dependencies | replacement
  | precedence | bindingKeys | observation | subscription | sharing
  deriving Repr, DecidableEq

def Capability.label : Capability → String
  | .facets => "facet aggregation"
  | .services => "service resolution"
  | .owners => "shared owner lifetimes"
  | .dependencies => "dependency capture"
  | .replacement => "slot replacement"
  | .precedence => "precedence"
  | .bindingKeys => "binding keys"
  | .observation => "published observations"
  | .subscription => "subscriptions with cleanup"
  | .sharing => "shared resources across scopes"

/-- Each modeled capability must supply a lawful interpretation for all value types.
These witnesses specify contracts, not proofs about foreign source code. -/
inductive Guarantee where
  | sharing (step : SharedOwnership.Holders → SharedOwnership.Move → VersionScope.Action)
      (law : ∀ hs m, step hs m = SharedOwnership.action hs m)
  | facets (model : (α : Type) → Laws.FacetModel α)
  | subscription (model : (α : Type) → Laws.SubscriptionModel α)
  | services (model : (α : Type) → Laws.ServiceModel α)
  | registry (model : (α : Type) → Laws.RegistryModel α)

/-- Precedence and key selection are part of the Facet publication law.
The registry publishes identity and observations in one transition. -/
def Guarantee.capabilities : Guarantee → List Capability
  | .sharing .. => [.sharing]
  | .facets _ => [.facets, .precedence, .bindingKeys]
  | .subscription _ => [.subscription]
  | .services _ => [.services]
  | .registry _ => [.owners, .dependencies, .replacement, .observation]

/-- A platform states guarantees. Its name is diagnostic and has no role in support. -/
structure Platform where
  name : String
  evidence : List Guarantee
  mode : Machine.Mode

def Platform.guarantees (r : Platform) :=
  let stated := r.evidence.flatMap Guarantee.capabilities
  match r.mode with
  | .managed => stated
  | .snapshot => stated.filter (fun c => c != Capability.subscription && c != Capability.sharing)

macro "platform% " name:str " using " mode:term:max " [" caps:term,* "]" : term =>
  `(Platform.mk $name [$caps,*] $mode)

private def itemNeeds : Item → List Capability
  | .use _ => []
  | .offer _ => [.services]
  | .send _ _ rank key =>
    [.facets] ++ (if rank == .normal then [] else [.precedence]) ++
      (if key.isSome then [.bindingKeys] else [])

def Decl.needs : Decl → List Capability
  | .fold .. => [.facets]
  | .single .. => [.services]
  | .group xs => xs.flatMap itemNeeds
  | .region xs => [.owners, .replacement] ++ xs.flatMap itemNeeds
  | .own _ _ deps watch xs leaseHook =>
    let inputs := if deps.isEmpty then [] else [Capability.dependencies]
    let effects := match watch with
      | none => []
      | some ⟨_, _, .live⟩ => [Capability.observation]
      | some ⟨_, _, .subscription⟩ => [.observation, .subscription]
    [.owners] ++ inputs ++ effects ++ (if leaseHook.isSome then [.sharing] else []) ++ xs.flatMap itemNeeds

/-- Include every declaration, since any named extension can be mounted by the host. -/
def requirements (p : Program) : List Capability :=
  (p.flatMap fun (_,d) => d.needs).eraseDups

def Supports (r : Platform) (p : Program) : Prop :=
  ∀ c ∈ requirements p, c ∈ r.guarantees

/-- A snapshot has no start/release handlers for a managed subscription,
even if a platform author accidentally lists a subscription model. -/
theorem Supports.snapshotOnly {r : Platform} {p : Program} (ok : Supports r p)
    (mode : r.mode = .snapshot) : .subscription ∉ requirements p := by
  intro uses
  have contradiction := ok .subscription uses
  simp [Platform.guarantees, mode] at contradiction

instance (r : Platform) (p : Program) : Decidable (Supports r p) := by
  unfold Supports
  infer_instance

def missing (r : Platform) (p : Program) : List String :=
  p.flatMap fun (n,d) => d.needs.eraseDups.filterMap fun c =>
    if c ∈ r.guarantees then none else some s!"{n} needs {c.label}"

/-- Any stronger platform can implement the same capability requirements. -/
theorem Supports.upgrade {r s : Platform} {p : Program} (ok : Supports r p)
    (more : ∀ c ∈ r.guarantees, c ∈ s.guarantees) : Supports s p :=
  fun c used => more c (ok c used)

/-- The requirements of fragments compose independently of name resolution. -/
theorem supports_append (r : Platform) (a b : Program) :
    Supports r (a ++ b) ↔ Supports r a ∧ Supports r b := by
  simp only [Supports, requirements, List.mem_eraseDups, List.flatMap_append, List.mem_append]
  exact ⟨fun h => ⟨fun c ha => h c (.inl ha), fun c hb => h c (.inr hb)⟩,
    fun ⟨ha,hb⟩ c used => used.elim (ha c) (hb c)⟩

/-- The CLI's stronger policy rewrites only existing observations. -/
def subscribeAll (p : Program) : Program :=
  p.map fun (n,d) => (n, match d with
    | .own t m deps (some w) xs leaseHook =>
      .own t m deps (some { w with delivery := .subscription }) xs leaseHook
    | other => other)

private theorem noItemSubscription (x : Item) :
    Capability.subscription ∉ itemNeeds x := by
  rcases x with _ | ⟨_, _ | _⟩ <;> simp [itemNeeds]

def Decl.hasSubscription : Decl → Bool
  | .own _ _ _ (some ⟨_, _, .subscription⟩) _ _ => true
  | _ => false

private theorem subscription_iff (d : Decl) :
    Capability.subscription ∈ d.needs ↔ d.hasSubscription = true := by
  cases d using Decl.byForm with
  | own _ _ deps watch xs leaseHook =>
    have ns : Capability.subscription ∉ (if leaseHook.isSome then [Capability.sharing] else []) := by split <;> simp
    cases watch with
    | none => simp [Decl.needs, Decl.hasSubscription, noItemSubscription, ns]
    | some w =>
      cases w with
      | mk _ _ mode =>
        cases mode <;> simp [Decl.needs, Decl.hasSubscription, noItemSubscription, ns]
  | _ => simp [Decl.needs, Decl.hasSubscription, noItemSubscription]

theorem subscription_inferred (p : Program) :
    Capability.subscription ∈ requirements p ↔ ∃ e ∈ p, e.2.hasSubscription = true := by
  simp only [requirements, List.mem_eraseDups, List.mem_flatMap, subscription_iff]

private theorem noItemSharing (x : Item) : Capability.sharing ∉ itemNeeds x := by
  rcases x with _ | ⟨_, _ | _⟩ <;> simp [itemNeeds] <;> split <;> simp <;> split <;> simp

theorem sharing_inferred (p : Program) :
    Capability.sharing ∈ requirements p ↔ ∃ x, x ∈ sharedOwners p := by
  simp only [requirements, List.mem_eraseDups, List.mem_flatMap, sharedOwners, List.mem_filterMap]
  constructor
  · rintro ⟨⟨n,d⟩, mem, used⟩
    cases d using Decl.byForm <;> try simp [Decl.needs, noItemSharing] at used
    rename_i t m ds w xs leaseHook
    cases leaseHook with
    | some h => exact ⟨⟨n,t,h⟩, _, mem, rfl⟩
    | none =>
      have noInputs : Capability.sharing ∉ (if ds.isEmpty then [] else [Capability.dependencies]) := by split <;> simp
      cases w with
      | none => simp_all
      | some w => cases w with | mk _ _ delivery => cases delivery <;> simp_all
  · rintro ⟨x,⟨n,d⟩,mem,eq⟩
    cases d using Decl.byForm <;> try contradiction
    rename_i t m ds w xs leaseHook
    cases leaseHook <;> try contradiction
    exact ⟨_, mem, by simp [Decl.needs]⟩

end Plankton
