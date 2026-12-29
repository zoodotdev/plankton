const { isDeepStrictEqual } = require('node:util')
const assert = require('node:assert/strict')
const { Elm } = require('../.lake/elm/check-laws.js')
const elm = require('../.lake/Elm.json')
const ts = require('../.lake/TypeScript.json')
const rust = require('../.lake/Rust.json')

assert.deepEqual(require('../.lake/TypeScriptSnapshots.json'), elm)
assert.equal(ts.facets.length, 3619)
assert.equal(ts.traces.length, 324)
assert.equal(ts.replacements.length, 1372)
function snapshots(suite) {
  return suite.traces.map((steps) =>
    steps.map(({ action, value, snapshot }) => ({ action, value, snapshot }))
  )
}
for (const suite of [rust, elm, require('../.lake/Tiny.json')]) {
  assert.deepEqual(suite.facets, ts.facets)
  assert.deepEqual(suite.replacements, ts.replacements)
  assert.deepEqual(snapshots(suite), snapshots(ts))
}

// The native runners have already checked every callback. Compare the two
// verified sequences while retaining differences at attach and removal.
let differences = 0
for (const [index, steps] of ts.traces.entries()) {
  let differs = false
  for (const [i, step] of steps.entries()) {
    const other = rust.traces[index][i]
    if (step.action === 'attach' || step.action === 'remove') {
      differs ||= !isDeepStrictEqual(step.expected, other.expected)
    } else {
      assert.deepEqual(step.expected, other.expected)
    }
  }
  if (differs) {
    differences++
  }
}
console.log(
  `Preact and Rust callback sequences differ on ${differences} of ${ts.traces.length} traces`
)

process.exitCode = 1
const lifetimes = require('../.lake/lifetimes.json')
Elm.CheckLaws.init({ flags: { ...elm, lifetimes } }).ports.report.subscribe(
  (error) => {
    if (error !== null) {
      throw new Error(error)
    }
    console.log(
      `Elm Snapshots passed ${lifetimes.length} lifetime cases, ${elm.facets.length} facet cases and ${elm.traces.length} sampled traces`
    )
    console.log(
      `Five runtimes passed ${ts.replacements.length} slot and service transitions`
    )
    process.exitCode = 0
  }
)
