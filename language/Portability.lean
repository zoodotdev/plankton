import Link

open Plankton
namespace Portability

-- Neither an application entry point nor any particular target is assumed.
private def readings := plankton% {
  Σ samples : Reading → Total via sum
  ⚙ meter : Meter := connect() ∿! log(samples) []
}

example : readings = plankton% {
  facet samples : Reading -> Total via sum
  factory meter : Meter := connect() ~! log(samples) []
} := rfl

example : requirements readings = [.facets, .owners, .observation, .subscription] := by
  decide +kernel

private def driver : Adapter :=
  { requires := [], provides := [
      ("sum", .combine "Reading" "Total"), ("connect", .acquire [] "Meter"),
      ("log", .observe "Meter" ["Total"])] }

private def runs (b : Backend) := ((check readings).bind (link · b driver)).isOk

-- Both backends emit TypeScript, only one can deliver subscriptions.
example : preactBackend.target = snapshotBackend.target := rfl
example : runs preactBackend = true := by decide +kernel
example : runs snapshotBackend = false := by decide +kernel
example : runs tinyBackend = true := by decide +kernel
example : runs trackedBackend = true := by decide +kernel
example : runs sampledBackend = false := by decide +kernel
example : runs rustBackend = true := by decide +kernel
example : runs elmBackend = false := by decide +kernel

private def simple := plankton% {
  Σ samples : Reading → Total via sum
  ≡ batch [samples ← read]
}
example : requirements simple = [.facets] := by decide +kernel
example : subscribeAll simple = simple := rfl

-- A nested binding must retain both requirements, even without a watcher.
private def prioritized := plankton% {
  Σ samples : Reading → Total via sum
  ⊔ sensor [samples ← read @high #"primary"]
}
example : missing (platform% "Registry only" using .snapshot [.registry Laws.atomic]) prioritized =
    ["samples needs facet aggregation", "sensor needs facet aggregation",
     "sensor needs precedence", "sensor needs binding keys"] := by
  decide +kernel

end Portability
