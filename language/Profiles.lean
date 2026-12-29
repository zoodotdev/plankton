import VersionScope
import Synchronous

namespace Plankton

inductive WatchValue where
  | captured | atStartup

inductive Versioning where
  | everyWrite | onChange

/-- A package owns its publication callbacks. The local resource table
also exposes owner lookup. Versions expose lookup without owning effects. -/
inductive Backing where
  | package (watchValue : WatchValue)
  | resources (exports : Exports)
  | versions (versioning : Versioning)

inductive Scheduling where
  | tracked
  | refresh (removal : Laws.Removal) (errors : RefreshErrors)
  | sample

/-- Resident cleanup belongs to a mutable registry. An external scope
owns subscriptions independently of the immutable graphs it visits. -/
inductive Ownership where
  | unowned | resident | scoped
  deriving DecidableEq

def Ownership.mode : Ownership → Machine.Mode
  | .unowned => .snapshot
  | _ => .managed

def Backing.accepts : Backing → Ownership → Bool
  | .versions .., .resident => false
  | .versions .., _ => true
  | _, o => o == .resident

def Backing.direct : Backing → Bool
  | .package .. => false
  | _ => true

def Scheduling.subscribes : Scheduling → Bool
  | .sample => false
  | _ => true

def Scheduling.needsDirect : Scheduling → Bool
  | .tracked => false
  | _ => true

/-- A scope retires effects before changing graphs. A removed watcher's
sources may be missing in the successor, so republishing is unsafe. -/
def Scheduling.accepts : Scheduling → Ownership → Bool
  | .sample, o => o != .scoped
  | .refresh .republish _, o => o == .resident
  | _, o => o != .unowned

def fits (b : Backing) (o : Ownership) (s : Scheduling) : Bool :=
  b.accepts o && s.accepts o && (!s.needsDirect || b.direct)

structure Profile where
  name : String
  storage : Backing
  ownership : Ownership
  schedule : Scheduling
  valid : fits storage ownership schedule = true := by decide

def compose (name : String) (b : Backing) (o : Ownership) (s : Scheduling) : Except String Profile :=
  if h : fits b o s then .ok ⟨name, b, o, s, h⟩
  else .error <| if !b.accepts o then "storage cannot host this ownership policy"
  else if !s.accepts o then
    if o == .unowned then "subscriptions require owned cleanup"
    else if !s.subscribes then "sampling needs no subscription scope"
    else "scopes retire before publication"
  else "scheduler requires direct graph access"

theorem compose_iff (name : String) (b : Backing) (o : Ownership) (s : Scheduling) :
    (compose name b o s).isOk = true ↔
      b.accepts o = true ∧ s.accepts o = true ∧ (s.needsDirect = true → b.direct = true) := by
  simp only [compose]
  split <;> rename_i h
  · cases hd : s.needsDirect <;> simpa [fits, hd, Except.isOk, Except.toBool, and_assoc] using h
  · simp [fits, and_assoc] at h
    simpa [Except.isOk, Except.toBool] using h

/-- Resident registries keep the same schedule choices for either capture policy. -/
theorem residentChoices (w : WatchValue) (e : Exports) (r : Laws.Removal) (f : RefreshErrors) :
    [Backing.package w, .resources e].map (fun b =>
      [Scheduling.sample, .tracked, .refresh r f].map (fits b .resident)) =
    [[false, true, false], [true, true, true]] := by
  cases r <;> rfl

theorem versionChoices (v : Versioning) (f : RefreshErrors) :
    [Ownership.unowned, .resident, .scoped].map (fun o =>
      [Scheduling.sample, .tracked, .refresh .quiet f, .refresh .republish f].map
        (fits (.versions v) o)) =
    [[true,false,false,false], [false,false,false,false], [false,true,true,false]] := rfl

def Profile.removal (p : Profile) : Laws.Removal :=
  match p.schedule with
  | .refresh removal _ => removal
  | .tracked => if p.storage.direct then .quiet else .republish
  | .sample => .quiet

def Profile.platform (p : Profile) := Platform.mk p.name
  ([.facets Laws.snapshot, .services Laws.cardinality, .registry Laws.atomic] ++
    (if p.schedule.subscribes then [.subscription (Laws.managed .eager p.removal)] else []) ++
    (if p.ownership == .scoped then [.sharing SharedOwnership.action (fun _ _ => rfl)] else []))
  p.ownership.mode

theorem Profile.subscription_iff (p : Profile) :
    Capability.subscription ∈ p.platform.guarantees ↔ p.schedule.subscribes = true := by
  obtain ⟨n,b,o,s,h⟩ := p
  cases o <;> cases s <;> simp [Scheduling.subscribes, Ownership.mode, platform,
    Platform.guarantees, Guarantee.capabilities]
  all_goals simp [fits, Scheduling.accepts] at h
  all_goals split at h <;> simp_all

theorem Profile.sharing_iff (p : Profile) :
    Capability.sharing ∈ p.platform.guarantees ↔ p.ownership = .scoped := by
  cases h : p.ownership <;> cases hs : p.schedule.subscribes <;>
    simp [platform, Platform.guarantees, Guarantee.capabilities, Ownership.mode, h, hs]

theorem Profile.supports_iff (p : Profile) (program : Program) :
    Supports p.platform program ↔
      (Capability.subscription ∈ requirements program → p.schedule.subscribes = true) ∧
      (Capability.sharing ∈ requirements program → p.ownership = .scoped) := by
  constructor
  · exact fun h => ⟨fun uses => p.subscription_iff.mp (h _ uses),
      fun uses => p.sharing_iff.mp (h _ uses)⟩
  · intro h c used
    cases c
    all_goals first
      | exact p.subscription_iff.mpr (h.1 used)
      | exact p.sharing_iff.mpr (h.2 used)
      | cases hm : p.ownership.mode <;> simp [platform, Platform.guarantees, hm, Guarantee.capabilities]

/-- A sharing marker alone selects precisely the scoped profiles. All
currently valid scoped schedules also satisfy a mandatory watcher. -/
theorem Profile.supports_shared (p : Profile) (program : Program)
    (marked : ∃ x, x ∈ sharedOwners program) :
    Supports p.platform program ↔ p.ownership = .scoped := by
  rw [p.supports_iff]
  constructor
  · exact fun h => h.2 ((sharing_inferred program).mpr marked)
  · intro scopedOwner
    refine ⟨fun _ => ?_, fun _ => scopedOwner⟩
    have valid := p.valid
    rw [scopedOwner] at valid
    cases hs : p.schedule <;> try rfl
    simp [hs, fits, Scheduling.accepts] at valid

def preactProfile : Profile where
  name := "Preact Signals"
  storage := .package .captured
  ownership := .resident
  schedule := .tracked

def snapshotProfile : Profile where
  name := "TypeScript Snapshots"
  storage := .versions .everyWrite
  ownership := .unowned
  schedule := .sample

def trackedProfile : Profile where
  name := "Tracked resources"
  storage := .resources .live
  ownership := .resident
  schedule := .tracked

def sampledProfile : Profile where
  name := "Sampled resources"
  storage := .resources .captured
  ownership := .resident
  schedule := .sample

def scopedProfile : Profile where
  name := "Scoped signals"
  storage := .versions .everyWrite
  ownership := .scoped
  schedule := .tracked

def refreshProfile : Profile where
  name := "Scoped refresh"
  storage := .versions .onChange
  ownership := .scoped
  schedule := .refresh .quiet .collect

end Plankton
