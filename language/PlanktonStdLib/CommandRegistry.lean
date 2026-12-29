import PlanktonPrelude

namespace Plankton.StdLib

/-- Each name has its own handler type and independent optional winner. -/
def commandRegistry (commands : List (String × String)) : Program :=
  commands.map fun (name, handler) => (name, .fold handler (.portable Prelude.first))

variable {α β : Type}

/-- Reference semantics on effective contributions, after priority and key selection. -/
def dispatch (handlers : List (α → β)) (input : α) : Option β :=
  (Prelude.first.eval handlers : Option (α → β)).map (· input)

theorem dispatch_missing (x : α) : dispatch ([] : List (α → β)) x = none := rfl

theorem dispatch_winner (handler : α → β) (rest : List (α → β)) (x : α) :
    dispatch (handler :: rest) x = some (handler x) := rfl

end Plankton.StdLib
