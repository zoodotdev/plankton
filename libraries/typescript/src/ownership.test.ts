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

it('keeps the full dependency chain live until asynchronous cleanup finishes', async () => {
  const events: string[] = []
  const hooks = (name: string) => ({
    start: () => async () => {
      await Promise.resolve()
      events.push(`stop ${name}`)
    },
    dispose: async () => {
      await Promise.resolve()
      events.push(`dispose ${name}`)
    },
  })
  const grid = factory({ create: () => hooks('grid') })
  const feed = factory({ dependencies: { grid }, create: () => hooks('feed') })
  const board = factory({
    dependencies: { feed },
    create: () => hooks('board'),
  })
  const root = slot([board])
  const app = new Registry()
  await app.configure([root])
  await app.replace(root, [grid])
  expect(events).toEqual([
    'stop board',
    'dispose board',
    'stop feed',
    'dispose feed',
  ])
  await app.dispose()
  expect(events.slice(4)).toEqual(['stop grid', 'dispose grid'])
})

it('rolls back only acquired consumers and keeps a retained dependency live', async () => {
  const events: string[] = []
  const hooks = (name: string) => ({
    dispose() {
      events.push(name)
    },
  })
  const grid = factory({ create: () => hooks('grid') })
  const feed = factory({ dependencies: { grid }, create: () => hooks('feed') })
  const board = factory({
    dependencies: { feed },
    create: () => hooks('board'),
  })
  const broken = factory({
    dependencies: { board },
    create: () => {
      throw new Error('broken')
    },
  })
  const root = slot([grid])
  const app = new Registry()
  await app.configure([root])
  await expect(app.replace(root, [broken])).rejects.toThrow('broken')
  expect(events).toEqual(['board', 'feed'])
  await app.dispose()
  expect(events).toEqual(['board', 'feed', 'grid'])
})

it('prioritizes constructor captures when a failed draft also owns its dependency', async () => {
  const events: string[] = []
  const feed = factory({
    create: () => ({
      dispose() {
        events.push('feed')
      },
    }),
  })
  const board = factory({
    dependencies: { feed },
    create: () => ({
      items: [feed],
      dispose() {
        events.push('board')
      },
    }),
  })
  const app = new Registry()
  await expect(app.configure([board])).rejects.toThrow(
    'Cyclic Factory lifetimes'
  )
  expect(events).toEqual(['board', 'feed'])
  await app.dispose()
})

it.each([false, true])(
  'releases a dynamic child before its owner (child registered first = %s)',
  async (earlier) => {
    const events: string[] = []
    const child = factory({
      create: () => ({
        dispose() {
          events.push('child')
        },
      }),
    })
    const parent = factory({
      create: () => ({
        items: [[child]],
        dispose() {
          events.push('parent')
        },
      }),
    })
    const app = new Registry()
    await app.configure(earlier ? [child, parent] : [parent])
    await app.dispose()
    expect(events).toEqual(['child', 'parent'])
  }
)
