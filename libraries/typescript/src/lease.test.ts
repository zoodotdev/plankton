import { expect, it } from 'vitest'
import { factory, leasedFactory, Registry } from './index.js'

it('leases through a dependency, retains it on replacement and stops on the final removal', async () => {
  const events: string[] = []
  const feed = leasedFactory('sun', (name) => {
    events.push(name)
    return () => {
      events.push('stop')
    }
  })
  const view = factory({
    dependencies: { feed },
    create: ({ feed }) => ({ exports: feed.toUpperCase() }),
  })
  const a = new Registry()
  const b = new Registry()
  await a.configure([view, view])
  await b.configure([feed])
  await a.configure([feed])
  await b.dispose()
  expect(events).toEqual(['sun'])
  await a.configure([])
  expect(events).toEqual(['sun', 'stop'])
  await a.configure([view])
  await a.dispose()
  expect(events).toEqual(['sun', 'stop', 'sun', 'stop'])
})

it('does not register a holder on rollback or failed startup', async () => {
  let starts = 0
  let stops = 0
  const feed = leasedFactory(null, () => {
    if (++starts === 1) {
      throw new Error('offline')
    }
    return () => {
      stops++
    }
  })
  const broken = factory({
    create: () => {
      throw new Error('rollback')
    },
  })
  const a = new Registry()
  await expect(a.configure([feed, broken])).rejects.toThrow('rollback')
  expect(starts).toBe(0)
  await expect(a.configure([feed])).rejects.toThrow('offline')
  const b = new Registry()
  await b.configure([feed])
  await b.dispose()
  await a.dispose()
  expect([starts, stops]).toEqual([2, 1])
})
