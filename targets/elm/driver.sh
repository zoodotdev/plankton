#!/bin/sh
set -eu
if [ "$1" = verify ]; then
  cp ../Cases.elm ../Batches.elm "$TARGET/ordered/RunTape.elm" "$TARGET/ordered/elm.json" .
  elm make RunTape.elm --optimize --output=run.js >&2
  node -e 'require("./run.js").Elm.RunTape.init().ports.report.subscribe(lines => console.log(lines.join("\n")))'
else
  cp "$TARGET/ordered/Bench.elm" "$TARGET/ordered/elm.cjs" .
  elm make Bench.elm --optimize --output=bench.js >&2
  python3 "$TARGET/../../tools/peak-rss.py" peak-rss.bytes node elm.cjs
fi
