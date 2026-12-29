import Incremental

open Plankton Plankton.Change Plankton.Incremental

namespace Bench

-- A fixed set of tokens gives the eager baseline its worklist for free.
def width := 64
def perToken := 4
def rounds := 64
def keys := (List.range width).map toString
def everything : Work := ⟨keys, keys⟩

def node (i : Nat) : Entry Nat := .owner ⟨toString i, []⟩
def row (i value : Nat) : Entry Nat :=
  .contribution (i, toString (i / perToken), ⟨.normal, none, value⟩)
def graph (seed : Nat) :=
  (List.range width).map node ++
  (List.range (width * perToken)).map (fun i => row i (i + seed))

def start := (execute init (.ok [⟨0, 0, graph 0⟩])).1

def patch (i : Nat) : Splice (Entry Nat) :=
  ⟨width + i, 1, [row i (10000 + i)]⟩

def workloads : List (String × (Nat → List (Splice (Entry Nat)))) := [
  ("one facet", fun i => [patch (i * perToken)]),
  ("four edits, same facet", fun i => (List.range perToken).map fun j => patch (i * perToken + j)),
  ("swap adjacent owners", fun i =>
    let k := 2 * (i % (width / 2))
    let pair := [node k, node (k + 1)]
    [⟨k, 2, if i < width / 2 then pair.reverse else pair⟩]),
  ("empty commit", fun _ => []),
  ("replace all", fun i => [⟨0, width * (1 + perToken), graph (i + 1)⟩])
]

-- Both paths perform the same uniqueness check and use the same bucket
-- implementation. The eager path does no dirty tracking.
def eager (s : Cache Nat) (b : Batch Nat) : Cache Nat × Work :=
  match stage s.tape b with
  | .error _ => (s, {})
  | .ok t => (commit s t everything, everything)

abbrev Runner := Cache Nat → Batch Nat → Cache Nat × Work

def measure (run : Runner) (log : List (Batch Nat)) (s : Cache Nat) := do
  let t ← IO.monoNanosNow
  let mut state := s
  let mut facets := 0
  let mut owners := 0
  for b in log do
    let (next, w) := run state b
    facets := facets + w.facets.length
    owners := owners + w.owners.length
    state := next
  let elapsed := (← IO.monoNanosNow) - t
  return (state, facets, owners, elapsed / 1000)

def run : IO Unit := do
  IO.println s!"{rounds} commits per case, {width} owners and {width} facets × {perToken} inputs"
  for (label, changes) in workloads do
    let log := (List.range rounds).map fun i => Except.ok (changes i)
    let mut times := #[]
    let mut baseline := #[]
    for trial in [:5] do
      let (left, right) := if trial % 2 == 0 then (execute, eager) else (eager, execute)
      let firstRun ← measure left log start
      let secondRun ← measure right log start
      let ((a, af, ao, atime), (b, bf, bo, btime)) :=
        if trial % 2 == 0 then (firstRun, secondRun) else (secondRun, firstRun)
      unless a.revision == rounds + 1 && b.revision == a.revision &&
        keys.all (fun k => a.read k == b.read k && a.birth k == b.birth k) do
        throw (IO.userError s!"{label} disagreed with eager evaluation")
      times := times.push atime
      baseline := baseline.push btime
      if trial == 4 then
        IO.println s!"{label} | facet updates {af}/{bf} | owner updates {ao}/{bo} | median µs {(times.qsort (· < ·))[2]!}/{(baseline.qsort (· < ·))[2]!}"

end Bench

def main := Bench.run
