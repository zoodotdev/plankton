// Run from the repository root with a trusted local baseline revision.
// Only the generated scheduler changes. Both bundles use the current algebra.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { dirname } from 'node:path'
import { build } from 'esbuild'

const file = 'libraries/typescript/src/lifecycle.generated.ts'
const revision = process.argv[2]
if (!revision) {
  throw new Error('Pass the baseline git revision as the first argument')
}

async function scheduler(contents) {
  const bundle = await build({
    stdin: { contents, resolveDir: dirname(file), loader: 'ts' },
    bundle: true,
    write: false,
    platform: 'node',
    format: 'esm',
  })
  const source = Buffer.from(bundle.outputFiles[0].contents).toString('base64')
  return (await import(`data:text/javascript;base64,${source}`)).disposalOrder
}
const baseline = await scheduler(
  execFileSync('git', ['show', `${revision}:${file}`], { encoding: 'utf8' })
)
const current = await scheduler(readFileSync(file, 'utf8'))

const size = 2048
function draft(pulled) {
  const nodes = Array.from({ length: size }, (_, i) => ({
    key: String(i),
    dependencies: new Map(),
    children: [],
    create() {},
  }))
  if (pulled > 0) {
    nodes.at(-1).children.push(nodes[0])
  }
  for (let i = 1; i < pulled; i++) {
    nodes[i].dependencies.set('previous', nodes[i - 1])
  }
  return new Map(nodes.map((node) => [node.key, node]))
}

function compare(pulled) {
  const mounted = draft(pulled)
  const keys = (plan) => plan(mounted).map((node) => node.key)
  assert.deepEqual(keys(current), keys(baseline))
  const times = new Map([
    [baseline, []],
    [current, []],
  ])
  const runs = 40
  for (let batch = 0; batch < 25; batch++) {
    for (const plan of batch % 2 ? [current, baseline] : [baseline, current]) {
      const start = performance.now()
      for (let i = 0; i < runs; i++) {
        assert.equal(plan(mounted).length, size)
      }
      const micros = ((performance.now() - start) * 1000) / runs
      if (batch >= 4) {
        times.get(plan).push(micros)
      }
    }
  }
  const median = (plan) => times.get(plan).sort((a, b) => a - b)[10]
  return {
    pulled,
    baselineUs: median(baseline).toFixed(1),
    currentUs: median(current).toFixed(1),
  }
}
console.table([0, 1, 8, size - 1].map(compare))
