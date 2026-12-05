#!/usr/bin/env bash
# Start the Python API, call it with the Python client, then prove which group
# was negotiated using openssl s_client and curl (Python itself cannot tell us).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
cd "$ROOT"
./scripts/make-certs.sh >/dev/null
PORT="${PORT:-8443}"
URL="https://localhost:$PORT/api/tls"

start_server() {  # $1 = optional OPENSSL_CONF
  if [[ -n "${1:-}" ]]; then
    OPENSSL_CONF="$1" python3 "$HERE/server.py" --port "$PORT" &
  else
    python3 "$HERE/server.py" --port "$PORT" &
  fi
  SPID=$!
  for _ in $(seq 1 50); do curl -s -o /dev/null --cacert certs/server.crt "https://localhost:$PORT/health" && break; sleep 0.1; done
}
stop_server() { kill "$SPID" 2>/dev/null; wait "$SPID" 2>/dev/null; }

group_via_openssl() {  # $@ = extra s_client args
  echo | openssl s_client -connect "127.0.0.1:$PORT" -CAfile certs/server.crt "$@" 2>&1 \
    | grep -E 'Negotiated TLS1.3 group|Peer Temp Key|^Protocol:|Cipher is|alert' | sed 's/^/    /'
}

echo "=== A. Python server with default settings (system OpenSSL defaults) ==="
start_server
echo "--- Python client:"; python3 "$HERE/client.py" "$URL"
echo "--- openssl s_client (default groups):"; group_via_openssl
echo "--- openssl s_client offering only X25519 (legacy client):"; group_via_openssl -groups X25519
echo "--- curl -v (default) / curl --curves X25519MLKEM768:"
curl -sv --cacert certs/server.crt -o /dev/null "$URL" 2>&1 | grep 'SSL connection' | sed 's/^/    /'
curl -sv --curves X25519MLKEM768 --cacert certs/server.crt -o /dev/null "$URL" 2>&1 | grep 'SSL connection' | sed 's/^/    /'
stop_server

echo
echo "=== B. Python server forced to hybrid-only via OPENSSL_CONF ==="
start_server "$HERE/openssl-hybrid-only.cnf"
echo "--- Python client (default config):"; python3 "$HERE/client.py" "$URL"
echo "--- openssl s_client (default groups):"; group_via_openssl
echo "--- openssl s_client offering only X25519 (legacy client, expect failure):"; group_via_openssl -groups X25519
echo "--- curl --curves X25519:secp256r1 (expect failure):"
curl -sv --curves X25519:secp256r1 --cacert certs/server.crt -o /dev/null "$URL" 2>&1 | grep -E 'SSL connection|error|alert' | head -2 | sed 's/^/    /'
stop_server

echo
echo "=== C. Python CLIENT restricted to classic groups via OPENSSL_CONF, default server ==="
start_server
echo "--- Python client with Groups = X25519:secp256r1:"
OPENSSL_CONF="$HERE/openssl-classic-only.cnf" python3 "$HERE/client.py" "$URL" | grep -E 'HTTP|tls_version|cipher|FAILED'
echo "    (it works, silently classic: tls_version/cipher look identical to the PQ case and"
echo "     Python cannot show the group - this is why you monitor the group, see docs/api-checklist.md)"
stop_server

echo
echo "=== D. Same classic-only Python client vs hybrid-only Python server (proves OPENSSL_CONF is honoured) ==="
start_server "$HERE/openssl-hybrid-only.cnf"
OPENSSL_CONF="$HERE/openssl-classic-only.cnf" python3 "$HERE/client.py" "$URL" | grep -E 'HTTP|FAILED'
stop_server
