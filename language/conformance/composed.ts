import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { effect, signal } from '@preact/signals-core'
import * as S from '../sampled/platform'
import * as T from '../tracked/platform'

type Step = {
  action: 'mount' | 'attach' | 'change' | 'remove'
  value: number
  expected: number[]
  snapshot: number | null
}
function traces(name: string, subscription: boolean): Step[][] {
  const cases = JSON.parse(readFileSync(`.lake/${name}.json`, 'utf8'))
  assert.equal(cases.subscription, subscription)
  assert.ok(cases.traces.length > 0)
  return cases.traces
}
const tracked = traces('Tracked', true)
const sampled = traces('Sampled', false)
const values = T.facet('values', (xs: readonly number[]) => xs)
for (const steps of tracked) {
  const graph = new T.Registry()
  const value = signal(0)
  const events: number[] = []
  let binding = T.contribute(values, () => value.value)
  const watcher = T.owner<undefined>()({
    dependencies: {},
    create: () => ({ exports: undefined }),
    items: () => [],
    watch: (_, read) => {
      const panels = read(values)
      const stop = effect(() => {
        events.push(...panels.value)
      })
      return () => {
        stop()
        events.push(0)
      }
    },
  })
  graph.configure([binding])
  for (const step of steps) {
    if (step.action === 'remove') {
      graph.configure([binding])
    } else {
      value.value = step.value
      if (step.action === 'mount') {
        binding = T.contribute(values, () => value.value)
      }
      if (step.action !== 'change') {
        graph.configure([binding, watcher])
      }
    }
    assert.deepEqual(events.splice(0), step.expected)
  }
}

const samples = S.facet('values', (xs: readonly number[]) => xs)
for (const steps of sampled) {
  const graph = new S.Registry()
  let reads = 0
  let active = 0
  let value = 0
  let binding = S.contribute(samples, () => value)
  const watcher = S.owner<undefined>()({
    dependencies: {},
    create: () => {
      active++
      return {
        exports: undefined,
        dispose() {
          active--
        },
      }
    },
    items: () => [],
    watch: (_, read) => {
      reads++
      return read(samples)[0]
    },
  })
  graph.configure([binding])
  for (const step of steps) {
    value = step.value
    if (step.action === 'mount') {
      binding = S.contribute(samples, () => value)
    }
    if (step.action !== 'change') {
      graph.configure(step.action === 'remove' ? [binding] : [binding, watcher])
    }
    assert.equal(reads, 0)
    assert.equal(active, Number(step.snapshot !== null))
    assert.equal(graph.sample(watcher) ?? null, step.snapshot)
    assert.equal(reads, active)
    reads = 0
  }
}
const graph = new S.Registry()
let releases = 0
const stable = S.owner<number>()({
  dependencies: {},
  create: () => ({ exports: 42 }),
  items: () => [],
  watch: (x) => x,
})
const broken = S.owner<number>()({
  dependencies: {},
  create: () => ({
    exports: 0,
    dispose() {
      releases++
    },
  }),
  items: () => {
    throw new Error('failed mount')
  },
})
graph.configure([stable])
assert.throws(() => graph.configure([broken]), /failed mount/)
assert.equal(graph.sample(stable), 42)
graph.configure([])
assert.equal(releases, 1)
console.log(
  `Passed ${tracked.length} tracked and ${sampled.length} sampled traces and sampled rollback.`
)
