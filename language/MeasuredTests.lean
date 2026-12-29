import Adaptive

namespace Plankton.Measured.Tests
open Change

private def item (id : Nat) : Entry Nat := .contribution (id, "items", ⟨.normal, none, id⟩)
private def mounted : Cache Nat := interpret {} [.ok [⟨0,0,(List.range 8).map item⟩]]

-- These distinct handles share a summary bit. Exact validation must
-- accept both and still reject an actual duplicate across the split.
private def collision := (execute mounted (.ok [⟨99,0,[item 1024]⟩])).1
#guard handleBit 0 == handleBit 1024
#guard collision.revision == 2 && collision.read "items" == List.range 8 ++ [1024]
#guard (execute collision (.ok [⟨9,0,[item 0]⟩])).1.revision == 2

-- Delete across the root, then edit across the new boundary.
private def changed := (execute mounted (.ok [
  ⟨2, 5, [item 8,item 9]⟩, ⟨1, 2, [item 3]⟩])).1
#guard changed.read "items" == [0,3,9,7]
#guard mounted.read "items" == List.range 8
#guard (execute changed (.ok [⟨0, 99, []⟩])).1.read "items" == []

-- Repeated one-sided growth exercises local subtree rebuilding.
private def skew : Cache Nat := interpret {} ((List.range 96).map fun i => .ok [⟨0,0,[item i]⟩])
#guard skew.read "items" == (List.range 96).reverse

private def firstJump : Adaptive.Cache Nat :=
  Adaptive.interpret {} [.ok [⟨0,0,(List.range 96).map item⟩], .ok [⟨95,1,[item 95]⟩]]
private def isTree (c : Adaptive.Cache Nat) := match c.pos with
  | .cursor .. => false
  | .tree _ => true

-- At width 96 the path budget is 21. Each crossing earns 74,
-- so the third covers 191 nodes. A rejected third move earns nothing.
private def credit (c : Adaptive.Cache Nat) := match c.pos with
  | .cursor _ k => some k
  | .tree _ => none
private def start := (Adaptive.execute firstJump (.ok [⟨0,1,[item 0]⟩])).1
#guard credit firstJump == some 74 && credit start == some 148
private def failed := (Adaptive.execute start (.ok [⟨95,1,[item 1]⟩])).1
#guard credit failed == some 148 && failed.revision == 3
private def promoted := (Adaptive.execute failed (.ok [⟨95,1,[item 100]⟩])).1
#guard isTree promoted && promoted.read "items" == List.range 95 ++ [100]
#guard start.read "items" == List.range 96

-- Exact boundary, short locality, resizing and multiple edits end a streak.
#guard Cost.advance 96 148 21 == 0 && Cost.advance 96 148 22 == 149
#guard credit (Adaptive.execute start (.ok [⟨1,1,[item 1]⟩])).1 == some 0
#guard credit (Adaptive.execute start (.ok [⟨999,1,[item 100]⟩])).1 == some 0
#guard credit (Adaptive.execute start (.ok [⟨95,1,[]⟩])).1 == some 0
#guard credit (Adaptive.execute start (.ok [⟨95,1,[item 95]⟩,⟨0,1,[item 0]⟩])).1 == some 0

end Plankton.Measured.Tests
