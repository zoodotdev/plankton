import assert from 'node:assert/strict'
import {
  p_app,
  p_editing,
  p_editor,
  p_loud,
  p_quiet,
  p_sidebar,
} from './generated'
import { Registry } from './platform'

const graph = new Registry()
graph.configure(p_app)
const doc = graph.get(p_editing)
assert.ok(doc.kind === 'ready')
const paint = () => graph.sample(p_editor)
const frames = [paint()]
graph.replace(p_sidebar, p_quiet)
frames.push(paint())
doc.value.title = 'Assembly'
frames.push(paint())
graph.replace(p_sidebar, p_loud)
frames.push(paint())
graph.configure([])
assert.equal(paint(), undefined)
console.log(frames.join('\n'))
