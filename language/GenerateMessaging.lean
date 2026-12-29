import PlanktonStdLib
import TypeScript
import Rust
import Elm

open Plankton

def messaging := StdLib.commandRegistry [("save", "Command"), ("undo", "Command")] ++
  StdLib.eventBus [("changed", "Listener")] ++ plankton% {
    ≡ defaults [save ← localSave, changed ← audit]
    ≡ plugin [save ← cloudSave @high, undo ← revert, changed ← refresh @high]
    ⊔ plugins [plugin]
    ≡ app [defaults, plugins]
  }

open scoped Plankton.Syntax

def ports : Adapter := adapter% {
  requires [≡ app, ⊔ plugins]
  offers [
    source localSave() → Command,
    source cloudSave() → Command,
    source revert() → Command,
    source audit() → Listener,
    source refresh() → Listener
  ]
}

theorem onlyFacets (commands topics : List (String × String)) (entry : String × Decl)
    (h : entry ∈ StdLib.commandRegistry commands ++ StdLib.eventBus topics) :
    entry.2.needs = [.facets] := by
  simp only [StdLib.commandRegistry, StdLib.eventBus, List.mem_append, List.mem_map] at h
  rcases h with ⟨⟨_, _⟩, _, rfl⟩ | ⟨⟨_, _⟩, _, rfl⟩ <;> rfl

theorem portableMessaging : Portable messaging := (portable_iff _).2 (by decide +kernel)

theorem linksMessaging :
    [tinyBackend, rustBackend, elmBackend].all (fun b =>
      ((check messaging).bind (fun graph => link graph b ports)).isOk) = true := by
  decide +kernel

/-- An independent specification of the expected handlers at each mount.
Each publication takes a fresh snapshot, even for an identical revision. -/
private def sample (save undo : List (String → String)) (changed : List (Nat → String)) :=
  let run := fun handlers => (StdLib.dispatch handlers "A").getD "missing"
  let send := fun revision => StdLib.publish changed revision
  String.intercalate " " ([run save, run undo] ++ send 7 ++ send 7)

private def frames : List String :=
  let localSave := fun doc => "local-" ++ doc
  let cloudSave := fun doc => "cloud-" ++ doc
  let revert := fun doc => "undo-" ++ doc
  let audit := fun (n : Nat) => "audit-" ++ toString n
  let refresh := fun (n : Nat) => "refresh-" ++ toString n
  let mounted := sample [cloudSave, localSave] [revert] [refresh, audit]
  [mounted, sample [localSave] [] [audit], mounted, sample [] [] []]

def main : IO Unit := do
  IO.FS.writeFile ".lake/messaging.frames" (String.join (frames.map (· ++ "\n")))
  let graph ← IO.ofExcept (check messaging)
  let ts ← IO.ofExcept (TypeScript.build
    { TypeScript.tiny with operations := "../tiny/platform" } graph ports)
  let rust := Rust.generate (← IO.ofExcept (link graph rustBackend ports))
  let elm := Elm.generate (← IO.ofExcept (link graph elmBackend ports))
  IO.FS.writeFile ".lake/messaging.ts" (ts.replace "from Workspace.lean." "from GenerateMessaging.lean.")
  IO.FS.writeFile ".lake/messaging.inc" rust
  IO.FS.writeFile ".lake/Generated.elm" elm
