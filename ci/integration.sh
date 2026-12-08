#!/bin/sh
# Integration stage: real servers + curl for memory/flash/lifecycle examples.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
"$root/tests/examples_integration.sh"
