import PlanktonPrelude

namespace Plankton.StdLib

/-- One ordered listener snapshot per topic. Publishing is an explicit host action. -/
def eventBus (topics : List (String × String)) : Program :=
  topics.map fun (name, listener) => (name, .fold listener (.portable Prelude.collect))

variable {α β : Type}

/-- Apply one publication to the effective listener snapshot in order. -/
def publish (listeners : List (α → β)) (event : α) : List β :=
  (Prelude.collect.eval listeners : List (α → β)).map (· event)

theorem publish_append (xs ys : List (α → β)) (x : α) :
    publish (xs ++ ys) x = publish xs x ++ publish ys x := List.map_append

theorem publish_count (listeners : List (α → β)) (x : α) :
    (publish listeners x).length = listeners.length := List.length_map (fun f : α → β => f x)

end Plankton.StdLib
