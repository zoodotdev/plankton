import { expect, it } from 'vitest'
import { factory, Registry, slot } from './index.js'
import { changedOwners, splicePlan } from './lifecycle.generated.js'

it('shares untouched pages across branches without retaining a stale middle', () => {
  const keys = Array.from({ length: 256 }, (_, i) => String(i))
  const original = splicePlan([], keys).pages
  for (const count of [0, 1, 63, 64, 65]) {
    const next = keys.slice()
    next.splice(100, 1, ...Array.from({ length: count }, (_, i) => `new${i}`))
    const edit = splicePlan(original, next)
    expect(edit.pages.flat()).toEqual(next)
    expect(edit.pages[0]).toBe(original[0])
    expect(edit.pages.at(-1)).toBe(original.at(-1))
    const owners = new Map(keys.map((key) => [key, key]))
    expect(
      changedOwners(original, owners, edit).filter((key) => !next.includes(key))
    ).toEqual(['100'])
    expect(original.flat()).toEqual(keys)
    expect(splicePlan(edit.pages, next).pages).toBe(edit.pages)
  }
})

it('keeps the published order through a failed cross-page replacement', async () => {
  const trace: string[] = []
  const make = (id: string) =>
    factory({
      create: () => ({
        start() {
          trace.push(`+${id}`)
        },
        dispose() {
          trace.push(`-${id}`)
        },
      }),
    })
  const leaves = Array.from({ length: 190 }, (_, i) => make(String(i)))
  const owner = slot(leaves)
  const app = new Registry()
  await app.configure([owner])
  trace.length = 0
  const bad = factory({
    create() {
      throw Error('draft failed')
    },
  })
  await expect(app.replace(owner, [make('draft'), bad])).rejects.toThrow(
    'draft failed'
  )
  expect(trace).toEqual(['-draft'])
  trace.length = 0
  const next = leaves.slice()
  next.splice(61, 4, make('a'), make('b'))
  await app.replace(owner, next)
  expect(trace).toEqual(['-64', '-63', '-62', '-61', '+a', '+b'])
  trace.length = 0
  await app.dispose()
  expect(trace).toHaveLength(188)
  expect(trace.slice(123, 128)).toEqual(['-66', '-65', '-b', '-a', '-60'])
})
