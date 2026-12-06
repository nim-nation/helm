#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
nimony=${NIMONY:-nimony}
cd "$root"
"$nimony" c -o:session-app \
  -p:../../../anchor/src \
  -p:../../src \
  -p:../../../stratus/src \
  -p:../../../vessel/src \
  -p:../../../jot/src \
  -p:../../../siphon/src \
  -p:../../../breeze/src \
  -p:../../../tide/src \
  -p:../../../loam/src \
  main.nim
exec ./session-app