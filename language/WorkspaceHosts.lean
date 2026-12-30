import Link
import Workspace

open Plankton

namespace Workspace

section
open scoped Plankton.Syntax

def adapter : Adapter := adapter% {
  requires [≡ app, ≡ quiet, ≡ loud, ⊔ sidebar, ★ editing : Document]
  offers [
    acquire openDoc() → Document,
    acquire attach(Document) → View,
    source page(View) → Panel,
    source headings(View) → Panel,
    source help() → Panel,
    observe paint(View, List<Panel>)
  ]
}

end

-- The Elm driver also inspects the outline mount and calls the editor watcher.
def elmAdapter : Adapter := { adapter with
  requires := adapter.requires ++ [("outline", .owner "View"), ("editor", .watcher "View" "paint")] }

def scopedAdapter : Adapter := { adapter with
  requires := adapter.requires ++ [("paper", .owner "Document")] }

def snapshotAdapter : Adapter := { adapter with
  requires := adapter.requires ++ [("paper", .owner "Document"), ("editor", .watcher "View" "paint")] }

def accepts (b : Backend) (a : Adapter) (program := workspace) : Bool :=
  ((check program).bind (fun graph => link graph b a)).isOk

theorem portable : Portable workspace := (portable_iff _).2 (by decide +kernel)
theorem typescriptLive : accepts preactBackend adapter = true := by decide +kernel
theorem tsSnapshotLive : accepts snapshotBackend snapshotAdapter = true := by decide +kernel
theorem tsSnapshotOnly : accepts snapshotBackend snapshotAdapter (subscribeAll workspace) = false := by decide +kernel
theorem tinyLive : accepts tinyBackend adapter = true := by decide +kernel
theorem tinySubscription : accepts tinyBackend adapter (subscribeAll workspace) = true := by decide +kernel
def sampledAdapter : Adapter := { adapter with
  requires := adapter.requires ++ [("editor", .watcher "View" "paint")] }

theorem trackedLive : accepts trackedBackend adapter = true := by decide +kernel
theorem trackedSubscription : accepts trackedBackend adapter (subscribeAll workspace) = true := by decide +kernel
theorem sampledLive : accepts sampledBackend sampledAdapter = true := by decide +kernel
theorem sampledOnly : accepts sampledBackend sampledAdapter (subscribeAll workspace) = false := by decide +kernel
theorem scopedLive : accepts scopedBackend scopedAdapter = true := by decide +kernel
theorem refreshLive : accepts refreshBackend scopedAdapter = true := by decide +kernel
theorem scopedSubscriptions : accepts scopedBackend scopedAdapter (subscribeAll workspace) = true := by decide +kernel
theorem refreshSubscriptions : accepts refreshBackend scopedAdapter (subscribeAll workspace) = true := by decide +kernel
theorem rustLive : accepts rustBackend adapter = true := by decide +kernel
theorem elmLive : accepts elmBackend elmAdapter = true := by decide +kernel
theorem typescriptSubscription : accepts preactBackend adapter (subscribeAll workspace) = true := by decide +kernel
theorem rustSubscription : accepts rustBackend adapter (subscribeAll workspace) = true := by decide +kernel
theorem elmSnapshotOnly : accepts elmBackend elmAdapter (subscribeAll workspace) = false := by decide +kernel

-- Counterexamples exercise both directions of the boundary.
#guard !accepts rustBackend { adapter with provides := adapter.provides.filter (·.1 != "help") }
#guard !accepts preactBackend { adapter with provides := adapter.provides.map fun
  | ("attach", _) => ("attach", .acquire ["Panel"] "View")
  | op => op }
#guard !accepts elmBackend { adapter with provides := adapter.provides.map fun
  | ("paint", _) => ("paint", .observe "View" ["Panel"])
  | op => op }
#guard !accepts rustBackend { adapter with provides := ("help", .source none "Panel") :: adapter.provides }
#guard !accepts elmBackend { adapter with requires := [("sidebar", .group)] }
#guard !accepts elmBackend { adapter with requires := [("editor", .watcher "View" "repaint")] }

open scoped Plankton.Syntax in
def sharedAdapter : Adapter := adapter% {
  requires [≡ app, ⊔ sidebar, ⚙ paper : Document]
  offers [
    acquire openDoc() → Document,
    acquire attach(Document) → View,
    source page(View) → Panel,
    source headings(View) → Panel,
    observe paint(View, List<Panel>),
    lease connect(Document),
    lease display(View)
  ]
}

theorem sharedRust : accepts rustScoped sharedAdapter sharedWorkspace = true := by decide +kernel
theorem sharedElm : accepts elmScoped sharedAdapter sharedWorkspace = true := by decide +kernel
theorem sharedSignals : accepts scopedBackend sharedAdapter sharedWorkspace = true := by decide +kernel
theorem sharedRefresh : accepts refreshBackend sharedAdapter sharedWorkspace = true := by decide +kernel
#guard !accepts trackedBackend sharedAdapter sharedWorkspace
#guard !accepts scopedBackend {sharedAdapter with provides := sharedAdapter.provides.dropLast} sharedWorkspace
#guard !accepts scopedBackend {sharedAdapter with provides := sharedAdapter.provides.dropLast ++
  [("display", .lease "Document")]} sharedWorkspace

-- A lease can be required even when there are no watchers.
private def onlyLease := scopedFixture (plankton% { ⚙ paper : Document := openDoc() [] })
example : requirements onlyLease = [.owners, .sharing] := by decide +kernel
#guard missing preactSignals onlyLease == ["paper needs shared resources across scopes"]
#guard missing rustSignals onlyLease == ["paper needs shared resources across scopes"]
#guard missing elmSnapshots onlyLease == ["paper needs shared resources across scopes"]

end Workspace
