#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
nimony=${NIMONY:-nimony}
cd "$root"
mkdir -p bin
"$nimony" c -o:bin/helm-lifecycle \
  -p:src -p:../anchor/src -p:../stratus/src -p:../vessel/src -p:../jot/src \
  examples/lifecycle/main.nim
exec ./bin/helm-lifecycle