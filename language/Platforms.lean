import TinyPulse

namespace Plankton

def preactSignals := preactProfile.platform
def tsSnapshots := snapshotProfile.platform
def tinyPulse := pulseProfile.platform

def rustSignals := platform% "Rust Signals" using .managed [
  .facets Laws.snapshot, .services Laws.cardinality, .registry Laws.atomic,
  .subscription (Laws.managed .invalidated .quiet)]

def elmSnapshots := platform% "Elm Snapshots" using .snapshot [
  .facets Laws.snapshot, .services Laws.cardinality, .registry Laws.atomic]

inductive Target where
  | ts | rust | elm
  deriving Repr, DecidableEq

def Target.label : Target → String
  | .ts => "TypeScript"
  | .rust => "Rust"
  | .elm => "Elm"

/-- Each concrete emitter implements one pairing. Multiple pairings may share a target. -/
structure Backend where
  target : Target
  platform : Platform

def preactBackend : Backend := ⟨.ts, preactSignals⟩
def snapshotBackend : Backend := ⟨.ts, tsSnapshots⟩
def tinyBackend : Backend := ⟨.ts, tinyPulse⟩
def trackedBackend : Backend := ⟨.ts, trackedProfile.platform⟩
def sampledBackend : Backend := ⟨.ts, sampledProfile.platform⟩
def scopedBackend : Backend := ⟨.ts, scopedProfile.platform⟩
def refreshBackend : Backend := ⟨.ts, refreshProfile.platform⟩
def rustBackend : Backend := ⟨.rust, rustSignals⟩
def elmBackend : Backend := ⟨.elm, elmSnapshots⟩

/-- These targets add a scope manager outside the original registries. -/
def scopedNative (name : String) : Platform :=
  ⟨name, [.facets Laws.snapshot, .services Laws.cardinality, .registry Laws.atomic,
    .subscription (Laws.managed .eager .quiet),
    .sharing SharedOwnership.action (fun _ _ => rfl)], .managed⟩

def rustScoped : Backend := ⟨.rust, scopedNative "Rust Scoped"⟩
def elmScoped : Backend := ⟨.elm, scopedNative "Elm Scoped"⟩

def Portable (p : Program) : Prop :=
  Supports preactSignals p ∧ Supports rustSignals p ∧ Supports elmSnapshots p ∧ Supports tsSnapshots p ∧ Supports tinyPulse p ∧
  Supports trackedProfile.platform p ∧ Supports sampledProfile.platform p ∧
  Supports scopedProfile.platform p ∧ Supports refreshProfile.platform p ∧
  Supports rustScoped.platform p ∧ Supports elmScoped.platform p

/-- An exact characterization for this set of platforms and this capability algebra. -/
theorem portable_iff (p : Program) : Portable p ↔
    .subscription ∉ requirements p ∧ .sharing ∉ requirements p := by
  constructor
  · intro all
    have ok := all.2.2.1
    exact ⟨fun used => (by decide : Capability.subscription ∉ elmSnapshots.guarantees) (ok _ used),
      fun used => (by decide : Capability.sharing ∉ elmSnapshots.guarantees) (ok _ used)⟩
  · rintro ⟨noSub, noShare⟩
    have ok : Supports elmSnapshots p := by
      intro c used
      cases c <;> first | decide | exact (noSub used).elim | exact (noShare used).elim
    exact ⟨ok.upgrade (by decide), ok.upgrade (by decide), ok, ok, ok.upgrade (by decide),
      ok.upgrade (by decide), ok.upgrade (by decide), ok.upgrade (by decide), ok.upgrade (by decide),
      ok.upgrade (by decide), ok.upgrade (by decide)⟩

theorem portable_syntax (p : Program) :
    Portable p ↔ (¬ ∃ e ∈ p, e.2.hasSubscription = true) ∧ sharedOwners p = [] := by
  rw [portable_iff, ← subscription_inferred, sharing_inferred]
  cases sharedOwners p <;> simp

end Plankton
