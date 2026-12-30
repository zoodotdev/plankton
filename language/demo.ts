import assert from 'node:assert/strict'
import { Registry } from '@kittycad/plankton'
import { p_app, p_editing, p_loud, p_quiet, p_sidebar } from './generated'
import { frames, lifetime } from './host'

const registry = new Registry()
await registry.configure(p_app)
const document = registry.required(p_editing)
await registry.replace(p_sidebar, p_quiet)
assert.deepEqual(lifetime, ['open', 'attach', 'attach', 'detach'])
document.rename('Assembly')
await registry.replace(p_sidebar, p_loud)
assert.equal(registry.required(p_editing), document)
assert.deepEqual(frames, [
  'Outline: Sketch | Editor: Sketch',
  'Editor: Sketch | Help',
  'Editor: Assembly | Help',
  'Outline: Assembly | Editor: Assembly',
])
console.log(frames.join('\n'))
await registry.dispose()
assert.deepEqual(lifetime.slice(4), [
  'attach',
  'detach',
  'stop',
  'detach',
  'close',
])
