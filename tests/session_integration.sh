#!/bin/sh
# Real server + curl + cookie jar. Exercises the session cookie, the CSRF
# NOTE: drives examples/app (full-stack demo, moves to nim-nation/examples);
# not run by helm CI.
# double-submit and the SQLite store through the example app.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
nimony=${NIMONY:-nimony}
tmp=$(mktemp -d /tmp/helm-integration.XXXXXX)
trap 'rm -rf "$tmp"; kill ${pid:-0} 2>/dev/null || true' EXIT
port=${PORT:-18099}
jar="$tmp/jar"

cd "$root/examples/app"
"$nimony" c -o:"$tmp/app" \
  -p:../../../anchor/src -p:../../src -p:../../../stratus/src \
  -p:../../../vessel/src -p:../../../jot/src -p:../../../siphon/src \
  -p:../../../breeze/src -p:../../../tide/src main.nim >/dev/null

export STRATUS_PORT="$port"
(cd "$tmp" && exec ./app >server.log 2>&1) &
pid=$!
i=0
while [ "$i" -lt 100 ]; do
  if curl -fsS "http://127.0.0.1:$port/health" >/dev/null 2>&1; then
    break
  fi
  i=$((i + 1))
  sleep 0.1
done

first=$(curl -fsS -c "$jar" "http://127.0.0.1:$port/")
test "$first" = "visits=1" || { echo "first visit: $first"; exit 1; }
second=$(curl -fsS -b "$jar" -c "$jar" "http://127.0.0.1:$port/")
test "$second" = "visits=2" || { echo "second visit: $second"; exit 1; }

token=$(curl -fsS -b "$jar" -c "$jar" "http://127.0.0.1:$port/csrf")
test -n "$token" || { echo "no csrf token"; exit 1; }

# Missing token is rejected.
code=$(curl -s -o /dev/null -w '%{http_code}' -b "$jar" \
  -X POST -H "Origin: http://localhost:$port" \
  "http://127.0.0.1:$port/reset")
test "$code" = "403" || { echo "csrf missing token: $code"; exit 1; }

# Valid token + origin resets.
body=$(curl -fsS -b "$jar" -c "$jar" -X POST \
  -H "X-XSRF-TOKEN: $token" \
  -H "Origin: http://localhost:$port" \
  "http://127.0.0.1:$port/reset")
test "$body" = "reset" || { echo "reset: $body"; exit 1; }

after=$(curl -fsS -b "$jar" -c "$jar" "http://127.0.0.1:$port/")
test "$after" = "visits=1" || { echo "after reset: $after"; exit 1; }

echo "helm integration: ok"