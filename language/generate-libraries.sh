#!/bin/sh
# Build native libraries only. No application or replay fixtures are emitted.
set -eu
cd "$(dirname "$0")"
case "${1:-}" in
  --check|'') ;;
  *) echo 'Usage: sh generate-libraries.sh [--check]' >&2; exit 2 ;;
esac
for part in policy planner lifecycle; do sh "generate-$part.sh" "$@"; done
lake build PersistentCleanup OwnershipEquivalence Lifecycle Rust GenerateTape
lake env lean --run GenerateNative.lean
lake env lean --run GenerateTape.lean --libraries
lake env lean --run GenerateOwnership.lean
out=.lake/libraries
rustfmt --edition 2024 --config skip_children=true "$out"/rust/*.rs "$out"/rust/ordered/changes.rs "$out"/rust/ordered/policy.rs
node ../tools/library-files.mjs "$@"
