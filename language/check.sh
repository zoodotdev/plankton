#!/bin/sh
set -eu
cd "$(dirname "$0")"
bin=../node_modules/.bin
lake build
sh generate-policy.sh --check
sh generate-planner.sh --check
sh generate-lifecycle.sh --check
sh generate-typescript.sh --check
lake env lean --run GeneratePrelude.lean
"$bin/tsc" -p tsconfig.prelude.json
"$bin/biome" check messaging/*.ts
"$bin/esbuild" messaging/run.ts --bundle --platform=node --format=esm --outfile=.lake/messaging.mjs
node .lake/messaging.mjs > .lake/messaging-ts.frames
diff -u .lake/messaging.frames .lake/messaging-ts.frames
"$bin/esbuild" .lake/prelude.ts --bundle --platform=node --format=esm --outfile=.lake/prelude.mjs
node .lake/prelude.mjs
"$bin/biome" check leases.ts conformance/profiles.ts conformance/sync.ts tiny snapshot tracked sampled scoped refresh conformance/scopes.ts conformance/shared.ts conformance/sessions.ts conformance/composed.ts preact.ts generated.ts host.ts demo.ts conformance/planner.ts conformance/lifecycle.ts
"$bin/tsc" -p tsconfig.json
"$bin/esbuild" demo.ts --bundle --platform=node --format=esm --outfile=.lake/demo.mjs
node .lake/demo.mjs > .lake/ts.frames
cat .lake/ts.frames
lake env lean --run GeneratePlanCases.lean > .lake/plans.json
"$bin/esbuild" conformance/planner.ts --bundle --platform=node --format=esm --outfile=.lake/plans.mjs
node .lake/plans.mjs
lake env lean --run GenerateLifetimes.lean > .lake/lifetimes.json
"$bin/esbuild" conformance/lifecycle.ts --bundle --platform=node --format=esm --outfile=.lake/lifetimes.mjs
node .lake/lifetimes.mjs
# Hold the language and program fixed while switching the platform.
lake env lean --run GenerateCases.lean
"$bin/esbuild" tracked/demo.ts sampled/demo.ts scoped/demo.ts refresh/demo.ts conformance/scopes.ts conformance/shared.ts conformance/sessions.ts conformance/composed.ts --bundle --platform=node --format=esm --outbase=. --outdir=.lake/composed --out-extension:.js=.mjs
for name in tracked sampled scoped refresh; do
  node ".lake/composed/$name/demo.mjs" >".lake/$name.frames"
  diff -u .lake/ts.frames ".lake/$name.frames"
done
node .lake/composed/conformance/composed.mjs
node .lake/composed/conformance/scopes.mjs
node .lake/composed/conformance/shared.mjs
node .lake/composed/conformance/sessions.mjs
for target in ts-tracked rust elm; do
  if lake env lean --run Main.lean "$target" --shared > .lake/unsupported 2> .lake/sharing-error; then
    echo "$target unexpectedly accepted shared ownership" >&2
    exit 1
  fi
  test ! -s .lake/unsupported
  grep -q 'paper needs shared resources across scopes' .lake/sharing-error
done
for name in scoped refresh; do
  lake env lean --run Main.lean "ts-$name" --subscription > .lake/required.ts
  "$bin/biome" format --stdin-file-path="$name/generated.ts" < .lake/required.ts > .lake/required.formatted.ts
  diff -u "$name/generated.ts" .lake/required.formatted.ts
done
"$bin/esbuild" snapshot/demo.ts snapshot/check.ts --bundle --platform=node --format=esm --outdir=.lake/ss --out-extension:.js=.mjs
node .lake/ss/demo.mjs > .lake/snapshot.frames
diff -u .lake/ts.frames .lake/snapshot.frames
node .lake/ss/check.mjs
if lake env lean --run Main.lean ts-snapshot --subscription > .lake/rejected.ts 2> .lake/snapshot-rejection; then
  echo "TypeScript Snapshots unexpectedly accepted a subscription" >&2
  exit 1
fi
test ! -s .lake/rejected.ts
grep -q 'editor needs subscriptions with cleanup' .lake/snapshot-rejection
echo "TypeScript Snapshots rejected the subscription before emission."
"$bin/esbuild" tiny/demo.ts tiny/check.ts --bundle --platform=node --format=esm --outdir=.lake/tiny --out-extension:.js=.mjs
node .lake/tiny/demo.mjs > .lake/tiny.frames
diff -u .lake/ts.frames .lake/tiny.frames
node .lake/tiny/check.mjs
lake env lean --run conformance/Variants.lean
"$bin/tsc" -p tsconfig.variants.json
"$bin/esbuild" conformance/sync.ts conformance/profiles.ts --bundle --platform=node --format=esm --outdir=.lake --out-extension:.js=.mjs
node .lake/sync.mjs
node .lake/profiles.mjs
node tiny/measure.cjs
