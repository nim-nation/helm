#!/bin/sh
# Real server + curl for the memory, flash and lifecycle examples.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
nimony=${NIMONY:-nimony}
tmp=$(mktemp -d /tmp/helm-examples-it.XXXXXX)
p1=
p2=
p3=
cleanup() {
  if [ -n "$p1" ]; then kill "$p1" 2>/dev/null || true; fi
  if [ -n "$p2" ]; then kill "$p2" 2>/dev/null || true; fi
  if [ -n "$p3" ]; then kill "$p3" 2>/dev/null || true; fi
  rm -rf "$tmp"
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; exit 1; }

cd "$root"
compile() {
  src=$1
  out=$2
  "$nimony" c -o:"$tmp/$out" \
    -p:src -p:deps/anchor/src -p:deps/stratus/src -p:deps/vessel/src -p:deps/jot/src \
    "$src" >/dev/null
}
compile examples/memory/main.nim memory
compile examples/flash/main.nim flash
compile examples/lifecycle/main.nim lifecycle

wait_for() {
  port=$1
  path=$2
  i=0
  while [ "$i" -lt 100 ]; do
    if curl -fsS "http://127.0.0.1:$port$path" >/dev/null 2>&1; then return 0; fi
    i=$((i + 1))
    sleep 0.1
  done
  return 1
}

export STRATUS_PORT=18092
"$tmp/memory" >"$tmp/memory.log" 2>&1 &
p1=$!
wait_for 18092 / || fail "memory example did not start"
body=$(curl -fsS -c "$tmp/mem.jar" -b "$tmp/mem.jar" http://127.0.0.1:18092/)
[ "$body" = "visits=1" ] || fail "memory 1: $body"
body=$(curl -fsS -c "$tmp/mem.jar" -b "$tmp/mem.jar" http://127.0.0.1:18092/)
[ "$body" = "visits=2" ] || fail "memory 2: $body"
body=$(curl -fsS -c "$tmp/mem.jar" -b "$tmp/mem.jar" http://127.0.0.1:18092/reset)
[ "$body" = "reset" ] || fail "memory reset: $body"
body=$(curl -fsS -c "$tmp/mem.jar" -b "$tmp/mem.jar" http://127.0.0.1:18092/)
[ "$body" = "visits=1" ] || fail "memory after reset: $body"
kill "$p1"
wait "$p1" 2>/dev/null || true
p1=

export STRATUS_PORT=18093
"$tmp/flash" >"$tmp/flash.log" 2>&1 &
p2=$!
wait_for 18093 /next || fail "flash example did not start"
body=$(curl -fsS -L -c "$tmp/flash.jar" -b "$tmp/flash.jar" http://127.0.0.1:18093/)
[ "$body" = "saved" ] || fail "flash first: $body"
body=$(curl -fsS -c "$tmp/flash.jar" -b "$tmp/flash.jar" http://127.0.0.1:18093/next)
[ -z "$body" ] || fail "flash second: $body"
kill "$p2"
wait "$p2" 2>/dev/null || true
p2=

export STRATUS_PORT=18094
"$tmp/lifecycle" >"$tmp/lifecycle.log" 2>&1 &
p3=$!
wait_for 18094 /whoami || fail "lifecycle example did not start"
body=$(curl -fsS -c "$tmp/life.jar" -b "$tmp/life.jar" http://127.0.0.1:18094/visit)
[ "$body" = "visited" ] || fail "visit: $body"
sid1=$(awk '$6=="sid"{print $7}' "$tmp/life.jar")
body=$(curl -fsS -c "$tmp/life.jar" -b "$tmp/life.jar" http://127.0.0.1:18094/login)
[ "$body" = "logged in" ] || fail "login: $body"
sid2=$(awk '$6=="sid"{print $7}' "$tmp/life.jar")
[ -n "$sid1" ] && [ -n "$sid2" ] && [ "$sid1" != "$sid2" ] || \
  fail "regenerate did not rotate sid: $sid1 / $sid2"
body=$(curl -fsS -c "$tmp/life.jar" -b "$tmp/life.jar" http://127.0.0.1:18094/whoami)
[ "$body" = "user=ada" ] || fail "whoami: $body"
body=$(curl -fsS -c "$tmp/life.jar" -b "$tmp/life.jar" http://127.0.0.1:18094/logout)
[ "$body" = "logged out" ] || fail "logout: $body"
body=$(curl -fsS -c "$tmp/life.jar" -b "$tmp/life.jar" http://127.0.0.1:18094/whoami)
[ "$body" = "user=" ] || fail "after logout: $body"
kill "$p3"
wait "$p3" 2>/dev/null || true
p3=

echo "helm examples integration: ok"