import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { contribute, Facet, factory, Registry, slot } from '@kittycad/plankton'
import { effect } from '@preact/signals-core'

interface Case {
  old: number[]
  draft: number[]
  success: boolean
  events: string[]
}

const cases: Case[] = JSON.parse(readFileSync('.lake/lifetimes.json', 'utf8'))
assert.equal(cases.length, 128)
for (const { old, draft, success, events } of cases) {
  const registry = new Registry()
  const actual: string[] = []
  const left = new Facet('left', (xs: readonly number[]) => xs)
  const right = new Facet('right', (xs: readonly number[]) => xs)
  const children = [0, 1, 2].map((id) =>
    factory({
      create() {
        actual.push(`create(${id})`)
        return {
          items: [contribute(left, () => id), contribute(right, () => id)],
          start() {
            actual.push(`start(${id})`)
            return () => {
              actual.push(`stop(${id})`)
            }
          },
          async dispose() {
            await Promise.resolve()
            actual.push(`dispose(${id})`)
          },
        }
      },
    })
  )
  const owner = slot(old.map((i) => children[i]))
  // Keeping a sentinel installed forces a fresh pair even for empty selections.
  await registry.configure([
    contribute(left, () => -1),
    contribute(right, () => -1),
    owner,
  ])
  const a = registry.observe(left)
  const b = registry.observe(right)
  const stop = effect(() => {
    actual.push(`observe(${a.value.slice(1)})(${b.value.slice(1)})`)
  })
  actual.length = 0
  const items = draft.map((i) => children[i])
  if (success) {
    await registry.replace(owner, items)
  } else {
    const bad = factory({
      create() {
        throw new Error('aborted')
      },
    })
    await assert.rejects(registry.replace(owner, [...items, bad]), /aborted/)
  }
  assert.deepEqual(actual, events, JSON.stringify({ old, draft, success }))
  assert.deepEqual(a.value.slice(1), success ? draft : old)
  assert.deepEqual(b.value, a.value)
  stop()
  await registry.dispose()
}
console.log(
  `TypeScript matched Lean on ${cases.length} replacement and rollback traces`
)
