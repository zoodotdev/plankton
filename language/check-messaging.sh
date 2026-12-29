#!/bin/sh
set -eu
cd "$(dirname "$0")"
# check.sh has generated the graphs and reference trace, generate-native.sh the runtimes.
cp messaging/run.rs .lake/rust/examples/messaging.rs
cp .lake/messaging.inc .lake/rust/examples/
cargo run --locked --manifest-path .lake/rust/Cargo.toml --example messaging > .lake/messaging-rust.frames
diff -u .lake/messaging.frames .lake/messaging-rust.frames

# Give this application its own Host and Generated modules.
mkdir -p .lake/messaging-elm/examples
cp .lake/elm/elm.json .lake/messaging-elm/
cp -R .lake/elm/src .lake/messaging-elm/
cp messaging/*.elm .lake/Generated.elm .lake/elm/examples/Runtime.elm .lake/messaging-elm/examples/
(
  cd .lake/messaging-elm
  PATH="../../../node_modules/.bin:$PATH"
  elm make examples/Messaging.elm --optimize --output=messaging.js
  node -e 'require("./messaging.js").Elm.Messaging.init().ports.report.subscribe(lines => console.log(lines.join("\n")))' > ../messaging-elm.frames
)
diff -u .lake/messaging.frames .lake/messaging-elm.frames
echo "Command dispatch and event publication matched Lean on TypeScript, Rust and Elm."
