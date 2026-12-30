import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { DependencyCycleError, type Factory, plan } from '@kittycad/plankton'
import { configure } from '../snapshot/driver.generated'
import { type Mount, Owner } from '../snapshot/runtime'
import { type Factory as PulseFactory, Registry } from '../tiny/platform'

interface Case {
  bits: number
  roots: number[]
  mode: 0 | 1 | 2
  expected: number[] | null
}

// Identity-based stores can express every mode-zero graph. Tie the edges
// after allocating the nodes so that self references and cycles are possible.
function checkStores({ bits, roots, expected }: Case) {
  const snapshots: Mount[][] = [[], [], []]
  const pulse: PulseFactory[][] = [[], [], []]
  const created: number[] = []
  const owners = snapshots.map(
    (deps, i) =>
      new Owner(
        deps,
        () => created.push(i),
        () => []
      )
  )
  const factories: PulseFactory[] = pulse.map((dependencies, i) => ({
    dependencies,
    mount() {
      created.push(i)
      return { exports: i, items: [] }
    },
  }))
  for (let i = 0; i < 3; i++) {
    for (let j = 0; j < 3; j++) {
      if (bits & (1 << (3 * i + j))) {
        snapshots[i].push(owners[j])
        pulse[i].push(factories[j])
      }
    }
  }
  const registry = new Registry()
  const runs = [
    () => configure(roots.map((i) => owners[i])),
    () => registry.configure(roots.map((i) => factories[i])),
  ]
  for (const run of runs) {
    created.length = 0
    const description = JSON.stringify({ bits, roots })
    if (expected === null) {
      assert.throws(run, /Cyclic snapshot dependency|Cycle/, description)
    } else {
      run()
      assert.deepEqual(created, expected, description)
    }
  }
}

const cases: Case[] = JSON.parse(readFileSync('.lake/plans.json', 'utf8'))
assert.equal(cases.length, 512 * 2 * 3)
for (const { bits, roots, mode, expected } of cases) {
  const edges: Record<string, Factory>[] = [{}, {}, {}]
  const nodes: Factory[] = edges.map((dependencies, i) => ({
    key: String(mode !== 0 && i === 2 ? 1 : i),
    dependencies,
    create() {
      throw new Error('Planning acquired a factory')
    },
  }))
  edges.forEach((row, i) => {
    nodes.forEach((node, j) => {
      if (bits & (1 << (3 * i + j))) {
        row[String(j)] = node
      }
    })
  })
  const selected = mode === 2 ? new Map([['1', nodes[1]]]) : undefined
  const run = () =>
    plan(
      roots.map((i) => nodes[i]),
      selected
    )
  const description = JSON.stringify({ bits, roots, mode })
  if (expected === null) {
    assert.throws(run, DependencyCycleError, description)
  } else {
    const actual = run().map(({ item }) =>
      'create' in item ? nodes.indexOf(item) : -1
    )
    assert.deepEqual(actual, expected, description)
  }
}
const identityCases = cases.filter((row) => row.mode === 0)
identityCases.forEach(checkStores)
console.log(
  `Preact matched ${cases.length} plans. Snapshots and Tiny Pulse each matched ${identityCases.length} identity plans.`
)
