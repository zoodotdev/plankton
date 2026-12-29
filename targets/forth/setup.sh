#!/bin/sh
set -eu
if ! command -v gforth >/dev/null; then
  sudo apt-get update
  sudo apt-get install -y gforth
fi
