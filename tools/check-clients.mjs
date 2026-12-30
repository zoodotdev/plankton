import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import {
  cpSync,
  existsSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
} from 'node:fs'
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
const expected = `Microgrid connected
Solar feed connected
Seed swap in the courtyard
Surplus solar! Charge your bike for free
Seed swap in the courtyard
Solar feed disconnected
Microgrid disconnected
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
    '@kittycad/plankton',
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
  // Inspect exactly what an npm consumer receives before running the app.
  const unpacked = join(work, 'libraries/typescript')
  const pkg = JSON.parse(readFileSync(join(unpacked, 'package.json'), 'utf8'))
  assert.equal(pkg.name, '@kittycad/plankton')
  assert.equal(pkg.private, undefined)
  assert.equal(pkg.publishConfig.access, 'public')
  assert.deepEqual(readdirSync(unpacked).sort(), [
    'LICENSE',
    'README.md',
    'dist',
    'package.json',
  ])
  assert.equal(
    readFileSync(join(unpacked, 'LICENSE'), 'utf8'),
    readFileSync(join(root, 'LICENSE'), 'utf8')
  )
  for (const file of readdirSync(join(unpacked, 'dist'), {
    recursive: true,
    withFileTypes: true,
  })) {
    if (file.isFile()) {
      assert.match(file.name, /^(?!.*\.(?:test|spec)\.).+\.(?:js|d\.ts)$/)
    }
  }
  for (const entry of Object.values(pkg.exports)) {
    for (const path of [entry.import, entry.types]) {
      assert.ok(existsSync(join(unpacked, path)), path)
    }
  }
  console.log('Verified npm archive', archive)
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
    import { Registry } from '@kittycad/plankton'
    import { openWorkspace } from '@kittycad/plankton/examples/document-workspace'
    const workspace = await openWorkspace()
    if (!(workspace instanceof Registry)) throw Error('Registry identity mismatch')
    await workspace.dispose()
    import { empty, execute, Tape } from '@kittycad/plankton/ordered'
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

  copy('libraries/c')
  copy('examples/c/main.c')
  run(
    'examples/c',
    process.env.CC || 'cc',
    '-std=c11',
    '-Wall',
    '-Wextra',
    '-Werror',
    '-pedantic',
    '-I../../libraries/c',
    '../../libraries/c/plankton.c',
    'main.c',
    '-o',
    'app'
  )
  check('C', run('examples/c', './app'))

  copy('libraries/forth')
  copy('examples/forth/main.fs')
  check('Forth', run('examples/forth', 'gforth', 'main.fs'))
} finally {
  rmSync(work, { recursive: true, force: true })
}
