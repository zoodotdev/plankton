import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { cpSync, existsSync, mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { delimiter, join, resolve } from 'node:path'

const root = resolve(import.meta.dirname, '..')
const work = mkdtempSync(join(tmpdir(), 'plankton-apps-'))
const env = { ...process.env }
for (const key of Object.keys(env)) {
  if (/^(LEAN|LAKE|ELAN|NODE_PATH|npm_config_local_prefix)/i.test(key)) {
    delete env[key]
  }
}
env.PATH = [join(root, 'node_modules/.bin'), ...env.PATH.split(delimiter)]
  .filter(
    (dir) =>
      dir &&
      !['lean', 'lake', 'elan'].some((name) => existsSync(join(dir, name)))
  )
  .join(delimiter)

// Consumers can only resolve the staged native source or packed npm files.
// No existing dist, target, elm-stuff or parent workspace is copied.
function copy(path) {
  cpSync(join(root, path), join(work, path), { recursive: true })
}
function run(dir, command, ...args) {
  return execFileSync(command, args, {
    cwd: resolve(work, dir),
    env,
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'inherit'],
  })
}
const expected = `Courtyard joins | Solar feed connected
Seed swap in the courtyard
Bike co-op joins | Solar feed still live
Surplus solar! Charge your bike for free
Courtyard leaves | Solar feed still live
Seed swap in the courtyard
Bike co-op leaves | Solar feed disconnected
`
function check(name, output) {
  assert.equal(output, expected, name)
  console.log(name, output.trim().split('\n').join(' → '))
}

try {
  run(
    '.',
    'sh',
    '-ec',
    'for name in lean lake elan; do if command -v "$name"; then exit 1; fi; done'
  )
  // Pack the real npm distribution, including its type declarations.
  const archive = run(
    root,
    'npm',
    'pack',
    '--silent',
    '--workspace',
    'plankton',
    '--pack-destination',
    work
  )
    .trim()
    .split('\n')
    .at(-1)
  run('.', 'mkdir', '-p', 'libraries/typescript')
  run(
    '.',
    'tar',
    '-xzf',
    archive,
    '--strip-components=1',
    '-C',
    'libraries/typescript'
  )
  for (const file of [
    'package.json',
    'package-lock.json',
    '.npmrc',
    'main.ts',
  ]) {
    copy(`examples/typescript/${file}`)
  }
  run(
    'examples/typescript',
    'npm',
    'ci',
    '--ignore-scripts',
    '--no-audit',
    '--no-fund'
  )
  run(
    'examples/typescript',
    'node',
    '--input-type=module',
    '-e',
    `
    import { empty, execute, Tape } from 'plankton/ordered'
    if (execute(empty(), [])[0].revision !== 1 || Tape.from([42]).get(0) !== 42)
      throw Error('Invalid ordered exports')
  `
  )
  check(
    'TypeScript',
    run('examples/typescript', 'npm', 'run', '--silent', 'start')
  )

  copy('libraries/rust/Cargo.toml')
  copy('libraries/rust/src')
  for (const file of ['Cargo.toml', 'Cargo.lock', 'src']) {
    copy(`examples/rust/${file}`)
  }
  check('Rust', run('examples/rust', 'cargo', 'run', '--locked', '--quiet'))

  copy('libraries/elm/src')
  for (const file of ['elm.json', 'src', 'run.cjs']) {
    copy(`examples/elm/${file}`)
  }
  run(
    'examples/elm',
    'elm',
    'make',
    '../../libraries/elm/src/Plankton/Changes.elm',
    '../../libraries/elm/src/Plankton/Tape.elm',
    '--output=/dev/null'
  )
  run(
    'examples/elm',
    'elm',
    'make',
    'src/Main.elm',
    '--optimize',
    '--output=main.js'
  )
  check('Elm', run('examples/elm', 'node', 'run.cjs'))

  copy('libraries/forth')
  copy('examples/forth/main.fs')
  check('Forth', run('examples/forth', 'gforth', 'main.fs'))
} finally {
  rmSync(work, { recursive: true, force: true })
}
