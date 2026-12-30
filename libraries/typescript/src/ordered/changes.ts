import { TreeMap } from './avl.js'

export type Entry<T> =
  | { readonly owner: string; readonly captures: readonly string[] }
  | {
      readonly handle: number
      readonly token: string
      readonly rank: Rank
      readonly key?: string
      readonly value: T
    }
export type Splice<T> = {
  readonly offset: number
  readonly remove: number
  readonly insert: readonly Entry<T>[]
}
export type Work = { facets: string[]; owners: string[] }
export type Cache<T> = {
  readonly idx: Readonly<Index<T>>
  readonly revision: number
  readonly tape: TreeMap<string, Entry<T>>
  readonly facets: TreeMap<string, readonly T[]>
  readonly births: TreeMap<string, number>
}
export type Result<T> = readonly [Cache<T>, Work]
export function empty<T>(): Cache<T> {
  return {
    revision: 0,
    idx: blank(),
    tape: new TreeMap(),
    facets: new TreeMap(),
    births: new TreeMap(),
  }
}
function reject<T>(old: Cache<T>): Result<T> {
  return [old, { facets: [], owners: [] }]
}

function natural(n: number) {
  return Number.isSafeInteger(n) && n >= 0
}
function valid<T>(edits: readonly Splice<T>[]) {
  return edits.every(
    (e) =>
      natural(e.offset) &&
      natural(e.remove) &&
      e.insert.every((x) => 'owner' in x || natural(x.handle))
  )
}
// Only draft roots are reassigned. Published dictionary nodes never change.
type Index<T> = {
  handles: TreeMap<number, number>
  counts: TreeMap<string, number>
  buckets: TreeMap<string, TreeMap<string, Entry<T>>>
  duplicates: number
}
function blank<T>(): Index<T> {
  return {
    handles: new TreeMap(),
    counts: new TreeMap(),
    buckets: new TreeMap(),
    duplicates: 0,
  }
}
function handle<T>(idx: Index<T>, id: number, add: boolean) {
  const prior = idx.handles.get(id) ?? 0
  const next = prior + (add ? 1 : -1)
  idx.duplicates += Number(next > 1) - Number(prior > 1)
  idx.handles = idx.handles.set(id, next || undefined)
}
function membership<T>(
  idx: Index<T>,
  cs: readonly string[],
  owner: string,
  add: boolean
) {
  for (const k of [...cs, owner]) {
    const n = (idx.counts.get(k) ?? 0) + (add ? 1 : -1)
    idx.counts = idx.counts.set(k, n || undefined)
  }
}
function bucket<T>(
  idx: Index<T>,
  i: string,
  token: string,
  x: Entry<T>,
  add: boolean
) {
  const rows = (idx.buckets.get(token) ?? new TreeMap<string, Entry<T>>()).set(
    i,
    add ? x : undefined
  )
  idx.buckets = idx.buckets.set(token, rows.size ? rows : undefined)
}

// Keys are strings of BMP code units, ordered like Lean's digit lists.
// Iterative prefix handling keeps deeply nested gaps off the call stack.
function between(left: string, right: string): string {
  let p = 0
  while (p < left.length && p < right.length && left[p] === right[p]) {
    p++
  }
  if (p === left.length && p < right.length) {
    while (right.charCodeAt(p) === 0) {
      p++
    }
    const b = right.charCodeAt(p)
    return (
      right.slice(0, p) +
      (b === 1 ? String.fromCharCode(0, pivot) : String.fromCharCode(b >> 1))
    )
  }
  if (p < right.length) {
    p++
  }
  while (left.charCodeAt(p) === limit) {
    p++
  }
  return (
    left.slice(0, p) +
    String.fromCharCode(p === left.length ? 1 : left.charCodeAt(p) + 1)
  )
}

type Draft<T> = {
  idx: Index<T>
  tape: TreeMap<string, Entry<T>>
  dirty: Entry<T>[]
}
function begin<T>(old: Cache<T>): Draft<T> {
  return { idx: { ...old.idx }, tape: old.tape, dirty: [] }
}
function apply<T>(d: Draft<T>, e: Splice<T>): Draft<T> {
  const i = Math.min(e.offset, d.tape.size)
  if (e.remove === 1 && e.insert.length === 1) {
    const pair = d.tape.at(i)
    if (pair) {
      const [key, before] = pair
      delta(d.idx, key, before, e.insert[0])
      d.tape = d.tape.set(key, e.insert[0])
      d.dirty.push(before, e.insert[0])
      return d
    }
  }
  for (let j = 0; j < e.remove; j++) {
    const pair = d.tape.at(i)
    if (!pair) {
      break
    }
    const [key, x] = pair
    indexRow(d.idx, key, x, false)
    d.tape = d.tape.set(key, undefined)
    d.dirty.push(x)
  }
  if (e.insert.length) {
    let left = d.tape.at(i - 1)?.[0] ?? ''
    const right = d.tape.at(i)?.[0] ?? ''
    for (const x of e.insert) {
      left = between(left, right)
      indexRow(d.idx, left, x, true)
      d.tape = d.tape.set(left, x)
      d.dirty.push(x)
    }
  }
  return d
}
function check<T>(draft: Draft<T>): [Draft<T>, Work] | null {
  if (draft.idx.duplicates) return null
  const { dirty } = draft
  const facets = new Set<string>(),
    owners = new Set<string>()
  for (const x of dirty) {
    if ('owner' in x) {
      for (const k of x.captures) {
        owners.add(k)
      }
      owners.add(x.owner)
    } else {
      facets.add(x.token)
    }
  }
  return [draft, { facets: [...facets], owners: [...owners] }]
}
function refreshFacets<T>(old: Cache<T>, draft: Draft<T>, work: Work) {
  let result = old.facets
  for (const token of work.facets) {
    const rows = draft.idx.buckets.get(token)
    const vs: T[] = []
    if (rows) {
      const inputs = Array.from(rows.values())
      const seen = new Set<string>()
      for (const rank of ranks) {
        for (const x of inputs) {
          if (
            'owner' in x ||
            x.rank !== rank ||
            !keep(x.key === undefined ? undefined : seen.has(x.key))
          )
            continue
          if (x.key !== undefined) seen.add(x.key)
          vs.push(x.value)
        }
      }
    }
    result = result.set(token, vs.length ? vs : undefined)
  }
  return result
}
function refreshBirths<T>(old: Cache<T>, draft: Draft<T>, work: Work) {
  let result = old.births
  for (const k of work.owners) {
    result = result.set(
      k,
      birth(draft.idx.counts.has(k), old.births.get(k), old.revision)
    )
  }
  return result
}
function publish<T>(
  old: Cache<T>,
  { idx, tape }: Draft<T>,
  w: Work,
  facets: Cache<T>['facets'],
  births: Cache<T>['births']
): Result<T> {
  return [{ revision: old.revision + 1, idx, tape, facets, births }, w]
}

function indexRow<T>(
  idx: Index<T>,
  i: string,
  x: Entry<T>,
  add: boolean,
  same = false
) {
  if ('owner' in x) {
    membership(idx, x.captures, x.owner, add)
  } else if (same) {
    bucket(idx, i, x.token, x, add)
  } else {
    handle(idx, x.handle, add)
    bucket(idx, i, x.token, x, add)
  }
}
function delta<T>(idx: Index<T>, i: string, before: Entry<T>, after: Entry<T>) {
  const same =
    'handle' in before && 'handle' in after && before.handle === after.handle
  indexRow(idx, i, before, false, same)
  indexRow(idx, i, after, true, same)
}

function birth(live: boolean, prior: number | undefined, revision: number) {
  return live
    ? prior === undefined
      ? revision + 1
      : prior
    : prior === undefined
      ? undefined
      : undefined
}
const ranks = ['Highest', 'High', 'Normal', 'Low', 'Lowest'] as const
export type Rank = (typeof ranks)[number]
function keep(hit: boolean | undefined) {
  return hit === undefined ? true : hit ? false : true
}
const limit = 32767
const pivot = 16384
export function execute<T>(
  old: Cache<T>,
  edits: readonly Splice<T>[] | null
): Result<T> {
  if (edits === null || !valid(edits)) return reject(old)
  if (!edits.length)
    return [
      { ...old, revision: old.revision + 1 },
      { facets: [], owners: [] },
    ]
  const draft = check(edits.reduce((d, e) => apply(d, e), begin(old)))
  if (!draft) return reject(old)
  const [xs, work] = draft
  return publish(
    old,
    xs,
    work,
    refreshFacets(old, xs, work),
    refreshBirths(old, xs, work)
  )
}
