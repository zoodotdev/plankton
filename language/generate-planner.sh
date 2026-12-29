#!/bin/sh
set -eu
cd "$(dirname "$0")"
output=../targets/typescript/registry/src/planner.generated.ts
lake build TypeScriptRuntime
lake env lean --run GeneratePlanner.lean > .lake/planner.ts
../node_modules/.bin/biome format --stdin-file-path="$output" < .lake/planner.ts > .lake/planner.formatted.ts
case "${1:-}" in
  --check) diff -u "$output" .lake/planner.formatted.ts ;;
  '') cp .lake/planner.formatted.ts "$output" ;;
  *) echo 'Usage: sh generate-planner.sh [--check]' >&2; exit 2 ;;
esac
