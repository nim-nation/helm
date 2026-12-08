#!/bin/sh
# helm is the session package. It must not reach auth, SQL or the app policy
# layer; its core must compile without Stratus.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
nimony=${NIMONY:-nimony}
tmp=$(mktemp -d /tmp/helm-check.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/probe.nim" <<'EOF'
import helm
let s = newSession()
s.put("a", "1")
discard s
EOF

cd "$root"
if ! "$nimony" c -p:src -p:deps/anchor/src -p:deps/stratus/src -p:deps/vessel/src -p:deps/jot/src -p:deps/glyph/src \
    --depfile:"$tmp/dep.nif" "$tmp/probe.nim" >/dev/null 2>&1; then
  echo "helm-check: FAIL (probe did not compile)"
  exit 1
fi
if grep -Eq 'siphon|breeze|helm/auth|sigil' "$tmp/dep.nif"; then
  echo "helm-check: FAIL (reaches a package above helm)"
  grep -E 'siphon|breeze|helm/auth|sigil' "$tmp/dep.nif" | head -20
  exit 1
fi

cat > "$tmp/core.nim" <<'EOF'
import helm/store
import helm/session
import helm/memory_store
discard
EOF
if ! "$nimony" c -p:src -p:deps/anchor/src --depfile:"$tmp/core.nif" "$tmp/core.nim" >/dev/null 2>&1; then
  echo "helm-check: FAIL (core does not compile without Stratus)"
  exit 1
fi
if grep -Eq 'stratus|vessel|jot|siphon|breeze' "$tmp/core.nif"; then
  echo "helm-check: FAIL (core reaches an HTTP or app package)"
  grep -E 'stratus|vessel|jot|siphon|breeze' "$tmp/core.nif" | head -20
  exit 1
fi

"$root/ci/check_examples.sh"
# Tests live in run-tests.sh, a separate CI job (test stage).
# Integration: ci/integration.sh (integration job).
echo "helm-check: ok"