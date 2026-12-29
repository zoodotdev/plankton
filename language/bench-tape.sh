#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
(cd language && lake build indexBench && .lake/build/bin/indexBench --native)
exec node tools/targets.mjs bench "$@"
