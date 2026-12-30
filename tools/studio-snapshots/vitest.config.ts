import { resolve } from 'node:path'
import { defineConfig } from 'vitest/config'
import studio from '../../vitest.config'

// An explicit entry point lets the same app graph exercise an unpacked build.
const entry = process.env.PLANKTON_ENTRY
export default defineConfig({
  ...studio,
  resolve: entry ? { alias: { plankton: resolve(entry) } } : undefined,
  test: {
    ...studio.test,
    projects: undefined,
    include: [
      process.env.PROFILE === '1'
        ? 'scripts/snapshot-perf/recovery.test.ts'
        : 'scripts/snapshot-perf/registry.test.ts',
    ],
    reporters: ['default'],
  },
})
