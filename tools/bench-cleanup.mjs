// Only use a trusted local revision. Its native code runs in the benchmark.
import { execFileSync } from 'node:child_process'
import {
  cpSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs'
import { resolve, join } from 'node:path'
import { build } from 'esbuild'
function median(values) {
  const xs = values.slice().sort((a, b) => a - b)
  return (
    (xs[Math.floor(xs.length / 2)] + xs[Math.floor((xs.length - 1) / 2)]) / 2
  )
}

const root = resolve(import.meta.dirname, '..')
process.chdir(root)
mkdirSync('reports', { recursive: true })
const work = mkdtempSync(resolve('node_modules', '.cleanup-'))
const baseline =
  process.argv[2] &&
  execFileSync(
    'git',
    [
      'rev-parse',
      '--verify',
      '--end-of-options',
      `${process.argv[2]}^{commit}`,
    ],
    { encoding: 'utf8' }
  ).trim()
const report = {
  platform: process.platform,
  arch: process.arch,
  node: process.version,
  rust: execFileSync('rustc', ['--version'], { encoding: 'utf8' }).trim(),
  revision: execFileSync('git', ['rev-parse', 'HEAD'], {
    encoding: 'utf8',
  }).trim(),
  baseline,
  results: [],
}
async function compile(name, ref) {
  const dir = join(work, name)
  mkdirSync(dir)
  if (ref) {
    const archive = execFileSync(
      'git',
      ['archive', ref, 'libraries/typescript/src', 'libraries/rust'],
      { maxBuffer: 32 * 1024 * 1024 }
    )
    execFileSync('tar', ['-xf', '-', '-C', dir], { input: archive })
  } else {
    for (const part of [
      'typescript/src',
      'rust/src',
      'rust/Cargo.toml',
      'rust/Cargo.lock',
    ]) {
      cpSync(join('libraries', part), join(dir, 'libraries', part), {
        recursive: true,
      })
    }
  }
  const rust = join(dir, 'libraries/rust')
  mkdirSync(join(rust, 'examples'), { recursive: true })
  cpSync('targets/rust/bench-cleanup.rs', join(rust, 'examples/cleanup.rs'))
  const target = resolve('language/.lake/cleanup-bench', name)
  execFileSync(
    'cargo',
    [
      'build',
      '--release',
      '--locked',
      '--example',
      'cleanup',
      '--target-dir',
      target,
    ],
    { cwd: rust, stdio: 'inherit' }
  )
  const ts = join(dir, 'bench.mjs')
  await build({
    stdin: {
      contents: readFileSync('targets/typescript/bench-cleanup.mjs', 'utf8'),
      resolveDir: join(dir, 'libraries/typescript'),
    },
    bundle: true,
    format: 'esm',
    platform: 'node',
    outfile: ts,
  })
  return {
    rust: [join(target, 'release/examples/cleanup')],
    typescript: [process.execPath, '--expose-gc', ts],
  }
}
function run(command, size, changed, retained, fallback) {
  const file = join(work, 'rss')
  const out = execFileSync(
    'python3',
    [
      'tools/peak-rss.py',
      file,
      ...command,
      String(size),
      String(changed),
      String(retained),
      String(Number(fallback)),
    ],
    { encoding: 'utf8' }
  )
  const peakRssBytes = Number(readFileSync(file, 'utf8'))
  const { firstMicroseconds, samples, liveHeapBytes, starts, stops } =
    JSON.parse(out)
  if (
    !(
      peakRssBytes > 0 &&
      firstMicroseconds > 0 &&
      samples.length === 32 &&
      starts === stops &&
      stops === size - 1 + 40 * changed
    )
  ) {
    throw Error('invalid cleanup sample')
  }
  return {
    firstMicroseconds,
    medianMicroseconds: median(samples),
    peakRssBytes,
    liveHeapBytes,
  }
}
try {
  const variants = { current: await compile('current') }
  if (baseline) {
    variants.baseline = await compile('baseline', baseline)
  }
  for (const language of ['rust', 'typescript']) {
    for (const [size, changed, retained = 0, fallback = false] of [
      [256, 1],
      [2048, 1],
      [2048, 64],
      [2048, 1, 1023],
      [2048, 1, 0, true],
      [8192, 1],
    ]) {
      const names = Object.keys(variants)
      const measurements = Object.fromEntries(names.map((name) => [name, []]))
      for (let i = 0; i < 3; i++) {
        for (const name of names) {
          measurements[name].push(
            run(variants[name][language], size, changed, retained, fallback)
          )
        }
        names.reverse()
      }
      for (const [version, runs] of Object.entries(measurements)) {
        const row = {
          language,
          size,
          changed,
          retained,
          fallback,
          version,
          firstMicroseconds: median(runs.map((r) => r.firstMicroseconds)),
          medianMicroseconds: median(runs.map((r) => r.medianMicroseconds)),
          peakRssBytes: median(runs.map((r) => r.peakRssBytes)),
        }
        console.log(row)
        report.results.push({ ...row, runs })
      }
    }
  }
  writeFileSync('reports/cleanup.json', `${JSON.stringify(report, null, 2)}\n`)
} finally {
  rmSync(work, { recursive: true, force: true })
}
