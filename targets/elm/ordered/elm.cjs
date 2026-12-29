const { Elm } = require('./bench.js')
const assert = require('node:assert/strict')
const completed = []
for (const n of [64, 256, 1024]) {
  for (const mode of ['near', 'jump', 'front', 'middle', 'grow', 'shrink']) {
    const { ports } = Elm.Bench.init({ flags: [n, mode] })
    let checks = 0
    ports.checked.subscribe((ok) => {
      assert(ok)
      checks++
    })
    const times = []
    for (let r = 0; r < 11; r++) {
      const t = performance.now()
      ports.run.send(null)
      const us = (performance.now() - t) * 1000
      if (r >= 2) {
        times.push(us)
      }
    }
    completed.push(() => assert.equal(checks, 11))
    console.log('Elm', 5 * n, mode, Math.round(times.sort((a, b) => a - b)[4]))
  }
}
process.once('beforeExit', () => {
  for (const verify of completed) {
    verify()
  }
})
