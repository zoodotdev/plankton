import LocalEquivalence

namespace Plankton.Local.Tests
open Laws

def editor : Demand := ⟨"editor",["paper"]⟩
def outline : Demand := ⟨"outline",["paper"]⟩
def help : Item String := (0, ⟨.normal, some "side", "Help"⟩)
def headings : Item String := (1, ⟨.high, some "side", "Headings"⟩)
def search : Item String := (2, ⟨.normal, none, "Search"⟩)

def mount : Patch String where
  names := ["panels","commands"]
  edits k := if k = "panels" then [⟨0,0,[help,headings]⟩] else [⟨0,0,[search]⟩]
  owners := some (graph [editor,outline])

def removeOutline : Patch String where
  names := ["panels"]
  edits _ := [⟨1,1,[]⟩]
  owners := some (graph [editor])

def mounted := step empty (.ok mount)
def removed := step mounted (.ok removeOutline)

#guard mounted.value.layout.read "panels" == ["Headings"]
#guard removed.value.layout.read "panels" == ["Help"]
#guard removed.value.layout.read "commands" == ["Search"]
#guard removed.birth "paper" == some 1
#guard removed.birth "outline" == none
#guard removed.value.layout.bind 0 == some ("panels",help.2)
#guard removed.value.layout.bind 1 == none

-- Cross-facet uniqueness is tested only at publication. A move is legal,
-- while copying the handle into commands cancels the simultaneous release.
def copyOnly : Patch String where
  names := ["commands"]
  edits _ := [⟨0,0,[help]⟩]
  owners := some (graph [])

def rejected := step removed (.ok copyOnly)
#guard rejected.revision == 2
#guard rejected.birth "paper" == some 1
#guard rejected.value.layout.read "commands" == ["Search"]
#guard (step removed (.error "host")).revision == 2

def move : Patch String where
  names := ["commands","panels"]
  edits k := if k = "panels" then [⟨0,1,[]⟩] else [⟨0,0,[help]⟩]

def moved := step removed (.ok move)
#guard moved.revision == 3
#guard moved.value.layout.read "panels" == []
#guard moved.value.layout.read "commands" == ["Help","Search"]
#guard moved.value.layout.bind 0 == some ("commands",help.2)

def gap := step moved (.ok { owners := some (graph []) })
#guard gap.birth "paper" == none
#guard (step gap (.ok { owners := some (graph [editor]) })).birth "paper" == some 5

example : graph [editor,outline] = graph [outline,editor] :=
  Quot.sound (List.Perm.swap _ _ _)

end Plankton.Local.Tests
