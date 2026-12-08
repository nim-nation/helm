#!/bin/sh
# Release build for the build job: memory/flash/lifecycle examples.
# (examples/app is a full-stack demo; it lives in nim-nation/examples.)
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
nimony=${NIMONY:-nimony}
out=${BUILD_OUT:-bin}
mkdir -p "$out"
cd "$root"
for f in examples/memory/main.nim examples/flash/main.nim examples/lifecycle/main.nim; do
  name=$(basename "$(dirname "$f")")
  echo "== $f"
  "$nimony" c -d:release -o:"$out/$name" "$f"
done
