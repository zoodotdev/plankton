#!/bin/sh
set -eu
cd "$(dirname "$0")"
output=../libraries/typescript/src/lifecycle.generated.ts
lake build TypeScriptRuntime ResourceOrder Repair
lake env lean --run GenerateLifecycle.lean > .lake/lifecycle.ts
../node_modules/.bin/biome format --stdin-file-path="$output" < .lake/lifecycle.ts > .lake/lifecycle.formatted.ts
case "${1:-}" in
  --check) diff -u "$output" .lake/lifecycle.formatted.ts ;;
  '') cp .lake/lifecycle.formatted.ts "$output" ;;
  *) echo 'Usage: sh generate-lifecycle.sh [--check]' >&2; exit 2 ;;
esac
