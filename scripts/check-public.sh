#!/usr/bin/env bash
# Run check-endpoint.sh against a small, fixed list of well-known public endpoints.
# Each host gets 5 openssl handshakes + 1 curl request. No load testing.
set -uo pipefail
cd "$(dirname "$0")/.."
HOSTS=(
  cloudflare.com
  www.google.com
  hemanthkolli.com
  github.com
  www.microsoft.com          # served by Akamai (CNAME *.edgekey.net) from this vantage point
  azure.microsoft.com        # also Akamai from here
  portal.azure.com           # Azure Front Door (CNAME *.azurefd.net)
  management.azure.com       # Azure Resource Manager API front end
  kms.eu-central-1.amazonaws.com
  secretsmanager.eu-central-1.amazonaws.com
  sts.eu-central-1.amazonaws.com
  s3.eu-central-1.amazonaws.com
)
mkdir -p results
out="results/public-endpoints-$(date -u +%Y%m%d).txt"
{
  echo "# check-public.sh run $(date -u +%Y-%m-%dT%H:%MZ) with $(openssl version) / $(curl --version | head -1 | cut -d' ' -f1-2)"
  for h in "${HOSTS[@]}"; do
    ALSO="SecP256r1MLKEM768" ./scripts/check-endpoint.sh "$h"
    echo
  done
} | tee "$out"
echo "saved to $out"
