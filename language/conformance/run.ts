import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import {
  contribute,
  Facet,
  factory,
  provide,
  Registry,
  service,
  slot,
} from '@kittycad/plankton'
import { effect, signal } from '@preact/signals-core'

type Input = { rank: number; key: string | null; value: number }
type Step = {
  action: 'mount' | 'attach' | 'change' | 'remove'
  value: number
  expected: number[]
}
const cases: {
  facets: { inputs: Input[]; expected: number[] }[]
  traces: Step[][]
  replacements: {
    children: number[] | null
    revision: number
    labels: number[]
    births: number[]
    resolution: string
  }[]
  subscription: boolean
} = JSON.parse(readFileSync('.lake/TypeScript.json', 'utf8'))

assert.equal(cases.subscription, true)
const priority = ['highest', 'high', 'default', 'low', 'lowest'] as const
const values = new Facet('values', (xs: readonly number[]) => xs)
const registry = new Registry()
assert.deepEqual(registry.get(values), [])
for (const { inputs, expected } of cases.facets) {
  await registry.configure(
    inputs.map(({ rank, key, value }) =>
      contribute(values, () => value, {
        precedence: priority[rank],
        key: key ?? undefined,
      })
    )
  )
  assert.deepEqual(registry.get(values), expected, JSON.stringify(inputs))
}
await registry.dispose()

async function replay(steps: Step[]) {
  const runtime = new Registry()
  const input = signal(0)
  const newSource = () => contribute(values, () => input.value)
  let source = newSource()
  await runtime.configure([source])
  const notices: number[] = []
  const owner = factory({
    create(_, scope) {
      const current = scope.observe(values)
      assert.throws(
        () => current.value,
        /Defer observations until acquisition completes/
      )
      return {
        start() {
          const stop = effect(() => {
            notices.push(...current.value)
          })
          return () => {
            stop()
            notices.push(0)
          }
        },
      }
    },
  })
  for (const step of steps) {
    switch (step.action) {
      case 'mount':
      case 'attach':
        if (step.action === 'mount') {
          source = newSource()
        }
        input.value = step.value
        await runtime.configure([source, owner])
        break
      case 'change':
        input.value = step.value
        break
      case 'remove':
        // Keep the source reachable so a leaked observer can still fire.
        await runtime.configure([source])
        break
    }
    assert.deepEqual(
      notices.splice(0),
      step.expected,
      JSON.stringify({ steps, step })
    )
  }
  await runtime.dispose()
  assert.deepEqual(notices, [])
}

for (const steps of cases.traces) {
  await replay(steps)
}
console.log(
  `Preact Signals passed ${cases.facets.length} facet cases and ${cases.traces.length} subscription traces`
)

// Stamp each acquisition with its publication revision. A retained dependency
// keeps its stamp even when the only surviving consumer changes.
const graph = new Registry()
const area = slot([])
const selected = service<{ label: number }>('selected')
const views = new Facet(
  'views',
  (xs: readonly { label: number; birth: number }[]) => xs
)
let revision = 0
let live = 0
const resource = factory({
  create() {
    live++
    return {
      exports: revision,
      dispose() {
        live--
      },
    }
  },
})
function viewer(label: number) {
  return factory({
    dependencies: { birth: resource },
    create({ birth }) {
      return {
        items: [
          contribute(views, () => ({ label, birth })),
          provide(selected, { label }),
        ],
      }
    },
  })
}
const children = [viewer(1), viewer(2)]
const broken = factory({
  create() {
    throw new Error('failed acquisition')
  },
})
await graph.configure([area])
const projection = graph.observe(views)
const choice = graph.observe(selected)
for (const test of cases.replacements) {
  revision = test.revision
  if (test.children === null) {
    await assert.rejects(
      graph.replace(area, [children[1], broken]),
      /failed acquisition/
    )
  } else {
    await graph.replace(
      area,
      test.children.map((label) => children[label - 1])
    )
  }
  assert.deepEqual(
    projection.value.map((x) => x.label),
    test.labels
  )
  assert.deepEqual(
    projection.value.map((x) => x.birth),
    test.births
  )
  assert.equal(live, Number(test.labels.length > 0))
  const result = choice.value
  assert.equal(
    result.kind === 'ready' ? String(result.value.label) : result.kind,
    test.resolution
  )
}
await graph.dispose()
assert.equal(live, 0)
