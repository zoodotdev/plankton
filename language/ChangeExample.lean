import Change

open Plankton Plankton.Change

namespace Sidebar

/-- The editor and outline both capture the document. The outline's panel
wins the keyed position while its owner is present. -/
def editor : List (Entry String) :=
  [.owner ⟨"editor", ["paper"]⟩,
   .contribution (0, "panels", ⟨.normal, some "side", "Help"⟩)]

def outline : List (Entry String) :=
  [.owner ⟨"outline", ["paper"]⟩,
   .contribution (1, "panels", ⟨.high, some "side", "Headings"⟩)]

def mount := step empty (.ok [⟨0, 0, editor ++ outline⟩])
def removeOutline : Splice (Entry String) := ⟨2, 2, []⟩
def restoreOutline : Splice (Entry String) := ⟨2, 0, outline⟩

def removed := step mount (.ok [removeOutline])
def restored := step removed (.ok [restoreOutline])
def together := step mount (.ok [removeOutline, restoreOutline])
def panels (s : State String) := Independence.aggregation (current s.value) "panels"

#guard panels mount == ["Headings"]
#guard panels removed == ["Help"]
#guard panels restored == ["Headings"]
#guard removed.birth "outline" == none
#guard removed.birth "paper" == some 1

-- Reinserting first temporarily duplicates an occurrence. Only the final
-- draft matters. Without the subsequent deletion this batch is invalid.
example : step mount (.ok [restoreOutline, removeOutline]) = together := by
  apply same_draft
  rfl

example : step mount (.ok [restoreOutline]) = mount :=
  rollback _ _ "duplicate occurrence" rfl

example : step removed (.error "acquisition failed") = removed := rfl

/-- Give both histories two commits. Even identical final entries and
revision numbers cannot justify coalescing across the intermediate gap. -/
theorem boundary_matters :
    let retained := step together (.ok [])
    retained.value = restored.value ∧ retained.revision = restored.revision ∧
    retained.birth "paper" = restored.birth "paper" ∧
    retained.birth "outline" = some 1 ∧ restored.birth "outline" = some 3 :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

def report (label : String) (s : State String) : String :=
  let born := fun k => ((s.birth k).map toString).getD "absent"
  s!"{label} | revision {s.revision} | {panels s} | paper {born "paper"} | outline {born "outline"}"

end Sidebar

open Sidebar in
def main : IO Unit := do
  IO.println (report "Mount" mount)
  IO.println (report "Remove" removed)
  IO.println (report "Failed restore" (step removed (.error "acquisition failed")))
  IO.println (report "Restore" restored)
  IO.println (report "One batch + empty commit" (step together (.ok [])))
