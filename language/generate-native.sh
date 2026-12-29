#!/bin/sh
set -eu
cd "$(dirname "$0")"
lake build Lifecycle Rust
# Recreate the host sources so deleted modules cannot survive regeneration.
for host in rust elm; do
  node -e 'const fs = require("node:fs"), dir = ".lake/" + process.argv[1]
    fs.rmSync(dir, { recursive: true, force: true })
    fs.cpSync("../targets/" + process.argv[1] + "/registry", dir, { recursive: true })' "$host"
done
lake env lean --run GenerateNative.lean
rustfmt --edition 2024 .lake/rust/src/policy.rs .lake/rust/src/visit.rs .lake/rust/src/lifecycle.rs
