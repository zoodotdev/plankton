#!/bin/sh
set -eu
cd "$(dirname "$0")"

sh check.sh
sh generate-native.sh
sh check-messaging.sh
if [ "${1:-}" != --integration ]; then sh check-tape.sh; fi
rustc --edition 2024 .lake/prelude.rs -o .lake/prelude-test
.lake/prelude-test
cp .lake/PreludeCases.elm .lake/elm/examples/
cargo test --locked --manifest-path .lake/rust/Cargo.toml

lake env lean --run Main.lean rust > .lake/rust/examples/generated.inc
rustfmt --edition 2024 .lake/rust/examples/generated.inc
cp platforms/workspace.rs .lake/rust/examples/plankton.rs
cargo run --locked --manifest-path .lake/rust/Cargo.toml --example plankton > .lake/rust.frames
diff -u .lake/ts.frames .lake/rust.frames

lake env lean --run Main.lean elm > .lake/elm/examples/Generated.elm
cp platforms/*.elm .lake/elm/examples/
(
  cd .lake/elm
  PATH="../../../node_modules/.bin:$PATH"
  elm make examples/PreludeCases.elm --optimize --output=prelude.js
  node -e 'require("./prelude.js").Elm.PreludeCases.init().ports.report.subscribe(require("node:assert/strict").ok)'
  elm make examples/DocumentWorkspace.elm --optimize --output=document-workspace.js
  node examples/run-workspace.cjs > ../elm.frames
)
diff -u .lake/ts.frames .lake/elm.frames
echo "The original nine platforms produced identical frames."
sh check-shared.sh

# Use the reference models associated with each runtime's declaration.
bin=../node_modules/.bin
"$bin/biome" check conformance/run.ts conformance/compare.cjs
"$bin/esbuild" conformance/run.ts --bundle --platform=node --format=esm --outfile=.lake/laws.mjs
node .lake/laws.mjs
cargo run --locked --manifest-path conformance/Cargo.toml --target-dir .lake/law-target
cp conformance/CheckLaws.elm .lake/elm/examples/
(
  cd .lake/elm
  PATH="../../../node_modules/.bin:$PATH"
  elm make examples/CheckLaws.elm --optimize --output=check-laws.js
)
node conformance/compare.cjs
if lake env lean --run Main.lean elm --subscription > .lake/rejected.elm 2> .lake/rejection; then
  echo "Elm unexpectedly accepted a subscription" >&2
  exit 1
fi
test ! -s .lake/rejected.elm
grep -q 'editor needs subscriptions with cleanup' .lake/rejection
echo "Elm Snapshots rejected the subscription before emission."
