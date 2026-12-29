import NativeScopes
import WorkspaceHosts
import Elm
import Rust
import TypeScript
import Diagram

open Plankton

private def report (b : Backend) (host : Adapter) : IO Unit := do
  let graph ← IO.ofExcept (check workspace)
  let linked ← IO.ofExcept (link graph b host)
  let strong ← IO.ofExcept (check (subscribeAll workspace))
  let result := match link strong b host with
    | .ok _ => "supported"
    | .error reason => reason
  IO.println s!"{b.platform.name} → {b.target.label} — linked {linked.ports.length} operations and {host.requires.length} exports"
  let ops := (Machine.required b.platform.mode).filter fun op =>
    op != .start || b.platform.guarantees.contains .subscription
  let labels := ops.map fun op => match op with
    | .create => "create"
    | .publish => "publish"
    | .start => "start"
    | .release => "release"
  IO.println ("  instructions  " ++ String.intercalate " " labels)
  IO.println s!"  ∿!  {result}"

def main (args : List String) : IO Unit := do
  let (commands, program) := match args with
    | [cmd, "--shared"] => ([cmd], sharedWorkspace)
    | [cmd, "--subscription"] => ([cmd], subscribeAll workspace)
    | _ => (args, workspace)
  let graph ← IO.ofExcept (check program)
  let scopedHost := if args.contains "--shared" then Workspace.sharedAdapter else Workspace.scopedAdapter
  match commands with
  | ["rust-scoped"] => IO.print (NativeScopes.rust (← IO.ofExcept (link graph rustScoped scopedHost)))
  | ["elm-scoped"] => IO.print (NativeScopes.elm (← IO.ofExcept (link graph elmScoped scopedHost)))
  | ["rust"] => IO.print (Rust.generate (← IO.ofExcept (link graph rustBackend Workspace.adapter)))
  | ["elm"] => IO.print (Elm.generate (← IO.ofExcept (link graph elmBackend Workspace.elmAdapter)))
  | ["ts"] => IO.print (← IO.ofExcept (TypeScript.build TypeScript.preact graph Workspace.adapter))
  | ["ts-tiny"] => IO.print (← IO.ofExcept (TypeScript.build TypeScript.tiny graph Workspace.adapter))
  | ["ts-tracked"] => IO.print (← IO.ofExcept (TypeScript.build
      { TypeScript.runtime trackedProfile with host := "../host" } graph Workspace.adapter))
  | ["ts-sampled"] => IO.print (← IO.ofExcept (TypeScript.build
      (TypeScript.runtime sampledProfile) graph Workspace.sampledAdapter))
  | ["ts-snapshot"] => IO.print (← IO.ofExcept (TypeScript.build TypeScript.snapshots graph Workspace.snapshotAdapter))
  | ["ts-scoped"] => IO.print (← IO.ofExcept (TypeScript.build
      (TypeScript.runtime scopedProfile) graph scopedHost))
  | ["ts-refresh"] => IO.print (← IO.ofExcept (TypeScript.build
      (TypeScript.runtime refreshProfile) graph scopedHost))
  | ["matrix"] =>
    for (store, b) in [("package", Backing.package .captured), ("resources", .resources .live),
        ("versions", .versions .everyWrite)] do
      for (owner, o) in [("unowned", Ownership.unowned), ("resident", .resident), ("scoped", .scoped)] do
        for (scheduler, s) in [("tracked", Scheduling.tracked), ("refresh", .refresh .quiet .failFast),
            ("republish", .refresh .republish .collect), ("sample", .sample)] do
          let name := store ++ " × " ++ owner ++ " × " ++ scheduler
          match compose name b o s with
          | .ok _ => IO.println (name ++ " — supported")
          | .error reason => IO.println (name ++ " — " ++ reason)
  | ["platforms"] =>
    if args.contains "--shared" then
      for b in [preactBackend, tinyBackend, trackedBackend, sampledBackend, snapshotBackend,
          scopedBackend, refreshBackend, rustBackend, elmBackend, rustScoped, elmScoped] do
        match link graph b Workspace.sharedAdapter with
        | .ok _ => IO.println s!"{b.platform.name} → linked"
        | .error reason => IO.println reason
      return

    report preactBackend Workspace.adapter
    report tinyBackend Workspace.adapter
    report trackedBackend Workspace.adapter
    report sampledBackend Workspace.sampledAdapter
    report snapshotBackend Workspace.snapshotAdapter
    report scopedBackend Workspace.scopedAdapter
    report refreshBackend Workspace.scopedAdapter
    report rustBackend Workspace.adapter
    report elmBackend Workspace.elmAdapter
    report rustScoped Workspace.scopedAdapter
    report elmScoped Workspace.scopedAdapter
  | ["requirements"] =>
    for (n,d) in graph.declarations do
      unless d.needs.isEmpty do
        IO.println (n ++ " — " ++ String.intercalate ", " (d.needs.eraseDups.map Capability.label))
  | ["interface"] => IO.println (Interface.describe (← IO.ofExcept (Interface.infer graph)))
  | ["json"] => IO.println (Lean.toJson graph).pretty
  | ["diagram"] => IO.println (Diagram.generate graph)
  | _ => throw (IO.userError "choose ts, ts-tiny, ts-tracked, ts-sampled, ts-snapshot, ts-scoped, ts-refresh, rust, elm, rust-scoped, elm-scoped, matrix, platforms, requirements, interface, json or diagram")
