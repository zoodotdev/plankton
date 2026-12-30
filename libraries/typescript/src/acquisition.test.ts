import { expect, it } from 'vitest'
import {
  contribute,
  type Extension,
  Facet,
  type Factory,
  factory,
  Registry,
  slot,
} from './index.js'

// A group rules out the simple leaf frame. Reconfiguration between edits
// invalidates any nested checkpoint without changing the mounted instances.
async function history(full: boolean) {
  const log: string[] = []
  const notices = new Facet('notices', (values: readonly string[]) => values)
  const resource = (id: string) =>
    factory({
      create: (_, scope) => {
        log.push(`create ${id} ${scope.origin.path}`)
        return {
          exports: id,
          start() {
            log.push(`start ${id}`)
          },
          dispose() {
            log.push(`dispose ${id}`)
          },
        }
      },
    })
  const left = resource('left'),
    right = resource('right'),
    shared = resource('shared')
  const view = (name: string) =>
    factory({
      dependencies: { shared },
      create: ({ shared }) => ({
        items: [contribute(notices, () => shared + name)],
      }),
    })
  const a = view('a'),
    b = view('b')
  const subscriber = factory({ dependencies: { left }, create: () => ({}) })
  const owner = slot()
  const app = new Registry()
  const roots = [left, owner, right, subscriber, ...(full ? [[]] : [])]
  await app.configure(roots)
  async function replace(items: readonly Extension[]) {
    if (full) {
      await app.configure(roots)
    }
    await app.replace(owner, items)
  }
  const read = () => ({
    paths: app.inspect().items.map((i) => i.origin.path),
    values: app.get(notices).slice(),
    trace: log.slice(),
  })
  await replace([a, b])
  const saved = app.inspect()
  const frames = [read()]
  await replace([b])
  frames.push(read())
  const bad = factory({
    create() {
      throw Error('failed')
    },
  })
  await expect(replace([resource('provisional'), bad])).rejects.toThrow(
    'failed'
  )
  frames.push(read())
  const cross = factory({
    create() {
      log.push('create cross')
      return {
        items: [right, left],
        dispose() {
          log.push('dispose cross')
        },
      }
    },
  })
  await replace([cross])
  frames.push(read())
  await replace([])
  await app.replace(left, [a])
  frames.push(read())
  await app.dispose()
  expect(log.filter((e) => e === 'create cross')).toHaveLength(1)
  expect(saved.items.map((i) => i.origin.path)).toEqual(frames[0].paths)
  return { frames, log }
}

it('matches full acquisition through sharing, failure, adopting siblings and switching owner', async () => {
  const local = await history(false)
  expect(local.frames[0].values).toEqual(['shareda', 'sharedb'])
  expect(local.frames[2].values).toEqual(['sharedb'])
  expect(local).toEqual(await history(true))
})

it('skips keyed siblings on both sides of a nested plugin while reinstalling bindings', async () => {
  const probes: string[] = []
  const notices = new Facet('news', (xs: readonly string[]) => xs)
  const shared = factory({ key: 'grid', create: () => ({ exports: 'power' }) })
  function sibling(key: string): Factory {
    return {
      key,
      get dependencies() {
        probes.push(key)
        return { shared }
      },
      create: () => ({ exports: null }),
    }
  }
  const body = slot([], 'body')
  const plug = factory({ key: 'plugin', create: () => ({ items: [[body]] }) })
  const app = new Registry()
  const installs: string[] = []
  const label = (text: string): Extension => ({
    install(sink) {
      installs.push(text)
      sink.contribute(notices, () => text)
    },
  })
  const roots = [
    [sibling('left'), label('before')],
    [plug, [label('after'), sibling('right')]],
  ]
  await app.configure(roots)
  const consumer = factory({
    key: 'live',
    dependencies: { shared },
    create: ({ shared }) => ({ items: [label(shared)] }),
  })
  await app.replace(body, [[consumer]])
  expect(probes).toContain('right')
  probes.length = 0
  installs.length = 0
  await app.replace(slot([], 'body'), [])
  expect(app.get(notices)).toEqual(['before', 'after'])
  await app.replace(body, [[consumer]])
  expect(app.get(notices)).toEqual(['before', 'power', 'after'])
  expect(installs).toEqual(['before', 'after', 'before', 'power', 'after'])
  expect(probes).toEqual([])
  await app.configure(roots)
  expect(probes).toContain('left')
  expect(probes).toContain('right')
  await app.dispose()
})

async function groupedHistory(full: boolean) {
  const app = new Registry()
  const body = slot([], 'body')
  const alternative = slot([], 'alternative')
  const log: string[] = []
  const facet = new Facet('output', (values: readonly string[]) => values)
  const note = (text: string) => contribute(facet, () => text)
  function resource(key: string, children: readonly Extension[] = []) {
    return factory({
      key,
      create: (_, scope) => {
        log.push(`create ${key} ${scope.origin.path}`)
        return {
          items: [note(key), children],
          start() {
            log.push(`start ${key}`)
          },
          dispose() {
            log.push(`dispose ${key}`)
          },
        }
      },
    })
  }
  const right = resource('right')
  const inner = resource('inner')
  const later = resource('later')
  const plugin = resource('plugin', [[body], inner, alternative])
  const provider = resource('provider', [later])
  const roots = [[plugin, [provider, right]]]
  const child = resource('child', [right])
  const discarded = factory({
    key: 'right',
    create() {
      throw Error('root selection lost')
    },
  })
  const conflicting = factory({
    key: 'later',
    dependencies: { extra: resource('extra') },
    create() {
      throw Error('changed captures')
    },
  })
  const read = () => ({
    values: app.get(facet).slice(),
    paths: app.inspect().items.map((row) => row.origin.path),
    log: log.slice(),
  })
  await app.configure(roots)
  const states = [read()]
  for (const items of [
    [],
    [discarded, child],
    [inner],
    [],
    [resource('temp'), plugin],
    [conflicting],
    [later],
    [],
    [child],
    [],
  ]) {
    if (full) {
      await app.configure(roots)
    }
    try {
      await app.replace(body, [items])
    } catch (error) {
      log.push(String(error))
    }
    states.push(read())
  }
  await app.replace(alternative, [note('switched')])
  states.push(read())
  await app.dispose()
  return { states, log }
}

it('resumes the enclosing groups on adoption and preserves rollback and active paths', async () => {
  const observed = await groupedHistory(false)
  expect(observed.states[2].values).toEqual([
    'plugin',
    'child',
    'right',
    'inner',
    'provider',
    'later',
  ])
  expect(observed.log.join(' ')).toContain('Cyclic item dependency')
  expect(observed.log.join(' ')).toContain('Cannot change dependencies')
  expect(observed.log.filter((line) => line === 'dispose temp')).toHaveLength(1)
  expect(observed).toEqual(await groupedHistory(true))
})

it('keeps the published checkpoint when a replayed suffix rejects a draft', async () => {
  const app = new Registry()
  const body = slot([], 'slot')
  const messages = new Facet('notices', (xs: readonly string[]) => xs)
  let reject = false
  let stops = 0
  const guard = {
    install() {
      if (reject) {
        throw Error('rejected')
      }
    },
  }
  const child = factory({
    create: () => ({
      items: [contribute(messages, () => 'added')],
      dispose() {
        stops++
      },
    }),
  })
  await app.configure([[body], guard])
  await app.replace(body, [contribute(messages, () => 'original')])
  reject = true
  await expect(app.replace(body, [child])).rejects.toThrow('rejected')
  expect(app.get(messages)).toEqual(['original'])
  expect(stops).toBe(1)
  reject = false
  await app.replace(body, [child])
  expect(app.get(messages)).toEqual(['added'])
  await app.dispose()
  expect(stops).toBe(2)
})

it('replays across stable overlaps but resumes on a different winner or removal', async () => {
  const registry = new Registry()
  const body = slot([], 'body')
  const facet = new Facet('labels', (xs: readonly string[]) => xs)
  const shared = slot([], 'shared')
  const alternate = slot([], 'shared')
  let probes = 0
  const later: Factory = {
    get dependencies() {
      probes++
      return {}
    },
    create: () => ({
      exports: null,
      items: [shared, contribute(facet, () => 'later')],
    }),
  }
  await registry.configure([[body], later])
  await registry.replace(body, [shared])
  probes = 0
  await registry.replace(body, [contribute(facet, () => 'new'), shared])
  expect(registry.get(facet)).toEqual(['new', 'later'])
  expect(probes).toBe(0)
  await registry.replace(body, [alternate])
  expect(probes).toBeGreaterThan(0)
  probes = 0
  await registry.replace(body, [alternate])
  expect(probes).toBe(0)
  await registry.replace(body, [])
  expect(probes).toBeGreaterThan(0)
  expect(registry.get(facet)).toEqual(['later'])
  await registry.dispose()
})

it('detects a cycle unmasked by removing a shared winner and recovers on retry', async () => {
  const registry = new Registry()
  const winner = slot([], 'key')
  const body = slot([winner])
  const hidden: Factory = {
    key: 'key',
    get dependencies() {
      return { self: hidden }
    },
    create: () => ({ exports: null }),
  }
  await registry.configure([[body], slot([hidden])])
  await registry.replace(body, [winner])
  await registry.replace(body, [winner])
  await expect(registry.replace(body, [])).rejects.toThrow(
    'Cyclic item dependency'
  )
  await registry.replace(body, [winner])
  await registry.dispose()
})
