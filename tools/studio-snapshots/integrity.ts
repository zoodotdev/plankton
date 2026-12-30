import { readFile, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { expect } from 'vitest'
import type { PluginInstallations } from '../../src/lib/personalPlugins/installations'
import type { PluginStorage } from '../../src/lib/personalPlugins/persistence'

// Exercise the renderer timer and actual scheduler. Damage only a disposable
// fixture file, just after the last member was verified, then restore it.
export function measureIntegrity(dir: string) {
  return async (manager: PluginInstallations, storage: PluginStorage) => {
    const entries = manager.settings.entries.peek()
    const target = entries.at(-1)?.installation.source
    if (target?.kind !== 'snapshot') {
      throw new Error('Expected a snapshot chain')
    }
    const path = join(dir, `${target.reference}.zds.ts`)
    const original = await readFile(path)
    const changed = Buffer.from(original)
    changed[changed.length - 1] ^= 1
    const check = storage.matchesSnapshot
    let complete = Promise.withResolvers<void>()
    let cpu = process.cpuUsage()
    let start = 0
    let count = 0
    const scans: { ms: number; cpuMs: number }[] = []
    storage.matchesSnapshot = async (reference) => {
      if (count++ === 0) {
        cpu = process.cpuUsage()
        start = performance.now()
      }
      const matches = await check(reference)
      if (count === entries.length) {
        const elapsed = process.cpuUsage(cpu)
        scans.push({
          ms: performance.now() - start,
          cpuMs: (elapsed.user + elapsed.system) / 1000,
        })
        count = 0
        // Observe the manager's response after it consumes the last result.
        setTimeout(() => complete.resolve(), 0)
      }
      return matches
    }
    const next = async () => {
      await complete.promise
      complete = Promise.withResolvers<void>()
      return manager.settings.entries.peek().at(-1)?.integrity
    }
    expect(await next()).toBeUndefined()
    await writeFile(path, changed)
    const edited = performance.now()
    expect(await next()).toBe('changed')
    const detectionMs = performance.now() - edited
    expect(
      manager.settings.entries.peek().every((entry) => entry.running)
    ).toBe(true)
    await writeFile(path, original)
    expect(await next()).toBeUndefined()
    storage.matchesSnapshot = check
    globalThis.gc?.()
    globalThis.gc?.()
    console.log(
      'INTEGRITY_RESULT',
      JSON.stringify({
        detectionMs,
        scans,
        after: process.memoryUsage(),
        peak: process.resourceUsage().maxRSS,
      })
    )
  }
}
