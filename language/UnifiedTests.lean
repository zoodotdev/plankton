import Unified

namespace Plankton.Unified.Tests

-- Each tool captures a shared connection (10), which captures transport (11).
-- Tool 4 conflicts with the default handle and tool 5 fails host validation.
private def site : Site Nat where
  graph := ⟨id, fun _ => false, fun _ => .factory, fun _ => [], fun _ => []⟩
  children _ := []
  fuel := 12
  initial _ := {}
  pre := .done (.ok [])
  active := []
  frames := []
  resources x := [x]
  captures := [(1,10),(2,10),(3,10),(4,10),(5,10),(10,11),(6,6)]
  emit x := [(if x == 4 then 1 else x, "keys",
    ⟨if x == 2 then .high else .normal, some "Escape", x⟩)]
  accept defs := !defs.contains 5

private def atLog (changes : List (List Nat)) := run site (fast site [] changes)
private def view (changes : List (List Nat)) := cached (atLog changes).log
private def stop (changes : List (List Nat)) (roots : List Nat) :=
  cleanup (atLog changes) (prepare site (full site roots))

#guard (view [[1,2]]).2.2.1 "keys" == [2]
#guard ((view [[1,2]]).2.1 1).map (fun r => r.2.value) == some 1
#guard (view [[1,2],[1]]).2.2.1 "keys" == [1]
#guard stop [[1]] [3] == [1]
#guard (view [[1],[3]]).2.2.2 "10" == some 1
#guard (view [[1],[],[3]]).2.2.2 "10" == some 3
#guard stop [[1]] [] == [1,10,11]
#guard stop [[1]] [1,4] == [4]
#guard stop [[1]] [5] == [5]
#guard stop [[1]] [6] == []
#guard (view [[1],[1,4],[5],[6]]).1 == 1

end Plankton.Unified.Tests
