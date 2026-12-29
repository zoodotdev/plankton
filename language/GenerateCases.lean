import Conformance
import SharedOwnership

open Plankton

namespace SharedCases
open SharedOwnership

/-- Each view can close, visit the original, or visit the changed token.
Finish by closing both to exercise outstanding resources in every case. -/
private def histories : Nat → List (List (Nat × Nat))
  | 0 => [[(0,0), (1,0)]]
  | n+1 =>
    let rest := histories n
    [0,1].flatMap fun view => [0,1,2].flatMap fun version =>
      rest.map ((view,version) :: ·)

private def expected (a b : Holders) : List (Nat × Nat) → List (List Nat)
  | [] => []
  | (view,version) :: rest =>
    let x : Move := ⟨view, version == 1⟩
    let y : Move := ⟨view, version == 2⟩
    let event := fun wanted =>
      if action a x == wanted then 1 else if action b y == wanted then 2 else 0
    [view,version,event .start,event .stop] :: expected (move a x) (move b y) rest

def fixtures := (histories 5).map (expected [] [])
end SharedCases

def main : IO Unit := do
  IO.FS.writeFile ".lake/shared-histories.json" (Lean.toJson SharedCases.fixtures).compress
  let histories := (VersionScope.histories 6).map fun h =>
    [h, VersionScope.counts h 1, VersionScope.counts h 2]
  IO.FS.writeFile ".lake/version-histories.json" (Lean.toJson histories).compress
  -- Fixture names identify platforms, since several share a target.
  for (name, platform) in [("TypeScript", preactSignals), ("TypeScriptSnapshots", tsSnapshots),
      ("Tracked", trackedProfile.platform), ("Sampled", sampledProfile.platform),
      ("Scoped", scopedProfile.platform), ("Refresh", refreshProfile.platform),
      ("Tiny", tinyPulse), ("Rust", rustSignals), ("Elm", elmSnapshots)] do
    let data ← IO.ofExcept (Conformance.fixtures platform)
    IO.FS.writeFile s!".lake/{name}.json" data.compress
