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
    -p:src -p:deps/anchor/src -p:deps/stratus/src -p:deps/vessel/src -p:deps/jot/src -p:deps/glyph/src \
    "$src" >/dev/null
}

compile examples/memory/main.nim memory
compile examples/flash/main.nim flash
compile examples/lifecycle/main.nim lifecycle
# examples/app was a full-stack demo (siphon+breeze+loam); it lives in
# the nim-nation/examples repo, not here (helm must stay standalone).

echo "examples: ok"