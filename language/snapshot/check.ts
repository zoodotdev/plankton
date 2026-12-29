import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import {
  configure,
  contribute,
  facet,
  owner,
  provide,
  replace,
  service,
  slot,
  source,
} from './platform'
import { Facet, Owner } from './runtime'

const cases: {
  facets: {
    inputs: { rank: number; key: string | null; value: number }[]
    expected: number[]
  }[]
  traces: { action: string; value: number; snapshot: number | null }[][]
  replacements: {
    children: number[] | null
    revision: number
    births: number[]
    labels: number[]
    resolution: string
  }[]
  subscription: boolean
} = JSON.parse(readFileSync('.lake/TypeScriptSnapshots.json', 'utf8'))
assert.equal(cases.subscription, false)
const values = facet('values', (xs: readonly number[]) => xs)
const ranks = ['highest', 'high', 'default', 'low', 'lowest'] as const
for (const { inputs, expected } of cases.facets) {
  const snapshot = configure(
    inputs.map(({ rank, key, value }) =>
      contribute(values, () => value, {
        precedence: ranks[rank],
        key: key ?? undefined,
      })
    )
  )
  assert.deepEqual(values.read(snapshot), expected)
}

for (const steps of cases.traces) {
  let initial = 0
  const watcher = new Owner(
    [],
    () => initial,
    () => []
  )
  let graph = configure([])
  for (const step of steps) {
    switch (step.action) {
      case 'remove':
        graph = configure([], graph)
        break
      case 'change':
        if (graph.entry(watcher)) {
          graph = graph.update(watcher, step.value)
        }
        break
      default:
        initial = step.value
        graph = configure([watcher], graph)
    }
    assert.equal(
      graph.entry(watcher) ? watcher.read(graph) : null,
      step.snapshot
    )
  }
}

let revision = 0
const resource = new Owner(
  [],
  () => revision,
  () => []
)
const choice = service<number>('choice')
const births = new Facet((xs: readonly number[]) => xs)
const children = [1, 2].map((id) =>
  owner<number>()({
    dependencies: { resource },
    create: () => id,
    items: (self) => [
      contribute(
        values,
        source(self, (value) => value),
        { precedence: 'default' }
      ),
      births.bind((g) => resource.read(g)),
      provide(choice, self),
    ],
  })
)
const broken = new Owner(
  [],
  (): number => {
    throw new Error('aborted')
  },
  () => []
)
const area = slot([])
let graph = configure([area])
for (const step of cases.replacements) {
  revision = step.revision
  if (step.children) {
    graph = replace(
      graph,
      area,
      step.children.map((id) => children[id - 1])
    )
  } else {
    assert.throws(() => replace(graph, area, [children[1], broken]), /aborted/)
  }
  assert.deepEqual(values.read(graph), step.labels)
  assert.deepEqual(births.read(graph), step.births)
  assert.equal(!!graph.entry(resource), step.labels.length > 0)
  const status = choice.read(graph)
  assert.equal(
    status.kind === 'ready' ? String(status.value) : status.kind,
    step.resolution
  )
}

const histories: {
  old: number[]
  draft: number[]
  success: boolean
  visible: number[]
}[] = JSON.parse(readFileSync('.lake/lifetimes.json', 'utf8'))
const independent = [0, 1, 2].map(
  (id) =>
    new Owner(
      [],
      () => id,
      (self) => [values.bind((g) => self.read(g))]
    )
)
for (const test of histories) {
  const owner = slot(test.old.map((i) => independent[i]))
  const old = configure([owner])
  const draft = test.draft.map((i) => independent[i])
  let current = old
  if (test.success) {
    current = replace(old, owner, draft)
  } else {
    assert.throws(() => replace(old, owner, [...draft, broken]), /aborted/)
  }
  assert.deepEqual(values.read(current), test.visible)
  assert.deepEqual(values.read(old), test.old)
  assert.equal(old.entry(owner)?.token, current.entry(owner)?.token)
  for (const i of test.visible) {
    if (test.old.includes(i)) {
      assert.equal(
        old.entry(independent[i])?.token,
        current.entry(independent[i])?.token
      )
    }
  }
}
assert.equal(histories.length, 128)
assert.throws(() => replace(configure([]), area, []), /Missing snapshot owner/)
const recursive: Owner<number> = new Owner(
  [],
  () => 1,
  (self) => [self]
)
assert.throws(() => configure([recursive]), /Cyclic/)
console.log(
  `TypeScript Snapshots passed ${cases.facets.length} facet cases, ${cases.traces.length} sampled traces, ${cases.replacements.length} transitions and ${histories.length} lifetimes`
)
