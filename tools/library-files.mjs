import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'

const root = resolve(import.meta.dirname, '..')
const check = process.argv.includes('--check')

// The output list doubles as an allowlist. Generated clients, fixtures and
// benchmark code do not belong in a library.
function emit(input, output, transform = (s) => s) {
  const source = readFileSync(
    resolve(root, 'language/.lake/libraries', input),
    'utf8'
  )
  const path = resolve(root, 'libraries', output)
  const code = transform(source)
  if (!check) {
    writeFileSync(path, code)
  } else if (readFileSync(path, 'utf8') !== code) {
    throw Error(`Stale library file: ${output}. Run npm run generate.`)
  }
}

for (const file of [
  'visit.rs',
  'policy.rs',
  'lifecycle.rs',
  'ordered/changes.rs',
  'ordered/policy.rs',
]) {
  emit(`rust/${file}`, `rust/src/${file}`)
}
for (const file of ['registry.fs', 'policy.fs', 'commit.fs']) {
  emit(`forth/${file}`, `forth/${file}`)
}
for (const file of ['ordered/changes.ts', 'ordered/policy.ts']) {
  emit(`typescript/${file}`, `typescript/src/${file}`, (input) =>
    execFileSync(
      resolve(root, 'node_modules/.bin/biome'),
      ['format', `--stdin-file-path=${file}`],
      { input, encoding: 'utf8', cwd: root }
    )
  )
}
emit('elm/Lifecycle.elm', 'elm/src/Plankton/Lifecycle.elm')
emit('elm/Plankton.elm', 'elm/src/Plankton.elm')
emit('elm/Policy.elm', 'elm/src/Plankton/Policy.elm')
for (const file of ['Changes', 'Ranked', 'Tape', 'TapePolicy']) {
  emit(`elm/ordered/${file}.elm`, `elm/src/Plankton/${file}.elm`, (s) =>
    s
      .replace(/^module /, 'module Plankton.')
      .replace(/^import (Ranked|TapePolicy)\b/gm, 'import Plankton.$1 as $1')
  )
}

emit('c/ranks.h', 'c/ranks.h')
emit('c/policy.inc', 'c/policy.inc')
