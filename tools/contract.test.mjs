import assert from 'node:assert/strict'
import test from 'node:test'
import { coverage, timings, checkScaling } from './contract.mjs'

test('every retained version and probe must match in order', () => {
  const inputs = {
    version: 1,
    cases: [[0], [1, 0]],
    batches: [[], null],
    adaptiveFrames: 5,
    orderedFrames: 2,
  }
  const frames = '0\n1\n2\n3\n4\n5\n6\n'
  assert.equal(coverage(inputs, frames, frames).matched, 7)
  for (const bad of [
    frames.slice(2),
    `${frames}7\n`,
    frames.replace('1', '2'),
    frames.trim(),
  ]) {
    assert.throws(() => coverage(inputs, frames, bad))
  }
  assert.throws(() => coverage({ ...inputs, batches: [[]] }, frames, frames))
})

test('timings are complete, unique, positive and attributed to one target', () => {
  const grid = [320, 1280, 5120].flatMap((n) =>
    ['near', 'jump', 'front', 'middle', 'grow', 'shrink'].map(
      (mode) => `TS ${n} ${mode} 100`
    )
  )
  const input = grid.join('\n')
  const times = timings('TS', input)
  checkScaling(times)
  assert.throws(() => checkScaling({ ...times, 'grow/5120': 1600 }))
  for (const bad of [
    grid.slice(1).join('\n'),
    `${input}\n${grid[0]}`,
    input.replace('100', '0'),
    input.replace('TS', 'Elm'),
  ]) {
    assert.throws(() => timings('TS', bad))
  }
})
