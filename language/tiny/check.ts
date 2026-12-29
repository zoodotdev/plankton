import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import * as P from './platform'

const cases: {
  facets: {
    inputs: { rank: number; key: string | null; value: number }[]
    expected: number[]
  }[]
  traces: {
    action: string
    value: number
    expected: number[]
    snapshot: number | null
  }[][]
  replacements: {
    children: number[] | null
    revision: number
    births: number[]
    labels: number[]
    resolution: string
  }[]
  subscription: boolean
} = JSON.parse(readFileSync('.lake/Tiny.json', 'utf8'))
assert.equal(cases.subscription, true)
const values = P.facet('values', (xs: readonly number[]) => xs)
const births = P.facet('births', (xs: readonly number[]) => xs)
const ranks = ['highest', 'high', 'default', 'low', 'lowest'] as const
const graph = new P.Registry()
for (const { inputs, expected } of cases.facets) {
  graph.configure(
    inputs.map(({ rank, key, value }) =>
      P.contribute(values, () => value, {
        precedence: ranks[rank],
        key: key ?? undefined,
      })
    )
  )
  assert.deepEqual(graph.get(values), expected)
}
for (const steps of cases.traces) {
  let value = 0
  const events: number[] = []
  let binding = P.contribute(values, () => value)
  const watcher = P.owner<undefined>()({
    dependencies: {},
    create: () => ({ exports: undefined }),
    items: () => [],
    watch: (_, read) => {
      const stop = read(values)((xs) => events.push(...xs))
      return () => {
        stop()
        events.push(0)
      }
    },
  })
  graph.configure([binding])
  for (const step of steps) {
    value = step.value
    switch (step.action) {
      case 'remove':
        graph.configure([binding])
        break
      case 'mount':
        binding = P.contribute(values, () => value)
        graph.configure([binding, watcher])
        break
      case 'attach':
        graph.configure([binding, watcher])
        break
      case 'change':
        graph.refresh()
        break
      default:
        assert.fail(step.action)
    }
    assert.deepEqual(events.splice(0), step.expected)
    if (step.snapshot !== null) {
      assert.deepEqual(graph.get(values), [step.snapshot])
    }
  }
  graph.configure([])
}

let revision = 0
let live = 0
const resource = P.owner<number>()({
  dependencies: {},
  create: () => {
    live++
    return {
      exports: revision,
      dispose() {
        live--
      },
    }
  },
  items: () => [],
})
const choice = P.service<number>('choice')
const children = [1, 2].map((id) =>
  P.owner<number>()({
    dependencies: { resource },
    create: ({ resource }) => ({ exports: resource }),
    items: (birth) => [
      P.contribute(values, () => id),
      P.contribute(births, () => birth),
      P.provide(choice, id),
    ],
  })
)
const broken = P.owner<number>()({
  dependencies: {},
  create() {
    throw new Error('construction')
  },
  items: () => [],
})
const area = P.slot()
graph.configure([area])
for (const step of cases.replacements) {
  revision = step.revision
  if (step.children === null) {
    assert.throws(
      () => graph.replace(area, [children[1], broken]),
      /construction/
    )
  } else {
    graph.replace(
      area,
      step.children.map((i) => children[i - 1])
    )
  }
  assert.deepEqual(graph.get(values), step.labels)
  assert.deepEqual(graph.get(births), step.births)
  const result = graph.get(choice)
  assert.equal(
    result.kind === 'ready' ? String(result.value) : result.kind,
    step.resolution
  )
  assert.equal(live, Number(step.labels.length > 0))
}
graph.configure([])
assert.equal(live, 0)

const lifetimes: {
  old: number[]
  draft: number[]
  success: boolean
  visible: number[]
  tinyEvents: string[]
}[] = JSON.parse(readFileSync('.lake/lifetimes.json', 'utf8'))
for (const row of lifetimes) {
  const log: string[] = []
  const owners = [0, 1, 2].map((id) =>
    P.owner<number>()({
      dependencies: {},
      create() {
        log.push(`create(${id})`)
        return { exports: id, dispose: () => log.push(`dispose(${id})`) }
      },
      items: (self) => [
        P.contribute(values, () => self),
        P.contribute(births, () => self),
      ],
      watch() {
        log.push(`start(${id})`)
        return () => log.push(`stop(${id})`)
      },
    })
  )
  const target = P.slot(row.old.map((id) => owners[id]))
  graph.configure([target])
  const unsubscribe = graph.observe(values)((xs) =>
    log.push(`observe(${xs})(${graph.get(births)})`)
  )
  log.length = 0
  const draft = row.draft.map((id) => owners[id])
  if (row.success) {
    graph.replace(target, draft)
  } else {
    assert.throws(
      () => graph.replace(target, [...draft, broken]),
      /construction/
    )
  }
  assert.deepEqual(log, row.tinyEvents)
  assert.deepEqual(graph.get(values), row.visible)
  unsubscribe()
  graph.configure([])
}

// Shared children can already be mounted when their parent is reached.
const retired: string[] = []
const child = P.owner<number>()({
  dependencies: {},
  create: () => ({ exports: 1, dispose: () => retired.push('child') }),
  items: () => [],
})
const parent = P.owner<number>()({
  dependencies: {},
  create: () => ({ exports: 2, dispose: () => retired.push('parent') }),
  items: () => [[child]],
})
graph.configure([child, parent])
assert.throws(() => graph.replace(parent, [parent]), /Cycle/)
graph.configure([])
assert.deepEqual(retired, ['child', 'parent'])
// A partially mounted owner must be disposed even when building its items fails.
const partial = P.owner<number>()({
  dependencies: { child },
  create: ({ child }) => ({
    exports: child,
    dispose: () => retired.push('partial'),
  }),
  items() {
    throw new Error('items')
  },
})
graph.configure([P.contribute(values, () => 42)])
retired.length = 0
assert.throws(() => graph.configure([partial]), /items/)
assert.deepEqual(retired, ['partial', 'child'])
assert.deepEqual(graph.get(values), [42])

// A losing keyed binding must never be evaluated.
graph.configure([
  P.contribute(values, () => assert.fail('shadowed read'), { key: 'k' }),
  P.contribute(values, () => 1, { key: 'k', precedence: 'high' }),
])
assert.deepEqual(graph.get(values), [1])
graph.configure([])
// Presence is cardinality, even if the actual provider value is undefined.
const nullable = P.service<undefined>('nullable')
const first = P.provide(nullable, undefined)
graph.configure([first])
assert.deepEqual(graph.get(nullable), { kind: 'ready', value: undefined })
graph.configure([first, P.provide(nullable, undefined)])
assert.deepEqual(graph.get(nullable), {
  kind: 'conflict',
  providers: [undefined, undefined],
})

// A failing stop cannot skip disposal or undo publication.
const effects: string[] = []
const throwing = P.owner<number>()({
  dependencies: {},
  create: () => ({ exports: 1, dispose: () => effects.push('disposed') }),
  items: () => [],
  watch: () => () => {
    effects.push('stopped')
    throw new Error('stop')
  },
})
graph.configure([throwing])
assert.throws(
  () => graph.configure([P.contribute(values, () => 7)]),
  AggregateError
)
assert.deepEqual(effects, ['stopped', 'disposed'])
assert.deepEqual(graph.get(values), [7])
graph.configure([])
assert.deepEqual(effects, ['stopped', 'disposed'])

console.log(
  `Tiny Pulse passed ${cases.facets.length} facets, ${cases.traces.length} traces, ${cases.replacements.length} transitions and ${lifetimes.length} lifetimes`
)
