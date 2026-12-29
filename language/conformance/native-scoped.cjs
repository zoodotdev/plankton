const assert = require('node:assert/strict')
const { Elm } = require('../.lake/elm/scoped.js')
const flags = require('../.lake/shared-histories.json')
assert.equal(flags.length, 7776)
Elm.ScopedWorkspace.init({ flags }).ports.report.subscribe(
  ({ success, lines }) => {
    assert.ok(success, lines.join('\n'))
    console.log(lines.join('\n'))
  }
)
