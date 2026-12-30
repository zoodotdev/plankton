#!/bin/sh
set -eu
lib="$TARGET/../../libraries/c"
build() {
  "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pedantic -I"$lib" -I. \
    "$lib/plankton.c" "$TARGET/$1.c" -o "$1"
}
case "$1" in
  verify)
    diff -u "$lib/ranks.h" ranks.h
    diff -u "$lib/policy.inc" policy.inc
    python3 "$TARGET/inputs.py" "$INPUTS" > inputs.inc
    build registry
    ./registry
    build verify
    exec ./verify ;;
  bench)
    build bench
    exec python3 "$TARGET/../../tools/peak-rss.py" peak-rss.bytes ./bench ;;
  *) exit 2 ;;
esac
