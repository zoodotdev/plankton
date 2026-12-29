import assert from 'node:assert/strict'
import * as captured from '../.lake/sync-variant/platform'
import * as tiny from '../tiny/platform'

function exercise(P: typeof tiny | typeof captured) {
  const graph = new P.Registry()
  const numbers = P.facet('numbers', (values: readonly number[]) => values)
  const notices: number[] = []
  let current = 1
  const resource = P.owner<number>()({
    dependencies: {},
    create: () => ({
      get exports() {
        return current
      },
    }),
    items: () => [],
  })
  const consumer = P.owner<number>()({
    dependencies: { resource },
    create: ({ resource }) => ({ exports: resource }),
    items: (value) => [P.contribute(numbers, () => value)],
  })
  const watcher = P.owner<undefined>()({
    dependencies: {},
    create: () => ({ exports: undefined }),
    items: () => [],
    watch: (_, read) => read(numbers)((values) => notices.push(...values)),
  })
  graph.configure([resource])
  current = 2
  graph.configure([consumer, watcher])
  graph.configure([consumer])

  let fail = false
  let delivered = 0
  const failure = new Error('listener')
  const stopA = graph.observe(numbers)(() => {
    if (fail) {
      throw failure
    }
  })
  const stopB = graph.observe(numbers)(() => {
    delivered++
  })
  fail = true
  assert.throws(
    () => graph.refresh(),
    (error: unknown) => {
      if (error instanceof AggregateError) {
        assert.deepEqual(error.errors, [failure])
        assert.equal(delivered, 2)
      } else {
        assert.equal(error, failure)
        assert.equal(delivered, 1)
      }
      return true
    }
  )
  stopA()
  stopB()

  // The first read can throw for either capture strategy.
  let disposed = 0
  const broken = P.owner<number>()({
    dependencies: {},
    create: () => ({
      get exports(): number {
        throw new Error('read')
      },
      dispose() {
        disposed++
      },
    }),
    items: () => [],
  })
  assert.throws(() => graph.configure([broken]), /read/)
  assert.equal(disposed, 1)
  const retained = graph.get(numbers)
  graph.configure([])
  return { notices, delivered, retained }
}

assert.deepEqual(exercise(tiny), { notices: [2], delivered: 1, retained: [2] })
assert.deepEqual(exercise(captured), {
  notices: [1, 1],
  delivered: 2,
  retained: [1],
})
console.log(
  'Synchronous profiles matched export, removal, refresh failure and rollback policies.'
)
