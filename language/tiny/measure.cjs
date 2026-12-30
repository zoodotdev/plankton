const assert = require('node:assert/strict')
const { readFileSync } = require('node:fs')
const { gzipSync } = require('node:zlib')
const { buildSync, version } = require('esbuild')

function measure(entry, inputs, extraExports = '') {
  const result = buildSync({
    stdin: {
      contents: `export * from "./${entry}"\n${extraExports}`,
      resolveDir: process.cwd(),
    },
    tsconfig: 'tsconfig.json',
    bundle: true,
    platform: 'neutral',
    format: 'esm',
    target: 'es2022',
    minify: true,
    write: false,
    metafile: true,
  })
  const files = Object.keys(result.metafile.inputs)
  if (inputs) {
    assert.deepEqual(files.sort(), [...inputs, '<stdin>'].sort())
  } else {
    assert.equal(
      files.includes('../libraries/typescript/src/registry.ts'),
      entry === 'preact.ts'
    )
    assert.ok(files.some((file) => file.includes('@preact/signals-core/')))
  }
  const [output] = Object.values(result.metafile.outputs)
  assert.deepEqual(output.imports, [])
  const bytes = result.outputFiles[0].contents
  console.log(
    `${entry} (esbuild ${version}): ${bytes.length} minified bytes, ${gzipSync(bytes, { level: 9 }).length} gzip bytes`
  )
}
const runtime = 'tiny/platform.ts'
const generated = 'tiny/runtime.generated.ts'
function count(file) {
  const source = readFileSync(file)
  const lines = source.toString().trimEnd().split('\n').length
  console.log(`${file}: ${lines} lines, ${source.length} source bytes`)
  return lines
}
const total = count(runtime) + count(generated)
console.log(`Tiny Pulse including adapter: ${total} lines`)
// Quoted text is a proxy for templates. Count opaque expressions, type
// names and diagnostics too, and include the renderer in the new total.
function emitterSizes() {
  const groups = {
    shared: ['TypeScriptRuntime', 'GeneratePolicy'],
    preact: ['GeneratePlanner', 'GenerateLifecycle'],
    snapshots: ['TypeScriptSnapshots'],
    profiles: [
      'Profiles',
      'VersionScope',
      'SharedOwnership',
      'TypeScriptPlatforms',
      'GeneratePlatforms',
    ],
    platform: ['TinyPulse'],
    backend: ['Synchronous', 'TypeScriptSync'],
    ir: ['RuntimeIR', 'TypeScriptIR'],
  }
  let total = 0
  let quoted = 0
  let controlSites = 0
  for (const [name, files] of Object.entries(groups)) {
    let lines = 0
    let chars = 0
    for (const file of files) {
      const text = readFileSync(`${file}.lean`, 'utf8')
      lines += text.trimEnd().split('\n').length
      for (const [literal] of text.matchAll(/"(?:[^"\\]|\\.)*"/gs)) {
        controlSites += [
          ...literal.matchAll(/\b(?:for|if)\s*\(|\btry\s*\{|\.forEach\s*\(/g),
        ].length
        chars += literal.slice(1, -1).replace(/\s/g, '').length
      }
    }
    total += lines
    quoted += chars
    console.log(
      `${name}: ${lines} lines, ${chars} non-whitespace characters in strings`
    )
  }
  console.log(
    `Current emitters: ${total} lines, ${quoted} non-whitespace characters in strings, ${controlSites} control flow sites`
  )
}

emitterSizes()
measure(runtime, [runtime, generated])
measure(
  'tiny/generated.ts',
  [runtime, generated, 'tiny/generated.ts', 'tiny/host.ts'],
  'export * from "./tiny/platform.ts"'
)

measure('tracked/platform.ts', null)
measure('scoped/platform.ts', null)
measure('refresh/platform.ts', [
  'refresh/platform.ts',
  'refresh/runtime.ts',
  'refresh/policy.generated.ts',
  'refresh/driver.generated.ts',
])
measure('sampled/platform.ts', [
  'sampled/platform.ts',
  'sampled/runtime.generated.ts',
])
measure('snapshot/platform.ts', [
  'snapshot/platform.ts',
  'snapshot/runtime.ts',
  'snapshot/policy.generated.ts',
  'snapshot/driver.generated.ts',
])
// The application imports Registry directly from the package for this profile.
measure('preact.ts', null, 'export {Registry} from "@kittycad/plankton"')
