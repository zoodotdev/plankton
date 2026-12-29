import Incremental
import ChangeExample

namespace Plankton.Incremental.Tests
open Change

private def mounted := (execute init (.ok [⟨0, 0, Sidebar.editor ++ Sidebar.outline⟩])).1
private def removed := execute mounted (.ok [Sidebar.removeOutline])

#guard mounted.read "panels" == ["Headings"]
#guard removed.1.read "panels" == ["Help"]
#guard removed.1.birth "outline" == none
#guard removed.1.birth "paper" == some 1
#guard removed.2.facets == ["panels"]
#guard (execute removed.1 (.ok [Sidebar.restoreOutline])).1.birth "outline" == some 3

-- No intermediate publication, even with a temporarily duplicated handle.
private def swap := execute mounted (.ok [Sidebar.restoreOutline, Sidebar.removeOutline])
#guard swap.1.birth "outline" == some 1
#guard swap.2.facets == ["panels"]
#guard swap.1.revision == 2

private def rejected (b : Batch String) :=
  let (c, work) := execute mounted b
  c.revision == 1 && c.birth "outline" == some 1 && c.read "panels" == ["Headings"] &&
    work.facets.isEmpty && work.owners.isEmpty

#guard rejected (.error "host failure")
#guard rejected (.ok [Sidebar.restoreOutline])

-- Moving a contribution must also empty the old bucket. A capture-only
-- edit must update the dependency, even if the owner's name is unchanged.
private def moved := execute removed.1 (.ok [
  ⟨1, 1, [.contribution (0, "help", ⟨.normal, none, "Help"⟩)]⟩])
#guard moved.1.facets.size == 1 && moved.1.read "panels" == [] && moved.1.read "help" == ["Help"]
#guard moved.2.owners.isEmpty && moved.2.facets.length == 2
private def recaptured := execute moved.1 (.ok [⟨0, 1, [.owner ⟨"editor", ["file"]⟩]⟩])
#guard recaptured.2.facets.isEmpty
#guard recaptured.1.birth "editor" == some 1 && recaptured.1.birth "paper" == none
#guard recaptured.1.birth "file" == some 4
#guard (execute recaptured.1 (.ok [])).1.revision == 5

end Plankton.Incremental.Tests
