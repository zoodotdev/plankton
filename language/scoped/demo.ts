import assert from 'node:assert/strict'
import {
  p_app,
  p_editing,
  p_loud,
  p_paper,
  p_quiet,
  p_sidebar,
} from './generated'
import { frames, starts, stops } from './host'
import { configure, replace, Scope } from './platform'

const original = configure(p_app)
const quiet = replace(original, p_sidebar, p_quiet)
const renamed = quiet.update(p_paper, { title: 'Assembly' })
const loud = replace(renamed, p_sidebar, p_loud)
assert.equal(starts, 0)
const scope = new Scope()
for (const graph of [original, quiet, renamed, loud]) {
  scope.publish(graph)
}
scope.close()
scope.close()
assert.equal(starts, 1)
assert.equal(stops, 1)
assert.deepEqual(p_editing.read(original), {
  kind: 'ready',
  value: { title: 'Sketch' },
})
assert.deepEqual(p_editing.read(loud), {
  kind: 'ready',
  value: { title: 'Assembly' },
})
console.log(frames.join('\n'))
