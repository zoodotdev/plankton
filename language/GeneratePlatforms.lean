import TypeScriptPlatforms
open Plankton

def main : IO Unit := do
  for (dir, profile) in [("", preactProfile), ("snapshot/", snapshotProfile), ("tiny/", pulseProfile),
      ("tracked/", trackedProfile), ("sampled/", sampledProfile),
      ("scoped/", scopedProfile), ("refresh/", refreshProfile)] do
    IO.FS.createDirAll (".lake/platforms/" ++ dir)
    for (file, source) in ← IO.ofExcept (TypeScript.generatePlatform profile) do
      IO.FS.writeFile (".lake/platforms/" ++ dir ++ file) source
      IO.println (dir ++ file)
