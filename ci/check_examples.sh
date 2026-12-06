#!/bin/sh
# Compile every example with the toolchain that runs the tests.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
nimony=${NIMONY:-nimony}
tmp=$(mktemp -d /tmp/helm-examples.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

cd "$root"
compile() {
  src=$1
  out=$2
  "$nimony" c -o:"$tmp/$out" \
    -p:src -p:../anchor/src -p:../stratus/src -p:../vessel/src -p:../jot/src -p:../glyph/src \
    -p:../siphon/src -p:../breeze/src -p:../tide/src -p:../loam/src \
    "$src" >/dev/null
}

compile examples/memory/main.nim memory
compile examples/flash/main.nim flash
compile examples/lifecycle/main.nim lifecycle
compile examples/app/main.nim app

echo "examples: ok"