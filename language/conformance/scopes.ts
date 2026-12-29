import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { effect } from '@preact/signals-core'
import * as R from '../refresh/platform'
import * as S from '../scoped/platform'

type Step = { action: string; value: number; expected: number[] }
type Counts = [number, number]
const histories: [number[], Counts, Counts][] = JSON.parse(
  readFileSync('.lake/version-histories.json', 'utf8')
)

function check<G>(
  name: string,
  Scope: new () => { publish(graph: G): void; close(): void },
  setup: (
    events: number[],
    counts: Counts[]
  ) => {
    versions: G[]
    step: (active: boolean, value: number) => G
  }
) {
  const cases: { subscription: boolean; traces: Step[][] } = JSON.parse(
    readFileSync(`.lake/${name}.json`, 'utf8')
  )
  assert.equal(cases.subscription, true)
  for (const steps of cases.traces) {
    const events: number[] = []
    const { step } = setup(events, [
      [0, 0],
      [0, 0],
      [0, 0],
    ])
    const scope = new Scope()
    let active = false
    for (const event of steps) {
      if (event.action !== 'change') {
        active = event.action !== 'remove'
      }
      scope.publish(step(active, event.value))
      assert.deepEqual(events.splice(0), event.expected)
    }
    scope.close()
    assert.deepEqual(events, [])
  }

  for (const [history, first, second] of histories) {
    const counts: Counts[] = [
      [0, 0],
      [0, 0],
      [0, 0],
    ]
    const events: number[] = []
    const { versions } = setup(events, counts)
    const scope = new Scope()
    const pinned = new Scope()
    pinned.publish(versions[1])
    for (const index of history) {
      scope.publish(versions[index])
      assert.equal(counts[1][0] - counts[1][1], 1 + Number(index === 1))
      assert.equal(counts[2][0] - counts[2][1], Number(index === 2))
    }
    scope.close()
    scope.close()
    assert.deepEqual(counts[1], [first[0] + 1, first[1]])
    assert.deepEqual(counts[2], second)
    pinned.close()
    pinned.close()
    assert.deepEqual(counts[1], [first[0] + 1, first[1] + 1])
  }
  console.log(
    `${name} passed ${cases.traces.length} subscription traces and ${histories.length} two-scope histories`
  )
}

check('Scoped', S.Scope, (events, counts) => {
  const source = S.owner<number>()({
    dependencies: {},
    create: () => 1,
    items: () => [],
  })
  const watcher = S.owner<number>()({
    dependencies: { source },
    create: () => 1,
    items: () => [],
    watch: (token, read) => {
      counts[token][0]++
      const feed = read(source)
      const stop = effect(() => {
        events.push(feed.value)
      })
      return () => {
        stop()
        events.push(0)
        counts[token][1]++
      }
    },
  })
  const empty = S.configure([source])
  const initial = S.configure([watcher], empty)
  const changed = initial.update(watcher, 2)
  return {
    versions: [empty, initial, changed],
    step: (active, value) => (active ? initial : empty).update(source, value),
  }
})

check('Refresh', R.Scope, (events, counts) => {
  const source = R.owner<number>()({
    dependencies: {},
    create: () => 1,
    items: () => [],
  })
  const watcher = R.owner<number>()({
    dependencies: { source },
    create: () => 1,
    items: () => [],
    watch: (token, read) => {
      counts[token][0]++
      const feed = read(source)
      const stop = feed((value) => events.push(value))
      return () => {
        stop()
        events.push(0)
        counts[token][1]++
      }
    },
  })
  const empty = R.configure([source])
  const initial = R.configure([watcher], empty)
  const changed = initial.update(watcher, 2)
  return {
    versions: [empty, initial, changed],
    step: (active, value) => (active ? initial : empty).update(source, value),
  }
})
// A throwing cleanup cannot strand its siblings or be called a second time.
const stops: number[] = []
function owner(id: number) {
  return S.owner<number>()({
    dependencies: {},
    create: () => id,
    items: () => [],
    watch: () => () => {
      stops.push(id)
      if (id === 2) {
        throw new Error('cleanup failed')
      }
    },
  })
}
const scope = new S.Scope()
scope.publish(S.configure([owner(1), owner(2)]))
assert.throws(() => scope.close(), AggregateError)
scope.close()
assert.deepEqual(stops, [2, 1])

const refresh = new R.Scope()
const events: number[] = []
const meter: import('../refresh/runtime').Owner<number> = R.owner<number>()({
  dependencies: {},
  create: () => 7,
  items: () => [],
  watch: (_, read) => read(meter)((value) => events.push(value)),
})
const graph = R.configure([meter])
refresh.publish(graph)
assert.equal(graph.update(meter, 7), graph)
refresh.refresh()
refresh.close()
refresh.refresh()
assert.deepEqual(events, [7, 7])
