// Bundled against the native library being measured.
import { factory, slot, Registry } from './src/index.ts'
const [size, changed, retained, fallback] = process.argv.slice(2).map(Number)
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
const stable = Array.from({ length: retained }, leaf)
const batch = () => stable.concat(Array.from({ length: changed }, leaf))
const left = batch()
const right = batch()
const owner = slot(left)
const roots = Array.from({ length: size - changed - retained - 1 }, leaf)
roots.splice(Math.floor(roots.length / 2), 0, owner)
if (fallback) {
  roots.push([])
}
const app = new Registry()
await app.configure(roots)
const samples = []
let firstMicroseconds
for (let i = 0; i < 40; i++) {
  const start = performance.now()
  await app.replace(owner, i % 2 ? left : right)
  const us = (performance.now() - start) * 1000
  if (i === 0) {
    firstMicroseconds = us
  } else if (i >= 8) {
    samples.push(us)
  }
}
global.gc()
const liveHeapBytes = process.memoryUsage().heapUsed
await app.dispose()
if (starts !== size - 1 + 40 * changed || stops !== starts) {
  throw Error('missing or duplicate lifetime')
}
console.log(
  JSON.stringify({ firstMicroseconds, samples, liveHeapBytes, starts, stops })
)
