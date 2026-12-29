import assert from 'node:assert/strict'

// Count the observations independently from the inputs, including every fork.
export function coverage(inputs, expected, actual) {
  assert.equal(inputs.version, 1)
  const adaptive = inputs.cases.reduce(
    (total, [width, ...indices]) =>
      total + (indices.length + 1) * (width ? 2 : 1),
    0
  )
  const ordered = (inputs.batches.length - 1) * 2
  assert.ok(adaptive > 0 && ordered > 0, 'empty conformance suite')
  assert.equal(adaptive, inputs.adaptiveFrames)
  assert.equal(ordered, inputs.orderedFrames)
  const lines = expected.split('\n')
  assert.equal(lines.pop(), '')
  assert.equal(lines.length, adaptive + ordered)
  if (actual !== expected) {
    const got = actual.split('\n')
    const i = lines.findIndex((line, index) => got[index] !== line)
    throw Error(
      i < 0
        ? 'unexpected trailing output or missing newline'
        : `frame ${i + 1}: expected ${lines[i].slice(0, 120)}, received ${got[i]?.slice(0, 120)}`
    )
  }
  return { adaptive, ordered, matched: adaptive + ordered }
}

export function timings(label, text) {
  const samples = {}
  const missing = new Set()
  for (const workload of [
    'near',
    'jump',
    'front',
    'middle',
    'grow',
    'shrink',
  ]) {
    for (const width of [320, 1280, 5120]) {
      missing.add(`${workload}/${width}`)
    }
  }
  for (const line of text.trim().split('\n')) {
    const [source, width, workload, us, ...extra] = line.split(/\s+/)
    const key = `${workload}/${width}`
    assert.ok(
      source === label && extra.length === 0 && missing.delete(key),
      `unknown or duplicate measurement: ${line}`
    )
    assert.ok(/^[1-9]\d*$/.test(us) && Number.isSafeInteger(Number(us)), line)
    samples[key] = Number(us)
  }
  assert.equal(missing.size, 0, `missing measurements: ${[...missing]}`)
  return samples
}

// A 16x wider tape should not require a full scan on every resize.
// Leave room for scheduler noise and timer resolution on shared runners.
export function checkScaling(samples) {
  for (const mode of ['front', 'middle', 'grow', 'shrink']) {
    assert.ok(
      samples[`${mode}/5120`] <= 8 * samples[`${mode}/320`] + 250,
      `${mode} exceeds the resize scaling budget`
    )
  }
}
