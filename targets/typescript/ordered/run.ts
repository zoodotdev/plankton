import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { batches } from './batches'
import { cases } from './cases'
import { empty, execute } from './changes'
import { Tape } from './tape'

// Check the portable input for new targets against the typed native corpus.
// The native form omits absent keys. Empty strings are real binding keys.
const inputs = process.env.INPUTS
assert(inputs)
const portable = JSON.parse(readFileSync(inputs, 'utf8'), (name, value) =>
  name === 'key' && value === null ? undefined : value
)
assert.deepEqual(portable.cases, cases)
assert.deepEqual(portable.batches, batches)

for (const [n, ...indices] of cases) {
  let tape = Tape.from(Array.from({ length: n }, (_, i) => i))
  const versions = [tape]
  for (const [j, i] of indices.entries()) {
    const next = tape.replace(i, 1000 + j)
    assert(next)
    tape = next
    versions.push(tape)
  }
  for (const v of versions) {
    assert.equal(v.replace(n, 0), null)
    assert.equal(v.replace(-1, 0), null)
    const fork = v.replace(0, 2000)
    assert.equal(fork === null, n === 0)
    for (const version of fork ? [v, fork] : [v]) {
      console.log(`${version.credit ?? 'tree'}:${version.values().join(',')}`)
    }
  }
}

let current = empty<number>()
const [probe, ...log] = batches
const history = []
for (const batch of log) {
  const result = execute(current, batch)
  const [next] = result
  history.push(result)
  if (next.revision === current.revision) {
    assert.equal(next, current)
  }
  current = next
}
for (const version of history) {
  for (const [next, work] of [version, execute(version[0], probe)]) {
    const handles = Array.from(next.tape.values()).flatMap((x) =>
      'handle' in x ? [x.handle] : []
    )
    console.log(
      [
        next.revision,
        work.facets,
        work.owners,
        next.facets.get('a') ?? [],
        next.facets.get('b') ?? [],
        ['x', 'y', 'z'].map((k) => next.births.get(k) ?? 0),
        handles,
        Array.from(next.tape.keys(), (key) =>
          Array.from(key, (c) => c.charCodeAt(0)).join(',')
        ).join('/'),
      ].join('|')
    )
  }
}
