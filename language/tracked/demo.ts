import assert from 'node:assert/strict'
import { frames, lifetime } from '../host'
import { p_app, p_editing, p_loud, p_quiet, p_sidebar } from './generated'
import { Registry } from './platform'

const graph = new Registry()
graph.configure(p_app)
const doc = graph.get(p_editing)
assert.ok(doc.kind === 'ready')
graph.replace(p_sidebar, p_quiet)
doc.value.rename('Assembly')
assert.equal(frames.length, 3)
graph.replace(p_sidebar, p_loud)
graph.configure([])
doc.value.rename('closed')
assert.equal(frames.length, 4)
assert.deepEqual(lifetime, [
  'open',
  'attach',
  'attach',
  'detach',
  'attach',
  'detach',
  'stop',
  'detach',
  'close',
])
console.log(frames.join('\n'))
