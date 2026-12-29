#!/bin/sh
set -eu
if [ "$1" = verify ]; then
  biome check "$TARGET"/ordered/*.ts >&2
  cp ../cases.ts ../batches.ts "$TARGET/ordered/run.ts" .
  entry=run
else
  cp "$TARGET/ordered/bench.ts" .
  entry=bench
fi
tsc --ignoreConfig --strict --skipLibCheck --target es2022 --module esnext --moduleResolution bundler --types node --noEmit "$entry.ts" >&2
esbuild "$entry.ts" --bundle --platform=node --format=esm --outfile="$entry.mjs" >&2
node "$entry.mjs"
