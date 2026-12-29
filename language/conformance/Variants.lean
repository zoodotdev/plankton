import TypeScriptPlatforms

open Plankton

/-- Exercise all the other choices without changing the backend or application. -/
private def alternate : Profile where
  name := "Captured"
  storage := .resources .captured
  ownership := .resident
  schedule := .refresh .republish .collect

def main : IO Unit := do
  let variants : List (String × Profile) := [
    (".lake/sync-variant", alternate),
    (".lake", ⟨"Startup reads", .package .atStartup, .resident, .tracked, rfl⟩),
    (".lake", ⟨"Retain equal versions", .versions .onChange, .unowned, .sample, rfl⟩)]
  for (dir, profile) in variants do
    IO.FS.createDirAll dir
    for (file, source) in ← IO.ofExcept (TypeScript.generatePlatform profile) do
      IO.FS.writeFile (dir ++ "/" ++ file) source
