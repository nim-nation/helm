#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
nimony=${NIMONY:-nimony}
cd "$root"
mkdir -p bin
"$nimony" c -o:bin/helm-flash \
  -p:src -p:deps/anchor/src -p:deps/stratus/src -p:deps/vessel/src -p:deps/jot/src \
  examples/flash/main.nim
exec ./bin/helm-flash