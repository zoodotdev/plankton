import assert from 'node:assert/strict'
import { Registry } from '@kittycad/plankton'
import * as onChange from '../.lake/platform'
import * as startup from '../.lake/preact'
import * as captured from '../preact'
import * as everyWrite from '../snapshot/platform'

async function signals(P: typeof captured) {
  const registry = new Registry()
  const seen: number[] = []
  let value = 1
  const owner = P.owner<number>()({
    dependencies: {},
    create: () => ({
      get exports() {
        return value
      },
    }),
    items: (initial) => {
      seen.push(initial)
      value = 2
      return []
    },
    watch: (observed) => {
      seen.push(observed)
      return () => {}
    },
  })
  await registry.configure([owner])
  for (const failure of ['exports', 'children']) {
    const events: string[] = []
    const broken = P.owner<number>()({
      dependencies: {},
      create: () => ({
        get exports() {
          if (failure === 'exports') {
            throw new Error('exports')
          }
          return 42
        },
        async dispose() {
          await Promise.resolve()
          events.push('disposed')
        },
      }),
      items: () => {
        throw new Error('children')
      },
    })
    await assert.rejects(registry.configure([broken]), new RegExp(failure))
    assert.deepEqual(events, ['disposed'])
  }
  await registry.configure([owner])
  await registry.dispose()
  return seen
}

assert.deepEqual(await signals(captured), [1, 1])
assert.deepEqual(await signals(startup), [1, 2])

function retainsVersion<
  O extends { read(graph: G): number },
  G extends { update(owner: O, value: number): G },
>(owner: O, initial: G) {
  const same = initial.update(owner, 1)
  const changed = same.update(owner, 2)
  assert.equal(owner.read(initial), 1)
  assert.equal(owner.read(changed), 2)
  assert.notEqual(same, changed)
  return initial === same
}
const input = { dependencies: {}, create: () => 1, items: () => [] }
const fresh = everyWrite.owner<number>()(input)
const stable = onChange.owner<number>()(input)
assert.equal(retainsVersion(fresh, everyWrite.configure([fresh])), false)
assert.equal(retainsVersion(stable, onChange.configure([stable])), true)
console.log(
  'Signal startup, awaited rollback and snapshot version policies passed.'
)
