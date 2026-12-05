#!/usr/bin/env bash
# Run every local example and the benchmark. Public endpoint checks are separate
# (scripts/check-public.sh) because they touch the internet.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/make-certs.sh
./examples/openssl-server/run-demo.sh | tee results/openssl-server-demo.txt
./examples/python-api/run-demo.sh 2>&1 | tee results/python-api-demo.txt
./examples/node-client/run-demo.sh 2>&1 | tee results/node-client-demo.txt
./bench/handshake-bench.sh "${N:-300}"
