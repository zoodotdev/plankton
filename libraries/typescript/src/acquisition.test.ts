import { expect, it } from 'vitest'
import { contribute, Facet, factory, Registry, slot } from './index.js'

// An empty group adds no executable item but forces the reference traversal.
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
  await app.configure(
    full
      ? [left, owner, right, subscriber, []]
      : [left, owner, right, subscriber]
  )
  const read = () => ({
    paths: app.inspect().items.map((i) => i.origin.path),
    values: app.get(notices).slice(),
    trace: log.slice(),
  })
  await app.replace(owner, [a, b])
  const saved = app.inspect()
  const frames = [read()]
  await app.replace(owner, [b])
  frames.push(read())
  const bad = factory({
    create() {
      throw Error('failed')
    },
  })
  await expect(
    app.replace(owner, [resource('provisional'), bad])
  ).rejects.toThrow('failed')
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
  await app.replace(owner, [cross])
  frames.push(read())
  await app.replace(owner, [])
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
