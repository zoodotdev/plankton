import { performance } from 'node:perf_hooks'
import { type Extension, type Factory, factory, Registry } from 'plankton'
import { expect, vi } from 'vitest'
import { requireSuccess } from '../../src/lib/editors/testViews'
import type { PluginInstallations } from '../../src/lib/personalPlugins/installations'
import personal, {
  createPersonalPluginsExtension,
} from '../../src/lib/personalPlugins/registry'
import { compilePlugin } from '../../src/lib/personalPlugins/source'
import { pluginStorageFixture } from '../../src/lib/personalPlugins/testSupport'
import { coreRegistryItems } from '../../src/registry/registry'

vi.mock(import('../../src/lang/wasmUtils'), async (original) => ({
  ...(await original()),
  initialiseWasm: () => new Promise<never>(() => {}),
}))
vi.mock('../../src/lib/wasm_lib_wrapper', () => ({}))

class Measured extends Registry {
  calls = 0
  elapsed = 0
  override async replace(owner: Factory, items: readonly Extension[]) {
    const start = performance.now()
    await super.replace(owner, items)
    this.elapsed += performance.now() - start
    this.calls++
  }
}

type Storage = ReturnType<typeof pluginStorageFixture>['storage']
interface Profile {
  afterUpdates?: (
    manager: PluginInstallations,
    storage: Storage
  ) => Promise<void>
  storage: (storage: Storage) => Storage
  reset: () => void
  phases: (active: number, revision: number, calls: number) => unknown
}

export async function runSnapshots(profile?: Profile) {
  const registry = new Measured()
  const fixture = pluginStorageFixture()
  const storage = profile?.storage(fixture.storage) ?? fixture.storage
  const host = createPersonalPluginsExtension(storage)
  let manager!: PluginInstallations
  const capture = factory({
    dependencies: { host },
    create: ({ host }) => {
      manager = host
      return {}
    },
  })
  expect(coreRegistryItems).toContain(personal)
  await registry.configure(
    coreRegistryItems.map((item) =>
      item === personal ? [item, capture] : item
    )
  )
  await manager.settled()
  expect(manager.settings.ready.value).toBe(true)
  // Increase verified bytes without adding commands or guest work.
  const large = process.env.LARGE_SNAPSHOTS === '1'
  const results: Record<string, unknown>[] = []
  const install = async (
    index: number,
    revision = 0,
    expected = revision ? revision + 1 : index + 1
  ) => {
    const id = `plug${index}`
    const metadata = {
      id,
      name: id,
      version: `1.0.${revision}`,
      apiVersion: 1,
      permissions: [],
      ...(!profile && process.env.FLAT === '1'
        ? {}
        : {
            provides: [`${id}/parts`],
            requires: index
              ? [
                  `plug${profile && process.env.STAR === '1' ? 0 : index - 1}/parts`,
                ]
              : [],
          }),
    }
    const padding = large ? `/*${id.padEnd(65532, 'x')}*/` : ''
    const source = requireSuccess(
      await compilePlugin(
        `export default { metadata: ${JSON.stringify(metadata)}, activate(zds) { zds.contribute("command", {id:"test", title:"Test", run() {}}) }}${padding}`
      )
    )
    // Alternate normal updates with starts inside a real verification
    // read. Wait for the timer before starting the activation stopwatch.
    const overlap =
      process.env.OVERLAP_SCAN === '1' && revision >= 32 && revision % 2 === 0
    if (overlap) {
      const started = Promise.withResolvers<void>()
      const check = storage.matchesSnapshot
      let reading = false
      storage.matchesSnapshot = async (reference) => {
        storage.matchesSnapshot = check
        const pending = check(reference)
        reading = true
        started.resolve()
        try {
          return await pending
        } finally {
          reading = false
        }
      }
      await started.promise
      expect(reading).toBe(true)
    }
    profile?.reset()
    registry.calls = registry.elapsed = 0
    const start = performance.now()
    requireSuccess(
      await manager.install(source, { kind: 'snapshot' }, new Set())
    )
    const returned = performance.now() - start
    await manager.settled()
    const total = performance.now() - start
    const active = manager.settings.entries.value.filter(
      (entry) => entry.running
    ).length
    expect(active).toBe(expected)
    results.push({
      phases: profile?.phases(active, revision, registry.calls),
      index,
      revision,
      active,
      total,
      overlap,
      returned,
      calls: registry.calls,
      registry: registry.elapsed,
    })
  }
  for (let i = 0; i < 32; i++) {
    await install(i)
    if ([3, 15, 31].includes(i) || (profile && i === 7)) {
      await install(0, i)
    }
  }
  if (profile && process.env.REPEAT_UPDATES === '1') {
    // Keep the first 32-plugin update and vary the version each time.
    for (let revision = 32; revision < 40; revision++) {
      await install(0, revision, 32)
    }
  }
  // A WebAssembly instance can keep native memory outside the JS heap.
  // Sample before disposal and again after the event loop releases callbacks.
  globalThis.gc?.()
  globalThis.gc?.()
  const live = process.memoryUsage()
  const rss = process.resourceUsage().maxRSS
  await profile?.afterUpdates?.(manager, storage)
  let stopped: NodeJS.MemoryUsage | undefined
  if (large) {
    const provider = manager.settings.entries.peek()[0].installation.id
    requireSuccess(await manager.setEnabled(provider, false))
    await manager.settled()
    expect(manager.settings.entries.peek().some((entry) => entry.running)).toBe(
      false
    )
    await new Promise<void>((resolve) => setTimeout(resolve, 0))
    globalThis.gc?.()
    globalThis.gc?.()
    stopped = process.memoryUsage()
  }
  await registry.dispose()
  await new Promise<void>((resolve) => setTimeout(resolve, 0))
  globalThis.gc?.()
  globalThis.gc?.()
  const released = process.memoryUsage()
  console.log(
    'SNAPSHOT_RESULT',
    JSON.stringify({
      results,
      heap: live.heapUsed,
      rss,
      live,
      stopped,
      released,
    })
  )
}
