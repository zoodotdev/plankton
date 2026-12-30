import TypeScriptRuntime
import ResourceOrder
import PersistentCleanup
open Plankton.TypeScript Plankton.RuntimeIR

open Plankton.Machine

open Plankton.Lifecycle

private def choose : Acquisition → Code
  | .create => .exit "create()"
  | .reuse => .exit "current"
  | .reject => .raise "new Error(`Cannot change dependencies of retained Factory ${current.origin.id}`)"

private def write : Write → Code
  | .clearAbsent => .loop (.each "clear" "previous")
      (guardIf "!writes.has(clear)" (invoke "clear()"))
  | .commitSources => .loop (.each "commit" "writes.values()") (invoke "commit()")
  | .graph => invoke "graph()"

private def cleanupFn : Cleanup → String
  | .stop => "stop"
  | .dispose => "() => instance.dispose?.()"

private def readableCase (p : Phase) (name : String) :=
  name ++ ": " ++ toString (readable p)

private def recordFailure (body : Code) := Code.handle body (.append "failures" "error")

private def signalOps : Driver .managed where
  create := "create()"
  publish := .handle (invoke "host.publish()")
    (.assign "failure" "{error, message:'Publication and cleanup failed'}")
  hooks := .managed {
    candidates := "host.starts()"
    start := recordFailure (.assign "mounted.stop" "mounted.instance.start?.() || undefined")
    release := fun pool select => match pool with
      | .retired => recordFailure (.effect (.waitFor
          ("release(host.retirements().filter(m => " ++ select "next.has(m.key)" ++ "), failure)")))
      | .provisional => .effect (.returnAfter
          ("release(disposalOrder(next,false).filter(m => " ++ select "old.has(m.key)" ++
           "), {error,message:'Acquisition and rollback failed'})"))
  }

private def order :=
  let collect := block [.bind "value" "mounted.get(key)", guardIf "value" (.append "result" "value")]
  let child := Plankton.Repair.condition .child "repair.has(key)" "repair.has(child)"
  let capture := Plankton.Repair.condition .dependency "repair.has(dependency.key)" "repair.has(key)"
  block [
    .procedure "children" "items:readonly Extension[],emit:(child:Key)=>void,groups=new Set<Extension>()"
      (.loop (.each "item" "items") (.branch "'create' in item" (invoke "emit(itemKey(item))")
        (guardIf "!('install' in item) && !groups.has(item)" (block [
          .insert "groups" "item", invoke "children(item,emit,groups)"])))),
    .alloc "seen" (.members "Key"),
    .alloc "repair" (.members "Key"),
    .procedure "check" "child:Key" (guardIf "seen.has(child)" (.insert "repair" "child")),
    .loop (.each "[key,value]" "mounted") (block [
      .insert "seen" "key",
      guardIf "value.children.length" (invoke "children(value.children,check)")]),
    guardIf "!repair.size" (.exit (Plankton.ResourceOrder.traversal .retire
      "[...mounted.values()]" "[...mounted.values()].reverse()")),
    lifetimeEdges "Key",
    .procedure "link" "key:Key,child:Key" (guardIf child (block [
      .insert "repair" "child", edge .child "key" "child"])),
    .loop (.each "[key,value]" "mounted") (block [
      .loop (.each "dependency" "value.dependencies.values()") (guardIf capture (block [
        .insert "repair" "key", edge .dependency "key" "dependency.key"])),
      guardIf "value.children.length" (invoke "children(value.children, child => link(key,child))")]),
    .alloc "result" (.buffer "T"),
    disposal "Key" "mounted" "active" "complete"
      (block [guardIf "strict" (.raise "new Error('Cyclic Factory lifetimes')"), .assign "cyclic" "true", .exit ""])
      collect
      (.branch "repair.has(key) || before.has(key)" (invoke "schedule(key)")
        collect),
    .exit ("cyclic ? " ++ Plankton.ResourceOrder.traversal .rollback
      "[...mounted.values()]" "[...mounted.values()].reverse()" ++ " : result")]

private def reconcile (code : Script Code) := block [
  .bind "{release}" "host", invoke "host.begin()",
  .ensure (block [
    .handle (invoke "host.prepare()") (block (invoke "host.settling()" :: code.rollback)),
    invoke "host.settling()", .declare "failure" "Failure | undefined",
    .alloc "failures" (.buffer "unknown"), code.publish, block code.afterPublish,
    guardIf "failures.length===1" (.raise "failures[0]"),
    guardIf "failures.length" (.raise "new AggregateError(failures,'Publication, startup, or cleanup failed')")])
    (invoke "host.finish()")]

private def persistent := r#"
// Pages are in reverse cleanup order and never capture a version's instances.
export type Pages = readonly (readonly Key[])[]
const width = "# ++ toString Plankton.PersistentCleanup.width ++ r#"

export function splicePlan(previous: Pages, keys: readonly Key[]) {
  function matches(page: readonly Key[], offset: number) {
    for(let i=0;i<page.length;i++) {
      if(page[i] !== keys[offset+i]) {return false}
    }
    return true
  }
  let left=0, start=0, right=previous.length, end=keys.length
  while(left<right) {
    const page=previous[left]
    if(start+page.length>end || (page.length<width && start+page.length!==end) || !matches(page,start)){break}
    start+=page.length
    left++
  }
  while(right>left) {
    const page=previous[right-1]
    if(end-page.length<start || (page.length<width && right<previous.length && end-start>page.length) || !matches(page,end-page.length)){break}
    end-=page.length
    right--
  }
  if(left===right && start===end){return {pages:previous,left,right,start,end}}
  const pages=previous.slice(0,left)
  for(let i=start;i<end;i+=width){pages.push(keys.slice(i,Math.min(end,i+width)))}
  for(let i=right;i<previous.length;i++){pages.push(previous[i])}
  return {pages,left,right,start,end}
}

export function changedOwners<T>(previous: Pages,old: ReadonlyMap<Key,T>,edit: ReturnType<typeof splicePlan>) {
  const result:T[]=[]
  for(let i=edit.right-1;i>=edit.left;i--){
    const page=previous[i]
    for(let j=page.length-1;j>=0;j--){
      const value=old.get(page[j])
      if(value!==undefined){result.push(value)}
    }
  }
  return result
}
"#

private def generate (code : Script Code) := "// Generated by language/GenerateLifecycle.lean. Run sh generate-lifecycle.sh there.
import {batch, computed} from '@preact/signals-core'
import {type Extension, type Instance, itemKey, type Key, type Origin, type Signal} from './algebra.js'

interface Owner {
  readonly key: Key
  readonly origin: Origin
  readonly dependencies: ReadonlyMap<string, Owner>
  readonly instance: Instance
  readonly children: readonly Extension[]
  stop?: Instance['dispose']
}

" ++ persistent ++ "
export function acquire<T extends Owner>(current: T | undefined, dependencies: ReadonlyMap<string, T>, create: () => T): T {
  " ++ (block [guardIf "!current" code.create,
    guardIf "current.dependencies.size !== dependencies.size ||
      [...dependencies].some(([name,d])=>current.dependencies.get(name)?.instance !== d.instance)"
      (choose (acquire true true)), choose (acquire true false)]).ts ++ "
}

export function replaceChildren<T extends Owner>(owner: T, replacement?: readonly Extension[]): T {
  " ++ (block [
    guardIf "replacement" (.exit (replaceChildren true "owner" "{...owner, children: replacement}")),
    .exit (replaceChildren false "owner" "{...owner, children: replacement}")]).ts ++ "
}

const readable = {" ++ String.intercalate ", " [readableCase .idle "idle", readableCase .acquiring "acquiring",
  readableCase .settling "settling", readableCase .disposed "disposed"] ++ "}

export function assertReadable(phase: keyof typeof readable) {
  " ++ (guardIf "!readable[phase]" (.raise "new Error('Defer observations until acquisition completes')")).ts ++ "
}

// Guard the getter even when Preact can satisfy the read from its cache.
export function observe<T>(phase: () => keyof typeof readable, read: () => T): Signal<T> {
  return new Proxy(computed(read), {
    get(target, property, receiver) {
      " ++ (guardIf "property === 'value'" (invoke "assertReadable(phase())")).ts ++ "
      return Reflect.get(target, property, receiver)
    }
  })
}

export function publishBatch(previous: ReadonlySet<() => void>, writes: ReadonlyMap<() => void, () => void>, graph: () => void) {
  batch(() => {
    " ++ (block (batch.map write)).ts ++ "
  })
}

export function disposalOrder<T extends Owner>(mounted: ReadonlyMap<Key, T>, strict = true): T[] {
  // Only a rejected draft may have contradictory ownership and capture edges.
  // Map insertion follows acquisition, so its reverse still respects captures.
  let cyclic = false
  // Captures are already ordered. An earlier child can require reordering.
  " ++ order.ts ++ "
}

export function cleanups({instance, stop}: Owner) {
  return [" ++ String.intercalate ", " (cleanup.map cleanupFn) ++ "]
}

type Failure = {error: unknown, message: string}
type Release<T> = (instances: readonly T[], failure?: Failure) => Promise<void>

// Keep the phase transition in the same turn as completion of release.
export async function reconcile<T extends Owner>(old: {has(key: Key):boolean}, next: ReadonlyMap<Key,T>, host: {
  retirements(): T[]
  starts(): Iterable<readonly [Key,T]>
  begin(): void
  prepare(): void
  settling(): void
  publish(): void
  release: Release<T>
  finish(): void
}) {
  " ++ (reconcile code).ts ++ "
}
"

#guard ((compileDriver preact signalOps Code.exit).toOption.map fun code =>
  (block code.rollback).suspends && (block code.afterPublish).suspends) == some true

def main : IO Unit := do
  let code ← IO.ofExcept (compileDriver preact signalOps Code.exit)
  IO.print (generate code)
