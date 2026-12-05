#!/usr/bin/env bash
# Node.js vs a hybrid-only (X25519MLKEM768-only) openssl s_server.
# The server runs with -trace so we can read the group it picked from its
# ServerHello (Node 18 itself cannot report a KEM group).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
cd "$ROOT"
./scripts/make-certs.sh >/dev/null
PORT="${PORT:-18443}"
mkdir -p results/node-client

echo "=== Which OpenSSL does this node really use? ==="
echo "node $(node --version); process.versions.openssl = $(node -p process.versions.openssl)"
echo "process.config.variables.node_shared_openssl = $(node -p 'process.config.variables.node_shared_openssl')"
ldd "$(readlink -f "$(command -v node)")" | grep -E 'libssl|libcrypto' | sed 's/^/  /' || echo "  (statically linked OpenSSL)"
echo

run() {  # $1 = label, $2 = optional ecdhCurve
  local log="results/node-client/$1.server-trace.log"
  openssl s_server -accept "$PORT" -cert certs/server.crt -key certs/server.key \
    -groups X25519MLKEM768 -trace -www >"$log" 2>&1 &
  local spid=$!
  for _ in $(seq 1 50); do (exec 3<>/dev/tcp/127.0.0.1/"$PORT") 2>/dev/null && break; sleep 0.05; done
  echo "--- $1 (ecdhCurve=${2:-default})"
  node "$HERE/client.js" localhost "$PORT" ${2:+"$2"} | sed 's/^/  /'
  kill "$spid" 2>/dev/null; wait "$spid" 2>/dev/null
  # the ServerHello's key_share names the selected group
  local g
  g=$(awk '/ServerHello, Length/{f=1} f && /NamedGroup:/{print; exit}' "$log" | sed 's/^ *//')
  echo "  server side (from s_server -trace ServerHello): ${g:-no ServerHello sent}"
}

run node-default ""
run node-hybrid  "X25519MLKEM768"
run node-classic "X25519:prime256v1"
