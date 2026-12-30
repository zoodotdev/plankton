import { performance } from 'node:perf_hooks'
import { type Extension, type Factory, factory, Registry } from 'plankton'
import { expect, it, vi } from 'vitest'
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

it('installs snapshots and updates their provider', async () => {
  const registry = new Measured()
  const fixture = pluginStorageFixture()
  const host = createPersonalPluginsExtension(fixture.storage)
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
  const results = []
  const install = async (index: number, revision = 0) => {
    const id = `plug${index}`
    const metadata = {
      id,
      name: id,
      version: `1.0.${revision}`,
      apiVersion: 1,
      permissions: [],
      ...(process.env.FLAT === '1'
        ? {}
        : {
            provides: [`${id}/parts`],
            requires: index ? [`plug${index - 1}/parts`] : [],
          }),
    }
    const source = requireSuccess(
      await compilePlugin(
        `export default { metadata: ${JSON.stringify(metadata)}, activate(zds) { zds.contribute("command", {id:"test", title:"Test", run() {}}) }}`
      )
    )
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
    expect(active).toBe(revision ? revision + 1 : index + 1)
    results.push({
      index,
      revision,
      active,
      total,
      returned,
      calls: registry.calls,
      registry: registry.elapsed,
    })
  }
  for (let i = 0; i < 32; i++) {
    await install(i)
    if ([3, 15, 31].includes(i)) {
      await install(0, i)
    }
  }
  globalThis.gc?.()
  console.log(
    'SNAPSHOT_RESULT',
    JSON.stringify({
      results,
      heap: process.memoryUsage().heapUsed,
      rss: process.resourceUsage().maxRSS,
    })
  )
  await registry.dispose()
}, 60000)
