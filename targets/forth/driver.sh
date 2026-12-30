#!/bin/sh
set -eu
if ! command -v gforth >/dev/null; then
  echo "Install Gforth (brew install gforth or apt install gforth)" >&2
  exit 1
fi
library="$TARGET/../../libraries/forth"
case "$1" in
  verify)
    # Compare fresh output before testing the same entrypoint as clients.
    diff -u "$library/policy.fs" policy.fs
    diff -u "$library/commit.fs" commit.fs
    exec gforth "$library/plankton.fs" "$TARGET/ordered/check.fs" -e check-example "$TARGET/ordered/verify.fs" cases.fs -e bye ;;
  bench) exec python3 "$TARGET/../../tools/peak-rss.py" peak-rss.bytes gforth "$library/plankton.fs" "$TARGET/ordered/bench.fs" -e bye ;;
  *) exit 2 ;;
esac
