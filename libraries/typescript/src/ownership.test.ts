import { expect, it } from 'vitest'
import { factory, Registry, slot } from './index.js'

it('keeps one dependency through a handoff, overlapping paths and a rejected graph', async () => {
  const events: string[] = []
  const feed = factory({
    create: () => ({
      start() {
        events.push('start')
        return () => {
          events.push('stop')
        }
      },
    }),
  })
  const board = () => factory({ dependencies: { feed }, create: () => ({}) })
  const broken = factory({
    create: () => {
      throw new Error('rollback')
    },
  })
  const a = board()
  const b = board()
  const root = slot([a])
  const app = new Registry()
  await app.configure([root])
  await app.replace(root, [b])
  await app.replace(root, [a, b, a])
  await app.replace(root, [a])
  await expect(app.replace(root, [broken])).rejects.toThrow('rollback')
  expect(events).toEqual(['start'])
  await app.replace(root, [])
  expect(events).toEqual(['start', 'stop'])
  await app.replace(root, [b])
  await app.dispose()
  expect(events).toEqual(['start', 'stop', 'start', 'stop'])
})

it('keeps failed startup local to its registry', async () => {
  let starts = 0
  let stops = 0
  const feed = factory({
    create: () => ({
      start() {
        if (++starts === 1) {
          throw new Error('offline')
        }
        return () => {
          stops++
        }
      },
    }),
  })
  const a = new Registry()
  const b = new Registry()
  await expect(a.configure([feed])).rejects.toThrow('offline')
  await b.configure([feed])
  await b.dispose()
  await a.dispose()
  expect([starts, stops]).toEqual([2, 1])
})
