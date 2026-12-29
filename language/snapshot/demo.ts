import assert from 'node:assert/strict'
import {
  configure,
  p_app,
  p_editing,
  p_loud,
  p_paper,
  p_quiet,
  p_sidebar,
  replace,
  watch_editor,
} from './generated'

const original = configure(p_app)
const quiet = replace(original, p_sidebar, p_quiet)
const renamed = quiet.update(p_paper, { title: 'Assembly' })
const loud = replace(renamed, p_sidebar, p_loud)

// Sample the entire history after the final edit. No subscription or replay.
assert.deepEqual(p_editing.read(original), {
  kind: 'ready',
  value: { title: 'Sketch' },
})
assert.deepEqual(p_editing.read(loud), {
  kind: 'ready',
  value: { title: 'Assembly' },
})
assert.equal(watch_editor(configure([], loud)), undefined)
for (const version of [original, quiet, renamed, loud]) {
  console.log(watch_editor(version))
}
