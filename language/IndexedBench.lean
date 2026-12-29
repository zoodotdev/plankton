import Adaptive

open Plankton Plankton.Change

namespace Scaling

-- One owner and four contributions per block. Widths are even.
def block (i : Nat) : List (Entry Nat) :=
  .owner ⟨toString i, []⟩ :: (List.range 4).map fun j =>
    .contribution (4*i+j, toString i, ⟨.normal, none, j⟩)

def update (i value : Nat) : Batch Nat :=
  .ok [⟨5*i+1, 1, [.contribution (4*i, toString i, ⟨.normal, none, value⟩)]⟩]

def rounds := 24

def workloads (n : Nat) : List (String × (Nat → Batch Nat)) :=
  let mid := n / 2
  let sizes := if n == 256 then [1, 4, 16, 64].map (fun size =>
    (s!"replace {size} blocks", fun j =>
      let inserted := (List.range size).flatMap fun offset =>
        let i := mid + offset
        Entry.owner ⟨toString i, []⟩ :: (List.range 4).map fun x =>
          Entry.contribution (4*i+x, toString i, ⟨.normal, none, 100+j+x⟩)
      Except.ok [Splice.mk (5*mid) (5*size) inserted])) else []
  [("near", fun j => update (mid + j % 2) (100 + j)),
   ("remove/restore", fun j =>
      if j % 2 == 0 then .ok [⟨5*mid, 5, []⟩] else .ok [⟨5*mid, 0, block mid⟩]),
   ("jump", fun j => update (if j % 2 == 0 then 0 else n-1) (100 + j))] ++ sizes

-- Retain the starting version, time only execution of the prebuilt log.
def measure {σ : Type} (run : σ → List (Batch Nat) → σ) (s : σ) (log : List (Batch Nat)) := do
  let t ← IO.monoNanosNow
  let result := run s log
  let elapsed := (← IO.monoNanosNow) - t
  return (result, elapsed / 1000)

def check (n : Nat) (a : Indexed.Cache Nat) (b : Incremental.Cache Nat) :=
  a.revision == b.revision && a.revision == rounds + 2 &&
  rows (Indexed.entries a.pos) == rows b.tape.entries &&
  (List.range n).all fun i => a.read (toString i) == b.read (toString i) &&
    a.birth (toString i) == b.birth (toString i)

def setup (n : Nat) : List (Batch Nat) := [.ok [⟨0, 0, (List.range n).flatMap block⟩],
    .ok [⟨5*(n / 2), 0, []⟩]]

def trial (n : Nat) : IO Unit := do
  let indexed := Indexed.interpret {} (setup n)
  let scanning := Incremental.interpret Incremental.init (setup n)
  for (label, editAt) in workloads n do
    let log := (List.range rounds).map editAt
    let mut fast := #[]
    let mut base := #[]
    for r in [:3] do
      let ((a, ta), (b, tb)) ← if r % 2 == 0 then do
        let x ← measure Indexed.interpret indexed log
        let y ← measure Incremental.interpret scanning log
        pure (x,y)
      else do
        let y ← measure Incremental.interpret scanning log
        let x ← measure Indexed.interpret indexed log
        pure (x,y)
      unless check n a b do throw (IO.userError s!"disagreement for {label} at {n}")
      fast := fast.push ta
      base := base.push tb
    IO.println s!"{5*n} entries | {label} | {(fast.qsort (· < ·))[1]!} / {(base.qsort (· < ·))[1]!} µs"

-- Rotate timing order. All paths retain their starting version, with
-- setup and verification outside the timer and adaptive promotion inside.
def compareStores (n : Nat) : IO Unit := do
  let cursor := Indexed.interpret {} (setup n)
  let tree := Measured.interpret {} (setup n)
  let adaptive := Adaptive.interpret {} (setup n)
  let mixed := ("jump then near", fun j => update (if j < 2 then j * (n-1) else n / 2 + j % 2) (100 + j))
  for (label, editAt) in workloads n ++ [mixed] do
    let log := (List.range rounds).map editAt
    let mut trees := #[]
    let mut cursors := #[]
    let mut hybrids := #[]
    for r in [:9] do
      let tm := measure Measured.interpret tree log
      let cm := measure Indexed.interpret cursor log
      let am := measure Adaptive.interpret adaptive log
      let ((a, ta), (b, tb), (c, tc)) ← match r % 3 with
        | 0 => do
          let x ← tm
          let y ← cm
          let z ← am
          pure (x,y,z)
        | 1 => do
          let y ← cm
          let z ← am
          let x ← tm
          pure (x,y,z)
        | _ => do
          let z ← am
          let x ← tm
          let y ← cm
          pure (x,y,z)
      let xs := Measured.entries a.pos
      let ys := Indexed.entries b.pos
      let zs := Adaptive.entries c.pos
      let demands := fun (entries : List (Entry Nat)) => (roots entries).map (fun d => (d.owner,d.captures))
      unless a.revision == rounds + 2 && a.revision == b.revision && c.revision == b.revision &&
          rows xs == rows ys && rows zs == rows ys &&
          demands xs == demands ys && demands zs == demands ys &&
          (List.range n).all (fun i =>
            let k := toString i
            a.read k == b.read k && c.read k == b.read k &&
            a.birth k == b.birth k && c.birth k == b.birth k) do
        throw (IO.userError s!"store disagreement for {label} at {n}")
      trees := trees.push ta
      cursors := cursors.push tb
      hybrids := hybrids.push tc
    let median := fun (times : Array Nat) => (times.qsort (· < ·))[4]!
    IO.println s!"{5*n} entries | {label} | {median trees} / {median cursors} / {median hybrids} µs"

end Scaling

-- Shared benchmark dimensions: one owner and four inputs per block.
-- Retain the mounted version and run each prebuilt log from it.
def nativeComparison : IO Unit := do
  for n in [64,256,1024] do
    let s := Adaptive.interpret {} [.ok [⟨0,0,(List.range n).flatMap Scaling.block⟩]]
    for mode in ["near","jump","front","middle","grow","shrink"] do
      let resize := mode == "front" || mode == "middle"
      let offset := if mode == "front" then 0 else 5*n/2
      let log := (List.range 128).map fun j =>
        if mode == "grow" then
          Except.ok [Splice.mk 1 0 [Entry.contribution (4*(n+j),toString (n+j),⟨.normal,none,100+j⟩)]]
        else if mode == "shrink" then Except.ok [Splice.mk 0 1 []]
        else if resize then
          let insert := if j%2 == 0 then [Entry.contribution (4*n, "0", ⟨.normal,none,100+j⟩)] else []
          Except.ok [Splice.mk offset (j%2) insert]
        else Scaling.update (j%2 * (if mode == "jump" then n-1 else 1)) (j+100)
      let mut times := #[]
      for i in [:11] do
        let (result,elapsed) ← Scaling.measure Adaptive.interpret s log
        if i ≥ 2 then times := times.push elapsed
        let expected := match mode with
          | "grow" => result.read (toString (n+127)) == [227] && result.read "0" == [0,1,2,3]
          | "shrink" => result.read "0" == [] && result.read "25" == [2,3]
          | _ => if resize then result.read "0" == [0,1,2,3]
            else result.read "0" == [226,1,2,3] &&
              result.read (toString (if mode == "jump" then n-1 else 1)) == [227,1,2,3]
        unless result.revision == 129 && expected && s.read "0" == [0,1,2,3] do
          throw (IO.userError "Lean result mismatch")
      IO.println s!"Lean {5*n} {mode} {(times.qsort (· < ·))[4]!}"

def main (args : List String) : IO Unit := do
  if args == ["--native"] then nativeComparison
  else if args == ["--tree"] then
    IO.println s!"{Scaling.rounds} commits, median of nine, tree / cursor / adaptive"
    for width in [16,64,256] do Scaling.compareStores width
  else
    IO.println s!"{Scaling.rounds} commits, median of three, indexed / scanning"
    for width in [16,64,256] do Scaling.trial width
