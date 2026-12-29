#!/bin/sh
set -eu
if ! command -v gforth >/dev/null; then
  echo "Install Gforth (brew install gforth or apt install gforth)" >&2
  exit 1
fi
case "$1" in
  verify)
    cp "$TARGET"/ordered/*.fs .
    set -- example.fs -e check-example verify.fs cases.fs ;;
  bench) set -- bench.fs ;;
  *) exit 2 ;;
esac
exec gforth store.fs policy.fs order.fs adaptive.fs snapshots.fs commit.fs "$@" -e bye
