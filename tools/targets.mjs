import { execFileSync } from 'node:child_process'
import {
  readFileSync,
  writeFileSync,
  readdirSync,
  accessSync,
  mkdirSync,
  rmSync,
} from 'node:fs'
import { resolve } from 'node:path'
import { checkScaling, coverage, timings } from './contract.mjs'

const root = resolve(import.meta.dirname, '..')
const language = resolve(root, 'language')
const tape = resolve(language, '.lake/tape')
const read = (path) => readFileSync(path, 'utf8')
const targets = new Map()
for (const entry of readdirSync(resolve(root, 'targets'), {
  withFileTypes: true,
})) {
  if (!entry.isDirectory()) {
    continue
  }
  const name = entry.name
  const dir = resolve(root, 'targets', name)
  const config = JSON.parse(read(resolve(dir, 'target.json')))
  if (
    !/^[a-z][a-z0-9-]*$/.test(name) ||
    typeof config.label !== 'string' ||
    !/^[A-Za-z0-9-]+$/.test(config.label) ||
    typeof config.nativeEmitter !== 'boolean'
  ) {
    throw Error(`Invalid target manifest in ${dir}`)
  }
  accessSync(resolve(dir, 'driver.sh'))
  targets.set(name, { ...config, dir })
}
if (!targets.size) {
  throw Error('No targets registered')
}
const [action, ...requested] = process.argv.slice(2)
const names = requested.length ? requested : [...targets.keys()].sort()
if (action === 'matrix') {
  console.log(JSON.stringify(names))
  process.exit(0)
}
if (
  !['verify', 'bench'].includes(action) ||
  names.some((name) => !targets.has(name))
) {
  throw Error(`Use verify or bench with any of ${[...targets.keys()]}`)
}
function lake(...args) {
  execFileSync('lake', args, { cwd: language, stdio: 'inherit' })
}
lake('build', 'GenerateTape')
lake('env', 'lean', '--run', 'GenerateTape.lean', '--fixtures')
const inputs = JSON.parse(read(resolve(tape, 'inputs.json')))
const expected = read(resolve(tape, 'expected'))
mkdirSync(resolve(root, 'reports'), { recursive: true })
for (const name of names) {
  const { dir, label, nativeEmitter } = targets.get(name)
  const cwd = resolve(tape, name)
  rmSync(cwd, { recursive: true, force: true })
  mkdirSync(cwd)
  if (nativeEmitter) {
    lake('env', 'lean', '--run', 'GenerateTape.lean', '--emit', name)
  }
  function driver(mode) {
    return execFileSync('sh', [resolve(dir, 'driver.sh'), mode], {
      cwd,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'inherit'],
      maxBuffer: 64 * 1024 * 1024,
      env: {
        ...process.env,
        TARGET: dir,
        INPUTS: resolve(tape, 'inputs.json'),
        PATH: `${resolve(root, 'node_modules/.bin')}:${process.env.PATH}`,
      },
    })
  }
  const frames = driver('verify')
  writeFileSync(resolve(cwd, 'actual'), frames)
  const report = { name, coverage: coverage(inputs, expected, frames) }
  console.log(name, report.coverage)
  if (action === 'bench') {
    report.medianMicroseconds = timings(label, driver('bench'))
    report.peakRssBytes = Number(read(resolve(cwd, 'peak-rss.bytes')))
    if (
      !Number.isSafeInteger(report.peakRssBytes) ||
      report.peakRssBytes <= 0
    ) {
      throw Error('Missing benchmark peak RSS')
    }
    report.platform = process.platform
    report.arch = process.arch
    console.log(name, 'peak RSS bytes', report.peakRssBytes)
    console.table(report.medianMicroseconds)
  }
  writeFileSync(
    resolve(root, 'reports', `${name}.json`),
    `${JSON.stringify(report, null, 2)}\n`
  )
  if (report.medianMicroseconds) {
    checkScaling(report.medianMicroseconds)
  }
}
