import assert from 'node:assert/strict'
import { type Entry, empty, execute, type Splice } from './changes'

function input(i: number, j: number, value: number): Entry<number> {
  return { handle: 4 * i + j, token: String(i), rank: 'Normal', value }
}
for (const n of [64, 256, 1024]) {
  const insert: Entry<number>[] = []
  for (let i = 0; i < n; i++) {
    insert.push({ owner: String(i), captures: [] })
    for (let j = 0; j < 4; j++) {
      insert.push(input(i, j, j))
    }
  }
  const [start] = execute(empty<number>(), [{ offset: 0, remove: 0, insert }])
  for (const mode of ['near', 'jump', 'front', 'middle', 'grow', 'shrink']) {
    const far = mode === 'near' ? 1 : n - 1
    const resize = mode === 'front' || mode === 'middle'
    const log: Splice<number>[][] = Array.from({ length: 128 }, (_, j) => {
      if (mode === 'grow') {
        return [{ offset: 1, remove: 0, insert: [input(n + j, 0, 100 + j)] }]
      }
      if (mode === 'shrink') {
        return [{ offset: 0, remove: 1, insert: [] }]
      }
      if (resize) {
        return [
          {
            offset: mode === 'front' ? 0 : (5 * n) / 2,
            remove: j % 2,
            insert: j % 2 === 0 ? [input(0, 4 * n, 100 + j)] : [],
          },
        ]
      }
      const i = (j % 2) * far
      return [{ offset: 5 * i + 1, remove: 1, insert: [input(i, 0, 100 + j)] }]
    })
    const times: number[] = []
    for (let r = 0; r < 11; r++) {
      const t = performance.now()
      const end = log.reduce((s, b) => execute(s, b)[0], start)
      const us = (performance.now() - t) * 1000
      if (r >= 2) {
        times.push(us)
      }
      assert.equal(end.revision, 129)
      if (mode === 'grow') {
        assert.deepEqual(end.facets.get(String(n + 127)), [227])
        assert.deepEqual(end.facets.get('0'), [0, 1, 2, 3])
      } else if (mode === 'shrink') {
        assert.equal(end.facets.has('0'), false)
        assert.deepEqual(end.facets.get('25'), [2, 3])
      } else {
        assert.deepEqual(
          end.facets.get('0'),
          resize ? [0, 1, 2, 3] : [226, 1, 2, 3]
        )
        if (!resize) {
          assert.deepEqual(end.facets.get(String(far)), [227, 1, 2, 3])
        }
      }
      assert.deepEqual(start.facets.get('0'), [0, 1, 2, 3])
    }
    console.log('TS', 5 * n, mode, Math.round(times.sort((a, b) => a - b)[4]))
  }
}
