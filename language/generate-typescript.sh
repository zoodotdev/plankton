#!/bin/sh
set -eu
cd "$(dirname "$0")"
case "${1:-}" in
  --check|'') mode=${1:-} ;;
  *) echo 'Usage: sh generate-typescript.sh [--check]' >&2; exit 2 ;;
esac
lake build
format_output() {
  output=$1
  ../node_modules/.bin/biome format --stdin-file-path="$output" < "$2" > .lake/emit.formatted.ts
  if [ "$mode" = --check ]; then
    diff -u "$output" .lake/emit.formatted.ts
  else
    cp .lake/emit.formatted.ts "$output"
  fi
}
lake env lean --run GeneratePlatforms.lean > .lake/platforms.list
while IFS= read -r output; do
  format_output "$output" ".lake/platforms/$output"
done < .lake/platforms.list
emit() {
  output=$1
  shift
  lake env lean --run Main.lean "$@" > .lake/emit.ts
  format_output "$output" .lake/emit.ts
}
emit generated.ts ts
emit tiny/generated.ts ts-tiny
emit snapshot/generated.ts ts-snapshot
emit tracked/generated.ts ts-tracked
emit sampled/generated.ts ts-sampled
emit scoped/generated.ts ts-scoped
emit refresh/generated.ts ts-refresh
emit scoped/shared.generated.ts ts-scoped --shared
emit refresh/shared.generated.ts ts-refresh --shared
lake env lean --run GenerateMessaging.lean
# The application and its runtime live in different directories. Sort imports too.
../node_modules/.bin/biome check --write --stdin-file-path=messaging/generated.ts < .lake/messaging.ts > .lake/messaging.sorted.ts
format_output messaging/generated.ts .lake/messaging.sorted.ts
