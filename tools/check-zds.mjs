// Exercise the npm archive using a trusted local Studio checkout. Studio's
// resolvers look inside the workspace package, so a node_modules link alone
// would silently test the incumbent implementation.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import {
  cpSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

assert.equal(
  process.versions.node.split('.')[0],
  '24',
  'Run the Studio checks with Node 24'
)
const root = resolve(import.meta.dirname, '..')
const compiled = process.argv.includes('--compiled')
const studio = resolve(
  process.argv.slice(2).find((arg) => arg !== '--compiled') ?? '../zds'
)
const original = join(studio, 'packages/plankton')
const work = mkdtempSync(join(tmpdir(), 'plankton-studio-'))
const target = join(work, 'packages/plankton')
const run = (cmd, ...args) =>
  execFileSync(cmd, args, { cwd: work, stdio: 'inherit' })

// Studio's Vite compiler exposes the TS checker. Compare type-only exports
// as well as runtime names, including ones no current caller happens to use.
function checkExports(incumbent, candidate) {
  const ts = createRequire(join(studio, 'package.json'))(
    'typescript-eslint-typescript'
  )
  const entries = Object.entries(incumbent.exports).map(([name, source]) => [
    join(original, source),
    ...(compiled ? [] : [join(target, source)]),
    join(target, candidate.exports[name].types),
  ])
  const program = ts.createProgram(entries.flat(), {
    moduleResolution: ts.ModuleResolutionKind.Bundler,
    types: [],
    noEmit: true,
  })
  const checker = program.getTypeChecker()
  function surface(file) {
    const source = program.getSourceFile(file)
    assert.ok(source, file)
    const result = new Set()
    for (const item of checker.getExportsOfModule(
      checker.getSymbolAtLocation(source)
    )) {
      const symbol =
        item.flags & ts.SymbolFlags.Alias
          ? checker.getAliasedSymbol(item)
          : item
      if (symbol.flags & ts.SymbolFlags.Type) {
        result.add(`type ${item.name}`)
      }
      if (
        symbol.flags & ts.SymbolFlags.Value &&
        !item.declarations?.some(ts.isTypeOnlyImportOrExportDeclaration)
      ) {
        result.add(`value ${item.name}`)
      }
    }
    return result
  }
  for (const [old, ...files] of entries) {
    const expected = surface(old)
    assert.ok(expected.size, old)
    for (const file of files) {
      const actual = surface(file)
      for (const name of expected) {
        assert.ok(actual.has(name), `${file} missing ${name}`)
      }
    }
  }
}

try {
  const pack = execFileSync(
    'npm',
    [
      'pack',
      '--silent',
      '--workspace',
      '@kittycad/plankton',
      '--pack-destination',
      work,
    ],
    { cwd: root, encoding: 'utf8' }
  )
    .trim()
    .split('\n')
    .at(-1)
  mkdirSync(target, { recursive: true })
  run('tar', '-xzf', pack, '--strip-components=1', '-C', target)
  const manifest = (dir) =>
    JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8'))
  const candidate = manifest(target)
  assert.equal(candidate.name, '@kittycad/plankton')
  for (const path of Object.keys(manifest(original).exports)) {
    assert.ok(Object.hasOwn(candidate.exports, path), path)
  }
  if (!compiled) {
    // Source-mode white-box checks only. The distribution contains dist alone.
    cpSync(join(root, 'libraries/typescript/src'), join(target, 'src'), {
      recursive: true,
      filter: (file) => !/\.(test|spec)\.tsx?$/.test(file),
    })
  }
  checkExports(manifest(original), candidate)
  for (const file of readdirSync(studio)) {
    if (
      /\.ts$/.test(file) ||
      [
        '.env.development',
        'package.json',
        'tsconfig.json',
        'tsconfig.node.json',
        'src',
        'e2e',
        'types',
      ].includes(file)
    ) {
      cpSync(join(studio, file), join(work, file), { recursive: true })
    }
  }
  if (compiled) {
    // Force normal package resolution for every app caller. Studio's own
    // white-box package tests import internals, so run those in source mode.
    const configPath = join(work, 'tsconfig.json')
    const config = JSON.parse(readFileSync(configPath, 'utf8'))
    delete config.compilerOptions.paths.plankton
    writeFileSync(configPath, JSON.stringify(config))
  } else {
    for (const file of readdirSync(join(original, 'src'), {
      recursive: true,
    })) {
      if (/\.(test|spec)\.tsx?$/.test(file)) {
        cpSync(join(original, 'src', file), join(target, 'src', file))
      }
    }
  }
  symlinkSync(join(studio, 'public'), join(work, 'public'))
  // Vite resolves linked Wasm outside the project to a dev-server URL.
  mkdirSync(join(work, 'rust'))
  for (const file of readdirSync(join(studio, 'rust'))) {
    const source = join(studio, 'rust', file)
    const destination = join(work, 'rust', file)
    if (file === 'kcl-wasm-lib') {
      cpSync(source, destination, { recursive: true })
    } else if (file !== 'target') {
      symlinkSync(source, destination)
    }
  }
  for (const file of readdirSync(join(studio, 'packages'))) {
    if (file !== 'plankton') {
      symlinkSync(join(studio, 'packages', file), join(work, 'packages', file))
    }
  }
  mkdirSync(join(work, 'node_modules'))
  for (const file of readdirSync(join(studio, 'node_modules'))) {
    if (file !== 'plankton' && !file.startsWith('.')) {
      symlinkSync(
        join(studio, 'node_modules', file),
        join(work, 'node_modules', file)
      )
    }
  }
  symlinkSync(target, join(work, 'node_modules/plankton'))
  const bin = join(studio, 'node_modules/.bin')
  const tests = readdirSync(join(work, 'src'), { recursive: true })
    .filter((file) => /\.(test|spec)\.tsx?$/.test(file))
    .map((file) => join('src', file))
    .filter((file) =>
      /from\s+['"]plankton(?:\/[^'"]*)?['"]/.test(
        readFileSync(join(work, file), 'utf8')
      )
    )
  assert.ok(tests.length)
  console.log('Studio tests importing Plankton:', tests.length)
  run(join(bin, 'tsc'), '--noEmit', '--pretty', 'false')
  run(
    join(bin, 'vitest'),
    'run',
    '--mode=development',
    '--maxWorkers=4',
    '--reporter=dot',
    ...(compiled ? [] : ['packages/plankton/src']),
    ...tests
  )
} finally {
  rmSync(work, { recursive: true, force: true })
}
