import assert from 'node:assert/strict'
import * as refreshHost from '../refresh/host'
import * as refresh from '../refresh/shared.generated'
import * as signalsHost from '../scoped/host'
import * as signals from '../scoped/shared.generated'

type Host = {
  events: string[]
  frames: string[]
  starts: number
  stops: number
}
type Session<G> = {
  open(graph: G): { publish(next: G): void; close(): void }
  close(): void
}

// Drive the application entirely through its generated exports.
function exercise<G>(
  createSession: () => Session<G>,
  original: G,
  quiet: G,
  renamed: G,
  host: Host
) {
  const session = createSession()
  assert.deepEqual(host.events, [])
  const left = session.open(original)
  const right = session.open(quiet)
  assert.deepEqual(host.events, ['+Sketch', '+view1', '+view2'])
  assert.equal(host.starts, 2)
  right.publish(renamed)
  assert.deepEqual(host.frames, [
    'Outline: Sketch | Editor: Sketch',
    'Editor: Sketch',
    'Editor: Assembly',
  ])
  assert.equal(host.starts, 2)
  assert.deepEqual(host.events.slice(3), ['+Assembly'])
  left.close()
  left.close()
  assert.equal(host.stops, 1)
  assert.deepEqual(host.events.slice(4), ['-view2', '-Sketch'])
  assert.throws(() => left.publish(original), /Closed view/)
  session.close()
  session.close()
  assert.equal(host.stops, 2)
  assert.deepEqual(host.events.slice(6), ['-view1', '-Assembly'])
  assert.throws(() => session.open(original), /Closed session/)
  assert.throws(() => right.publish(original), /Closed view/)

  // A new session owns a separate pool, even for identical versions.
  const a = createSession()
  const b = createSession()
  a.open(quiet)
  a.open(quiet)
  b.open(quiet)
  a.close()
  assert.equal(host.stops, 4)
  assert.deepEqual(host.events.slice(8), [
    '+Sketch',
    '+view3',
    '+Sketch',
    '+view4',
    '-view3',
    '-Sketch',
  ])
  b.close()
  assert.equal(host.stops, 5)
  assert.deepEqual(host.events.slice(-2), ['-view4', '-Sketch'])
}

const original = signals.configure(signals.p_app)
const quiet = signals.replace(original, signals.p_sidebar, [])
exercise(
  signals.createSession,
  original,
  quiet,
  quiet.update(signals.p_paper, { title: 'Assembly' }),
  signalsHost
)
const first = refresh.configure(refresh.p_app)
const hidden = refresh.replace(first, refresh.p_sidebar, [])
exercise(
  refresh.createSession,
  first,
  hidden,
  hidden.update(refresh.p_paper, { title: 'Assembly' }),
  refreshHost
)
const session = refresh.createSession()
const view = session.open(first)
const before = refreshHost.frames.length
view.refresh()
assert.equal(refreshHost.frames.length, before + 1)
session.close()
assert.throws(() => view.refresh(), /Closed view/)
console.log(
  'Shared declarations generated independent sessions on both scoped platforms.'
)
