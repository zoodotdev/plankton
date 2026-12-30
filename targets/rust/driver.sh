#!/bin/sh
set -eu
if [ "$1" = verify ]; then
  cp ../cases.rs ../batches.rs "$TARGET/ordered/run.rs" .
  rustc -D warnings --edition 2024 run.rs -o run
  ./run
else
  cp "$TARGET/ordered/bench.rs" .
  rustc -O --edition 2024 bench.rs -o bench
  python3 "$TARGET/../../tools/peak-rss.py" peak-rss.bytes ./bench
fi
