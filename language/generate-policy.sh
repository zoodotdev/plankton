#!/bin/sh
set -eu
cd "$(dirname "$0")"
output=../targets/typescript/registry/src/policy.generated.ts
lake build TypeScriptRuntime RegistryLaws
lake env lean --run GeneratePolicy.lean > .lake/policy.ts
../node_modules/.bin/biome format --stdin-file-path="$output" < .lake/policy.ts > .lake/policy.formatted.ts
case "${1:-}" in
  --check) diff -u "$output" .lake/policy.formatted.ts ;;
  '') cp .lake/policy.formatted.ts "$output" ;;
  *) echo 'Usage: sh generate-policy.sh [--check]' >&2; exit 2 ;;
esac
