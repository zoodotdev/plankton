#!/bin/sh
# Stage the shipped libraries next to the Lean integration clients.
set -eu
cd "$(dirname "$0")"
node -e 'const fs = require("node:fs")
  for (const id of ["rust","elm"]) {
    const dir = ".lake/" + id
    fs.rmSync(dir, { recursive: true, force: true })
    const root = id === "rust" ? "../libraries/rust" : "../targets/elm/registry"
    for (const file of id === "rust" ? ["Cargo.toml","Cargo.lock","examples","tests"] : ["elm.json","examples"]) {
      fs.cpSync(root + "/" + file, dir + "/" + file, {recursive:true})
    }
    fs.cpSync("../libraries/" + id + "/src", dir + "/src", {recursive:true})
  }'
sed 's/^module Plankton.Policy /module Runtime /' ../libraries/elm/src/Plankton/Policy.elm > .lake/elm/examples/Runtime.elm
