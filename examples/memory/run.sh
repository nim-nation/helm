#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
nimony=${NIMONY:-nimony}
cd "$root"
mkdir -p bin
"$nimony" c -o:bin/helm-memory \
  -p:src -p:../anchor/src -p:../stratus/src -p:../vessel/src -p:../jot/src \
  examples/memory/main.nim
exec ./bin/helm-memory