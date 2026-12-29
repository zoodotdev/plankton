import assert from 'node:assert/strict'
import { p_app, p_editing, p_loud, p_quiet, p_sidebar } from './generated'
import { frames } from './host'
import { Registry } from './platform'

const graph = new Registry()
graph.configure(p_app)
const doc = graph.get(p_editing)
assert.ok(doc.kind === 'ready')
graph.replace(p_sidebar, p_quiet)
doc.value.title = 'Assembly'
assert.equal(frames.length, 2)
graph.refresh()
graph.replace(p_sidebar, p_loud)
const retained = graph.get(p_editing)
assert.ok(retained.kind === 'ready')
assert.equal(retained.value, doc.value)
graph.configure([])
graph.refresh()
assert.equal(frames.length, 4)
console.log(frames.join('\n'))
