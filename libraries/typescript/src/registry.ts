import { signal } from '@preact/signals-core'
import type {
  ContributionInfo,
  Extension,
  Facet,
  Factory,
  Instance,
  Key,
  Origin,
  ScopeHost,
  Service,
  Signal,
} from './algebra.js'
import {
  createScope,
  itemKey,
  optional,
  precedenceRank,
  required,
} from './algebra.js'
import {
  acquire,
  assertReadable,
  changedOwners,
  cleanups,
  disposalOrder,
  observe,
  type Pages,
  publishBatch,
  reconcile,
  replaceChildren,
  splicePlan,
} from './lifecycle.generated.js'
import { formatPath, type ItemPath } from './path.js'
import { DependencyCycleError, plan } from './planner.js'
import { ordered } from './policy.generated.js'

/** One selected graph occurrence; keys and acquisition origins survive reconfiguration. */
interface DebugItem {
  readonly kind: 'binding' | 'factory'
  readonly key: Key
  readonly origin: Origin
}

interface RegistryInspection {
  readonly factories: number
  readonly bindings: number
  readonly facets: number
  readonly items: readonly DebugItem[]
}

function originFor(key: Key, path: ItemPath): Origin {
  const location = formatPath(path)
  return {
    id:
      typeof key === 'string'
        ? key
        : typeof key === 'symbol'
          ? (key.description ?? location)
          : location,
    path: location,
  }
}

/** `replace` changes `children` while retaining `instance` and its cleanup. */
interface Mounted {
  readonly key: Key
  readonly definition: Factory
  readonly dependencies: ReadonlyMap<string, Mounted>
  readonly instance: Instance
  readonly exports: unknown
  readonly children: readonly Extension[]
  readonly origin: Origin
  stop?: Instance['dispose']
}

/** A replaceable subgraph surrounded by stable roots in dependency order.
 * Inspection snapshots capture immutable rows independently of the instances. */
interface Frame {
  owner: Factory
  index: number
  outside: ReadonlyMap<Key, Mounted>
  left: readonly DebugItem[]
  right: readonly DebugItem[]
}

function focus(
  roots: readonly Extension[],
  mounted: ReadonlyMap<Key, Mounted>,
  owner: Factory
): Frame | undefined {
  const index = roots.indexOf(owner)
  // Reject unsupported layouts before allocating an index on every edit.
  if (
    index < 0 ||
    roots.length < 2 ||
    roots.some((item) => !('create' in item) || item.key !== undefined)
  ) {
    return
  }
  const outside = new Map<Key, Mounted>()
  const left: DebugItem[] = [],
    right: DebugItem[] = []
  for (const [i, item] of roots.entries()) {
    if (!('create' in item)) {
      return
    }
    if (i === index) {
      if (item.dependencies && Object.keys(item.dependencies).length) {
        return
      }
      continue
    }
    const entry = mounted.get(item)
    if (
      !entry ||
      item === owner ||
      outside.has(item) ||
      entry.children.length
    ) {
      return
    }
    // A sibling may consume any earlier sibling except the edited owner.
    const deps = Object.entries(item.dependencies ?? {})
    if (
      deps.length !== entry.dependencies.size ||
      deps.some(
        ([name, dep]) =>
          !outside.has(dep) || entry.dependencies.get(name)?.definition !== dep
      )
    ) {
      return
    }
    outside.set(item, entry)
    const rows = i < index ? left : right
    rows.push({ kind: 'factory', key: item, origin: entry.origin })
  }
  // An earlier adoption can have changed the full cleanup order.
  for (const entry of mounted.values()) {
    if (outside.has(entry.key)) {
      continue
    }
    for (const dependency of entry.dependencies.values()) {
      if (outside.has(dependency.key)) {
        return
      }
    }
    for (const child of entry.children) {
      if (
        !('install' in child) &&
        (!('create' in child) || outside.has(itemKey(child)))
      ) {
        return
      }
    }
  }
  return { owner, index, left, right, outside }
}

// Roots win selection before constructors reveal children. Preserve those
// winners without copying the surrounding table into each draft.
class Selection extends Map<Key, Extension> {
  outside?: ReadonlyMap<Key, Mounted>
  override get(key: Key) {
    return super.get(key) ?? this.outside?.get(key)?.definition
  }
}

function inventory(rows: DebugItem[], frame?: Frame) {
  let view: readonly DebugItem[] | undefined
  const left = frame?.left,
    right = frame?.right
  return () => {
    view ??= Object.freeze(left && right ? left.concat(rows, right) : rows)
    return view
  }
}

/** Synchronous acquisition, atomic publication, and awaitable resource release. */
export class Registry implements ScopeHost {
  private roots: readonly Extension[] = []
  private mounted = new Map<Key, Mounted>()
  private disposal: Pages = []
  private clears = new Set<() => void>()
  private phase: 'idle' | 'acquiring' | 'settling' | 'disposed' = 'idle'
  private combining = 0
  private shutdown?: Promise<void>
  private frame?: Frame
  private readonly graph = signal(inventory([]))

  observe<I, O>(facet: Facet<I, O>): Signal<O> {
    return observe(
      () => this.phase,
      () => facet.cell(this).output.value
    )
  }

  get<I, O>(facet: Facet<I, O>): O {
    return this.observe(facet).value
  }
  required<T extends object>(token: Service<T>): T {
    return required(token, this.get(token))
  }
  optional<T extends object>(token: Service<T>): T | undefined {
    return optional(token, this.get(token))
  }
  debug<I, O>(facet: Facet<I, O>): Signal<readonly ContributionInfo[]> {
    return facet.cell(this).debug
  }

  inspect(): RegistryInspection {
    const items = this.graph.value()
    return {
      factories: this.mounted.size + (this.frame?.outside.size ?? 0),
      bindings: items.filter((item) => item.kind === 'binding').length,
      facets: this.clears.size,
      items,
    }
  }

  /** @internal Evaluate sources and `combine` while guarding mutations and service calls. */
  compute<T>(read: () => T): T {
    assertReadable(this.phase)
    this.combining++
    try {
      return read()
    } finally {
      this.combining--
    }
  }

  /** @internal Called by service facades and mutation methods before changing state. */
  assertMutable(): void {
    if (this.combining) {
      throw new Error('Cannot mutate while combining a Facet')
    }
  }

  dispose(): Promise<void> {
    this.assertMutable()
    if (this.shutdown) {
      return this.shutdown
    }
    if (this.phase !== 'idle') {
      return Promise.reject(
        new Error('A reconciliation is already in progress')
      )
    }
    this.shutdown = this.reconcile([])
    return this.shutdown
  }

  [Symbol.asyncDispose](): Promise<void> {
    return this.dispose()
  }

  configure(items: readonly Extension[]): Promise<void> {
    this.assertMutable()
    return this.reconcile(Object.freeze([...items]))
  }

  replace(factory: Factory, items: readonly Extension[]): Promise<void> {
    this.assertMutable()
    return this.reconcile(this.roots, {
      factory,
      items: Object.freeze([...items]),
    })
  }

  private reconcile(
    roots: readonly Extension[],
    replacement?: { factory: Factory; items: readonly Extension[] }
  ): Promise<void> {
    const next = new Map<Key, Mounted>()
    // Facets capture their typed sources in commit closures. This registry can
    // publish different Facet input types together without reconstructing pairs.
    // A cell's stable `clear` callback identifies Facets removed by this change.
    const writes = new Map<() => void, () => void>()
    const registrations: { precedence: number; install: () => void }[] = []
    const debugItems: DebugItem[] = []
    let previous = this.disposal
    let old = this.mounted
    let frame = this.frame
    const wasMounted = {
      has: (key: Key) => old.has(key) || !!frame?.outside.has(key),
    }
    const expand = (base: Map<Key, Mounted>, outer: Frame) => {
      const all = new Map<Key, Mounted>()
      for (const row of outer.left) {
        const m = outer.outside.get(row.key)
        if (m) {
          all.set(row.key, m)
        }
      }
      for (const [k, m] of base) {
        all.set(k, m)
      }
      for (const row of outer.right) {
        const m = outer.outside.get(row.key)
        if (m) {
          all.set(row.key, m)
        }
      }
      return all
    }
    const restore = (outer: Frame) => {
      old = expand(old, outer)
      previous = splicePlan(
        [],
        [
          ...outer.left.map((r) => r.key),
          ...previous.flat(),
          ...outer.right.map((r) => r.key),
        ]
      ).pages
      frame = undefined
    }
    const registration: Key[] = []
    let aligned = true
    let edit: ReturnType<typeof splicePlan>
    const seen = new Set<Key>()
    const selected = new Selection()
    const active = new Map<Key, ItemPath>()

    const visit = (
      items: readonly Extension[],
      parent?: ItemPath,
      owner?: Origin
    ): void => {
      const entries = plan(items, selected)
      // Declared definitions are selected before `create` reveals any children.
      // Later plans must discard losing definitions before expanding dependencies.
      for (const entry of entries) {
        selected.set(itemKey(entry.item), entry.item)
      }
      for (const entry of entries) {
        const [root, ...steps] = entry.path
        const path: ItemPath = parent
          ? [...parent, ['items', root], ...steps]
          : frame
            ? [frame.index, ...steps]
            : entry.path
        const item = entry.item
        const key = itemKey(item)
        const firstPath = active.get(key)
        if ('create' in item && firstPath !== undefined) {
          const paths = [...active.values()]
          throw new DependencyCycleError([
            ...paths.slice(paths.indexOf(firstPath)),
            path,
          ])
        }
        if (seen.has(key)) {
          continue
        }
        seen.add(key)
        if ('install' in item) {
          const origin = owner ?? originFor(key, path)
          const info: ContributionInfo = {
            origin,
            precedence: item.precedence ?? 'default',
            key: item.key,
          }
          debugItems.push({ kind: 'binding', key, origin })
          item.install({
            origin,
            runtime: this,
            contribute: (facet, read) => {
              registrations.push({
                precedence: precedenceRank[info.precedence],
                install: () => {
                  const cell = facet.cell(this)
                  const commit = cell.stage(writes, read, info)
                  if (commit) {
                    writes.set(cell.clear, commit)
                  }
                },
              })
            },
          })
          continue
        }

        active.set(key, path)
        const dependencies = new Map<string, Mounted>()
        for (const [name, dependency] of Object.entries(
          item.dependencies ?? {}
        )) {
          const acquired = next.get(itemKey(dependency))
          if (!acquired || acquired.definition !== dependency) {
            throw new Error(
              `Dependency ${JSON.stringify(name)} does not match the selected Factory`
            )
          }
          dependencies.set(name, acquired)
        }
        const acquired = acquire<Mounted>(
          old.get(key) ?? frame?.outside.get(key),
          dependencies,
          () => {
            const origin = originFor(key, path)
            const inputs = Object.freeze(
              Object.fromEntries(
                [...dependencies].map(([name, dependency]) => [
                  name,
                  dependency.exports,
                ])
              )
            )
            const instance = item.create(inputs, createScope(origin, this))
            const provisional: Mounted = {
              key,
              definition: item,
              dependencies,
              instance,
              exports: undefined,
              children: [],
              origin,
            }
            // Track the lifetime before reading user getters that can fail.
            next.set(key, provisional)
            return {
              ...provisional,
              exports: instance.exports,
              children: Object.freeze([...(instance.items ?? [])]),
            }
          }
        )
        const mounted = replaceChildren(
          acquired,
          replacement && itemKey(replacement.factory) === key
            ? replacement.items
            : undefined
        )
        next.set(key, mounted)
        registration.push(key)
        // A nested group or previously mounted child needs the general scan.
        if (
          aligned &&
          mounted.children.some((child) =>
            'create' in child ? next.has(itemKey(child)) : !('install' in child)
          )
        ) {
          aligned = false
        }
        debugItems.push({ kind: 'factory', key, origin: mounted.origin })
        visit(mounted.children, path, mounted.origin)
        active.delete(key)
      }
    }

    return reconcile(wasMounted, next, {
      retirements: () => changedOwners(previous, old, edit),
      starts() {
        if (!aligned || edit.end - edit.start === next.size) {
          return next
        }
        const candidates: [Key, Mounted][] = []
        for (let i = edit.start; i < edit.end; i++) {
          const key = registration[i]
          const mounted = next.get(key)
          if (mounted) {
            candidates.push([key, mounted])
          }
        }
        return candidates
      },
      begin: () => {
        if (this.phase === 'disposed') {
          throw new Error('Registry is disposed')
        }
        if (this.phase !== 'idle') {
          throw new Error('A reconciliation is already in progress')
        }
        if (replacement && !wasMounted.has(itemKey(replacement.factory))) {
          throw new Error('Cannot replace an unmounted Factory')
        }
        this.phase = 'acquiring'
      },
      prepare: () => {
        if (frame && frame.owner !== replacement?.factory) {
          restore(frame)
        }
        if (!frame && replacement) {
          frame = focus(roots, old, replacement.factory)
          if (frame) {
            const outer = frame.outside
            old = new Map([...old].filter(([key]) => !outer.has(key)))
            previous = splicePlan(
              [],
              previous.flat().filter((key) => !outer.has(key))
            ).pages
          }
        }
        selected.outside = frame?.outside
        visit(frame ? [frame.owner] : roots)
        if (frame && registration.some((key) => frame?.outside.has(key))) {
          // A new edge crosses the cut. Merge once without replaying create.
          const all = expand(next, frame)
          const prefix = new Set(frame.left.map((r) => r.key))
          const rows = frame.left.concat(
            debugItems.filter((r) => !prefix.has(r.key)),
            frame.right.filter((r) => !next.has(r.key))
          )
          debugItems.length = 0
          for (const row of rows) {
            debugItems.push(row)
          }
          next.clear()
          for (const [k, v] of all) {
            next.set(k, v)
          }
          restore(frame)
          aligned = false
        }
        edit = splicePlan(
          previous,
          aligned
            ? registration
            : disposalOrder(next)
                .reverse()
                .map((m) => m.key)
        )
        for (const registration of ordered(registrations)) {
          registration.install()
        }
      },
      settling: () => {
        this.phase = 'settling'
      },
      publish: () => {
        this.roots = roots
        this.frame = frame
        this.mounted = next
        this.disposal = edit.pages
        const previous = this.clears
        this.clears = new Set(writes.keys())
        publishBatch(previous, writes, () => {
          this.graph.value = inventory(debugItems, frame)
        })
      },
      release,
      finish: () => {
        this.phase = this.shutdown ? 'disposed' : 'idle'
      },
    })
  }
}

/**
 * Release children/consumers before owners/dependencies. Preserve an earlier
 * acquisition or publication failure alongside any cleanup failures.
 */
async function release(
  instances: readonly Mounted[],
  primary?: { error: unknown; message: string }
): Promise<void> {
  const failures: unknown[] = []
  for (const mounted of instances) {
    for (const cleanup of cleanups(mounted)) {
      if (!cleanup) {
        continue
      }
      try {
        await cleanup()
      } catch (error) {
        failures.push(error)
      }
    }
  }
  const cleanup = failures.length
    ? new AggregateError(failures, 'Factory cleanup failed')
    : undefined
  if (primary) {
    if (cleanup) {
      throw new AggregateError([primary.error, cleanup], primary.message)
    }
    throw primary.error
  }
  if (cleanup) {
    throw cleanup
  }
}
