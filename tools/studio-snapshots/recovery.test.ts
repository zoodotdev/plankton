import { mkdtemp, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { expect, it, onTestFinished, vi } from 'vitest'
import { runSnapshots } from './scenario'

// Reads can overlap activation. Module startup is nested
// inside VM creation, so report it separately from the rest of the VM.
const stats = vi.hoisted(() => {
  // Read durations overlap each other and VM startup during prefetch.
  // Count wall time with at least one read outstanding outside VM setup.
  let reads = 0
  let vms = 0
  let last = 0
  let exposed = 0
  function transition(phase: string, delta: number, now: number) {
    if (reads && !vms) {
      exposed += now - last
    }
    last = now
    if (phase === 'read') {
      reads += delta
    }
    if (phase === 'vm') {
      vms += delta
    }
  }
  const samples = new Map<string, number[]>()
  function measure<Args extends unknown[], T>(
    phase: string,
    run: (...args: Args) => Promise<T>
  ) {
    return async (...args: Args) => {
      const start = performance.now()
      transition(phase, 1, start)
      try {
        return await run(...args)
      } finally {
        const end = performance.now()
        transition(phase, -1, end)
        const values = samples.get(phase) ?? []
        values.push(end - start)
        samples.set(phase, values)
      }
    }
  }
  return {
    samples,
    measure,
    exposed: () => exposed,
    reset() {
      exposed = 0
      samples.clear()
    },
  }
})

const { measure, samples } = stats
function profile() {
  return Object.fromEntries(
    [...samples].map(([key, values]) => [
      key,
      { count: values.length, ms: values.reduce((a, b) => a + b, 0) },
    ])
  )
}

vi.mock(import('../../src/lib/personalPlugins/source'), async (load) => {
  const source = await load()
  const compile = stats.measure('compile', source.compilePlugin)
  const cache = new Map<string, Awaited<ReturnType<typeof compile>>>()
  return {
    ...source,
    async compilePlugin(text: string) {
      if (process.env.REUSE_SOURCE !== '1') {
        return compile(text)
      }
      const cached = cache.get(text)
      if (cached) {
        return cached
      }
      const result = await compile(text)
      if (!(result instanceof Error)) {
        cache.set(text, result)
      }
      return result
    },
  }
})
vi.mock(import('../../src/lib/personalPlugins/runtime'), async (load) => {
  const runtime = await load()
  return {
    ...runtime,
    createPluginRuntime: stats.measure('vm', runtime.createPluginRuntime),
  }
})
vi.mock(import('quickjs-emscripten-core'), async (load) => {
  const core = await load()
  const memories = new WeakSet<WebAssembly.Memory>()
  let cached: WebAssembly.Module | undefined
  const create: typeof core.newQuickJSWASMModuleFromVariant = async (
    variant
  ) => {
    if (process.env.REUSE_ENGINE !== '1') {
      return core.newQuickJSWASMModuleFromVariant(variant)
    }
    if (cached) {
      const resolved = await variant
      const base = 'default' in resolved ? resolved.default : resolved
      return core.newQuickJSWASMModuleFromVariant(
        core.newVariant('default' in base ? base.default : base, {
          wasmModule: cached,
        })
      )
    }
    // Test worker only. The bundled variant embeds its binary. Observe the
    // first load, keep just the compiled code and immediately restore the spy.
    const spy = vi.spyOn(WebAssembly, 'instantiate')
    try {
      const first = await core.newQuickJSWASMModuleFromVariant(variant)
      expect(spy).toHaveBeenCalledTimes(1)
      const result = await spy.mock.results[0].value
      if (
        !('module' in result) ||
        !(result.module instanceof WebAssembly.Module)
      ) {
        throw new Error('Expected a compiled QuickJS module')
      }
      cached = result.module
      return first
    } finally {
      spy.mockRestore()
    }
  }
  const timed = stats.measure('module', create)
  return {
    ...core,
    newQuickJSWASMModuleFromVariant: async (
      ...args: Parameters<typeof create>
    ) => {
      const module = await timed(...args)
      const memory = module.getWasmMemory()
      if (memories.has(memory)) {
        throw new Error('Reused plugin memory')
      }
      memories.add(memory)
      return module
    },
  }
})

// Use Studio's file scheduler and snapshot verifier in a fresh directory.
// Reads follow installs in the same worker, so the OS cache may be warm.
let snapshotDir: string
async function diskStorage() {
  const { moduleFsViaModuleImport, StorageName } = await import(
    '../../src/lib/fs-zds'
  )
  const { testFileOperations: files } = await import(
    '../../src/lib/fileSystem/testScheduler'
  )
  const { createFilePluginStorage } = await import(
    '../../src/lib/personalPlugins/persistence'
  )
  const dir = await mkdtemp(join(tmpdir(), 'studio-recovery-'))
  snapshotDir = dir
  onTestFinished(() => rm(dir, { recursive: true, force: true }))
  await moduleFsViaModuleImport({ type: StorageName.NodeFS, options: {} })
  return createFilePluginStorage(
    {
      ...files,
      replace: (from, to) => files.rename(from, to, { overwrite: true }),
    },
    join(dir, 'personal-plugins.toml'),
    (ref) => join(dir, `${ref}.zds.ts`)
  )
}

it('profiles recovery with a fresh VM for every plugin', async () => {
  const disk = process.env.DISK === '1' ? await diskStorage() : undefined
  await runSnapshots({
    ...(process.env.CHECK_INTEGRITY === '1' && disk
      ? {
          afterUpdates: (await import('./integrity')).measureIntegrity(
            snapshotDir
          ),
        }
      : {}),
    storage: (fallback) => {
      const storage = disk ?? fallback
      return {
        ...storage,
        readSnapshot: measure('read', storage.readSnapshot),
        save: measure('save', storage.save),
      }
    },
    reset: stats.reset,
    phases(active, revision, calls) {
      if (revision) {
        expect(samples.get('module')).toHaveLength(active)
        expect(samples.get('vm')).toHaveLength(active)
        const pinned = process.env.SESSION_SNAPSHOTS === '1'
        expect(samples.get('read')?.length ?? 0).toBe(pinned ? 0 : active - 1)
        expect(samples.get('compile')?.length ?? 0).toBe(
          pinned ||
            process.env.REUSE_SOURCE === '1' ||
            process.env.RECOVERY_PREFETCH === '1'
            ? 0
            : active - 1
        )
        expect(calls).toBe(2)
      }

      return {
        ...profile(),
        ...(process.env.SESSION_SNAPSHOTS === '1'
          ? { pinnedConsumers: { count: revision ? active - 1 : 0, ms: 0 } }
          : {}),
        readOutsideVm: { count: 1, ms: stats.exposed() },
      }
    },
  })
}, 60000)
