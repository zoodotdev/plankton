// Bundled against the native library being measured.
import { factory, slot, Registry } from './src/index.ts'
const [size, changed] = process.argv.slice(2).map(Number)
let starts = 0
let stops = 0
const leaf = () =>
  factory({
    create: () => ({
      start() {
        starts++
        return () => {
          stops++
        }
      },
    }),
  })
const left = Array.from({ length: changed }, leaf)
const right = Array.from({ length: changed }, leaf)
const owner = slot(left)
const roots = Array.from({ length: size - changed - 1 }, leaf)
roots.splice(Math.floor(roots.length / 2), 0, owner)
const app = new Registry()
await app.configure(roots)
const samples = []
for (let i = 0; i < 40; i++) {
  const start = performance.now()
  await app.replace(owner, i % 2 ? left : right)
  if (i >= 8) {
    samples.push((performance.now() - start) * 1000)
  }
}
global.gc()
const liveHeapBytes = process.memoryUsage().heapUsed
await app.dispose()
if (starts !== size - 1 + 40 * changed || stops !== starts) {
  throw Error('missing or duplicate lifetime')
}
console.log(JSON.stringify({ samples, liveHeapBytes, starts, stops }))
