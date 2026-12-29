import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { p_paper as refreshPaper } from '../refresh/generated'
import * as R from '../refresh/platform'
import { p_app, p_paper, p_quiet, p_sidebar } from '../scoped/generated'
import * as host from '../scoped/host'
import * as S from '../scoped/platform'

type Step = [view: number, version: number, acquired: number, released: number]
const histories: Step[][] = JSON.parse(
  readFileSync('.lake/shared-histories.json', 'utf8')
)
assert.equal(histories.length, 6 ** 5)

const calls: number[] = []
function acquire(doc: { readonly title: string }) {
  const token = doc.title === 'Sketch' ? 1 : 2
  calls.push(token)
  return () => {
    calls.push(-token)
  }
}

function compare<G>(
  name: string,
  pool: { scope(): { publish(g: G): void; close(): void } },
  first: G,
  second: G
) {
  const views = [pool.scope(), pool.scope()]
  for (const steps of histories) {
    for (const [view, version, start, stop] of steps) {
      if (version === 0) {
        views[view].close()
      } else {
        views[view].publish(version === 1 ? first : second)
      }
      const expected: number[] = []
      if (start) {
        expected.push(start)
      }
      if (stop) {
        expected.push(-stop)
      }
      assert.deepEqual(calls.splice(0), expected)
    }
  }
  console.log(
    `${name} matched ${histories.length} independent shared-resource histories`
  )
}
const original = S.configure([p_paper])
compare(
  'Scoped',
  new S.Pool([S.share(p_paper, acquire)]),
  original,
  original.update(p_paper, { title: 'Assembly' })
)
const snapshot = R.configure([refreshPaper])
compare(
  'Refresh',
  new R.Pool([R.share(refreshPaper, acquire)]),
  snapshot,
  snapshot.update(refreshPaper, { title: 'Assembly' })
)

// Different graphs can retain the same paper. Each editor must still
// observe its own panels, and the shared connection outlives either view.
const opened: AbortController[] = []
const connection = S.share(p_paper, () => {
  const controller = new AbortController()
  opened.push(controller)
  return () => controller.abort()
})
const pool = new S.Pool([connection])
const pinned = pool.scope()
const live = pool.scope()
const graph = S.configure(p_app)
pinned.publish(graph)
live.publish(S.replace(graph, p_sidebar, p_quiet))
assert.equal(opened.length, 1)
assert.equal(host.starts, 2)
assert.deepEqual(host.frames, [
  'Outline: Sketch | Editor: Sketch',
  'Editor: Sketch | Help',
])
live.close()
assert.equal(host.stops, 1)
assert.equal(opened[0].signal.aborted, false)
pinned.close()
assert.equal(host.stops, 2)
assert.equal(opened[0].signal.aborted, true)
assert.equal(p_paper.read(graph).title, 'Sketch')

// Equal values in two distinct tokens, and two pools for the exact same
// token, each have separate lifetimes.
pinned.publish(graph)
live.publish(graph.update(p_paper, p_paper.read(graph)))
const isolated = new S.Pool([connection]).scope()
isolated.publish(graph)
assert.equal(opened.length, 4)
pinned.close()
assert.deepEqual(
  opened.map((x) => x.signal.aborted),
  [true, true, false, false]
)
isolated.close()
live.close()
assert.ok(opened.every((x) => x.signal.aborted))
assert.throws(() => new S.Pool([connection, connection]), /Duplicate/)

function resource(id: number) {
  return S.owner<number>()({
    dependencies: {},
    create: () => id,
    items: () => [],
  })
}
const a = resource(1)
const b = resource(2)
const broken = resource(3)
function record(id: number) {
  calls.push(id)
  return () => {
    calls.push(-id)
  }
}
const failure = new S.Pool([
  S.share(a, record),
  S.share(b, record),
  S.share(broken, () => {
    throw new Error('failed')
  }),
])
const left = failure.scope()
const right = failure.scope()
const stable = S.configure([a])
left.publish(stable)
const draft = S.configure([a, b, broken], stable)
assert.throws(() => right.publish(draft), AggregateError)
assert.throws(() => left.publish(draft), AggregateError)
assert.deepEqual(calls.splice(0), [1, 2, -2, 2, -2])
right.close()
left.close()
assert.deepEqual(calls.splice(0), [-1])

// A failed release cannot strand siblings or cause double cleanup.
const cleanup = new S.Pool([
  S.share(a, record),
  S.share(b, (id) => () => {
    calls.push(-id)
    throw new Error('cleanup failed')
  }),
]).scope()
cleanup.publish(S.configure([a, b]))
assert.throws(() => cleanup.close(), AggregateError)
cleanup.close()
assert.deepEqual(calls, [1, -2, -1])

// A view can leave by publishing a graph without the owner. Closing
// that view again must never release another scope's share.
calls.length = 0
const group = new R.Pool([R.share(refreshPaper, acquire)])
const one = group.scope()
const two = group.scope()
const three = group.scope()
one.publish(snapshot)
two.publish(snapshot)
three.publish(snapshot)
two.publish(R.configure([], snapshot))
two.close()
one.close()
assert.deepEqual(calls, [1])
three.close()
assert.deepEqual(calls, [1, -1])

// Session.open must unwind a partially published view that the caller
// never received. Closing the session must still drain every other view.
const acquired: number[] = []
const failedWatch = S.owner<number>()({
  dependencies: {},
  create: () => 10,
  items: () => [],
  watch: () => {
    throw new Error('start failed')
  },
})
const managed = S.session([
  S.share(failedWatch, (id) => () => {
    acquired.push(id)
  }),
  S.share(a, (id) => () => {
    acquired.push(id)
  }),
  S.share(b, (id) => () => {
    acquired.push(id)
    throw new Error('stop failed')
  }),
])
assert.throws(() => managed.open(S.configure([failedWatch])), AggregateError)
assert.deepEqual(acquired, [10])
managed.open(S.configure([a]))
managed.open(S.configure([b]))
assert.throws(() => managed.close(), AggregateError)
managed.close()
assert.deepEqual(acquired, [10, 2, 1])
