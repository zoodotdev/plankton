#!/bin/sh
# Uses the native registries from generate-native.sh and fixtures from check.sh.
set -eu
cd "$(dirname "$0")"
bin=../node_modules/.bin
"$bin/biome" check conformance/native-scoped.cjs conformance/native-trace.ts
"$bin/esbuild" conformance/native-trace.ts --bundle --platform=node --format=esm --outfile=.lake/native-trace.mjs
node .lake/native-trace.mjs > .lake/shared-ts.txt

lake env lean --run Main.lean rust-scoped --shared > .lake/shared.rs
rustfmt --edition 2024 .lake/shared.rs
cargo run --locked --manifest-path conformance/Cargo.toml --target-dir .lake/law-target --bin scoped > .lake/shared-rust.txt
diff -u .lake/shared-ts.txt .lake/shared-rust.txt

lake env lean --run Main.lean elm-scoped --shared > .lake/elm/examples/Scoped.elm
cp platforms/Host.elm platforms/ScopedWorkspace.elm .lake/elm/examples/
(
  cd .lake/elm
  PATH="../../../node_modules/.bin:$PATH"
  elm make examples/ScopedWorkspace.elm --optimize --output=scoped.js
)
node conformance/native-scoped.cjs > .lake/shared-elm.txt
diff -u .lake/shared-ts.txt .lake/shared-elm.txt
echo "Four scoped platforms matched the shared workspace trace. Rust and Elm each passed 7776 shared ownership histories."
