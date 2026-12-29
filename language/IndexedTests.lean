import Indexed
import ChangeExample

namespace Plankton.Indexed.Tests
open Change

private def mounted := interpret {} [.ok [⟨0, 0, Sidebar.editor ++ Sidebar.outline⟩]]
private def removed := (execute mounted (.ok [Sidebar.removeOutline])).1
private def restored := (execute removed (.ok [Sidebar.restoreOutline])).1

-- Publish two independent branches from the same immutable cursor.
private def retained := (execute mounted (.ok [Sidebar.restoreOutline, Sidebar.removeOutline])).1
#guard retained.read "panels" == ["Headings"] && retained.birth "outline" == some 1
#guard restored.read "panels" == ["Headings"] && restored.birth "outline" == some 3
#guard removed.read "panels" == ["Help"] && removed.birth "outline" == none
#guard removed.birth "paper" == some 1 && mounted.revision == 1

-- Handle 0 is on the left when its duplicate is inserted on the right.
private def collision := execute removed (.ok [⟨100,0,Sidebar.editor⟩])
#guard collision.1.revision == 2 && collision.2.facets.isEmpty
#guard collision.1.read "panels" == ["Help"]
#guard (execute restored (.error "host")).1.revision == 3

private def item (i : Nat) : Entry Nat := .contribution (i, "items", ⟨.normal, none, i⟩)
private def sequence := interpret {} [.ok [⟨0,0,[item 0, item 1, item 2, item 3]⟩]]
private def middle := (execute sequence (.ok [⟨2,0,[item 4]⟩])).1
#guard middle.read "items" == [0,1,4,2,3]
#guard sequence.read "items" == [0,1,2,3]

-- Seek in both directions, overshoot the end, and resolve a transient
-- duplicate before validating the draft. The retained version stays readable.
private def moved := (execute middle (.ok [
  ⟨99,0,[item 0]⟩, ⟨0,1,[]⟩, ⟨2,99,[item 5]⟩])).1
#guard moved.read "items" == [1,4,5]
#guard (execute middle (.ok [⟨0, 99, []⟩])).1.read "items" == []
#guard (execute moved (.ok [])).1.revision == 4

-- Two demands pin the same key, one via capture. Removing just the
-- direct demand leaves the original birth stamp.
private def pinned : Cache Nat := interpret {} [
  .ok [⟨0,0,[.owner ⟨"doc",[]⟩, .owner ⟨"view",["doc"]⟩]⟩],
  .ok [⟨0,1,[]⟩]]
#guard pinned.birth "doc" == some 1
private def changed := (execute pinned (.ok [⟨0,1,[.owner ⟨"view",["other"]⟩]⟩])).1
#guard changed.birth "doc" == none && changed.birth "view" == some 1
#guard changed.birth "other" == some 3

end Plankton.Indexed.Tests
