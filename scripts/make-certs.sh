#!/usr/bin/env bash
# Generate a throwaway self-signed test certificate for localhost.
# The key and cert live in ./certs and are gitignored. Never use them outside this lab.
# Note: the certificate itself is classical (ECDSA P-256). Hybrid key exchange
# (X25519MLKEM768) protects the session keys; it does not change the certificate.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p certs
if [[ -f certs/server.key && -f certs/server.crt ]]; then
  echo "certs/server.{key,crt} already exist (delete them to regenerate)"
  exit 0
fi
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
  -keyout certs/server.key -out certs/server.crt -days 30 \
  -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" 2>/dev/null
chmod 600 certs/server.key
echo "Created certs/server.crt (CN=localhost, ECDSA P-256, 30 days) and certs/server.key"
