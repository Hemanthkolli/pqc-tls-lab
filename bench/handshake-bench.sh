#!/usr/bin/env bash
# Local handshake benchmark: X25519 vs X25519MLKEM768 vs SecP256r1MLKEM768.
#
#   bench/handshake-bench.sh [N]      (default N=300 handshakes per group)
#
# Part 1  bytes on the wire: ClientHello / ServerHello sizes from s_client -trace
# Part 2  handshake latency over loopback: Python ssl client, N full handshakes
#         per group (median / p95), against one local openssl s_server
# Part 3  raw CPU cost of the primitives: openssl speed
#
# Caveat: loopback has ~0 RTT and a 65536-byte MTU. It hides the network
# effects that matter most in real life (extra TCP segment for a big
# ClientHello, HelloRetryRequest round trips, middlebox behaviour).
set -uo pipefail
cd "$(dirname "$0")/.."
./scripts/make-certs.sh >/dev/null
N="${1:-300}"
PORT="${PORT:-19443}"
GROUPS_LIST=(X25519 X25519MLKEM768 SecP256r1MLKEM768)
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"; kill $SPID 2>/dev/null' EXIT
OUT="results/bench-$(date -u +%Y%m%d).txt"
mkdir -p results

openssl s_server -accept "$PORT" -cert certs/server.crt -key certs/server.key \
  -groups X25519MLKEM768:SecP256r1MLKEM768:X25519:secp256r1 -www -quiet >/dev/null 2>&1 &
SPID=$!
for _ in $(seq 1 50); do (exec 3<>/dev/tcp/127.0.0.1/"$PORT") 2>/dev/null && break; sleep 0.05; done

{
echo "# handshake-bench $(date -u +%Y-%m-%dT%H:%MZ)  $(openssl version | cut -d' ' -f1-2)  python $(python3 -c 'import platform;print(platform.python_version())')"
echo "# CPU: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //')  ($(nproc) threads)  kernel $(uname -r)"
echo
echo "## 1. Handshake bytes (one handshake per row, s_client -trace)"
echo "   Handshake-message lengths exclude the 4-byte handshake header and 5-byte record header."
printf '%-34s %12s %12s %10s %12s %12s %s\n' "client offers" "ClientHello" "CH record" "ServerHello" "client sent" "client read" "group / HRR"
row() {  # $1 = label, $2.. = s_client args
  local label="$1"; shift
  local t
  t=$(echo | openssl s_client -connect 127.0.0.1:"$PORT" -CAfile certs/server.crt "$@" -trace 2>&1)
  local ch sh rw g hr
  ch=$(grep -m1 -oE 'ClientHello, Length=[0-9]+' <<<"$t" | cut -d= -f2)
  sh=$(grep -m1 -oE 'ServerHello, Length=[0-9]+' <<<"$t" | cut -d= -f2)
  rw=$(grep -m1 -oE 'read [0-9]+ bytes and written [0-9]+ bytes' <<<"$t")
  g=$(grep -m1 'Negotiated TLS1.3 group' <<<"$t" | sed 's/.*: //')
  [[ "$g" == "<NULL>" || -z "$g" ]] && g=$(grep -m1 'Peer Temp Key' <<<"$t" | sed -E 's/.*Key: //; s/, [0-9]+ bits//')
  hr=$([[ $(grep -c 'ClientHello, Length=' <<<"$t") -gt 1 ]] && echo "HRR" || echo "no HRR")
  printf '%-34s %12s %12s %10s %12s %12s %s\n' "$label" "$ch" "$((ch + 9))" "$sh" \
    "$(awk '{print $6}' <<<"$rw")" "$(awk '{print $2}' <<<"$rw")" "$g / $hr"
}
# server does not allow secp384r1, so the client key share is useless -> HelloRetryRequest
for g in "${GROUPS_LIST[@]}"; do row "$g" -groups "$g"; done
row "<openssl 3.5 default: 2 key shares>"
row "secp384r1:X25519MLKEM768 (HRR)" -groups secp384r1:X25519MLKEM768
echo
echo "   Typical Ethernet path: MTU 1500 -> TCP MSS 1460 (IPv4) / 1440 (IPv6)."
echo "   A ClientHello record larger than the MSS needs 2 TCP segments."
echo
echo "## 2. Handshake latency over loopback, N=$N full handshakes per group (Python ssl client -> openssl s_server)"
printf '%-20s %8s %14s %12s %18s\n' "group" "N" "median (ms)" "p95 (ms)" "client CPU med (ms)"
for g in "${GROUPS_LIST[@]}"; do
  printf 'openssl_conf = i\n[i]\nssl_conf = s\n[s]\nsystem_default = d\n[d]\nGroups = %s\n' "$g" >"$TMP/$g.cnf"
  j=$(OPENSSL_CONF="$TMP/$g.cnf" python3 bench/handshake_timer.py 127.0.0.1 "$PORT" "$N" certs/server.crt)
  python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(f\"{sys.argv[2]:<20} {d['n']:>8} {d['wall_median_ms']:>14} {d['wall_p95_ms']:>12} {d['client_cpu_median_ms']:>18}\")" "$j" "$g"
done
echo "   (Wall time = loopback TCP + handshake work on both ends + ECDSA P-256 cert verify; server and client share this CPU.)"
echo
echo "## 3. Primitive CPU cost (openssl speed, 2 s per test, single thread)"
openssl speed -seconds 2 ecdhx25519 ecdhp256 2>/dev/null | grep -E 'ecdh \(' | sed 's/^/   /'
openssl speed -seconds 2 -kem-algorithms ML-KEM-768 X25519MLKEM768 SecP256r1MLKEM768 2>/dev/null \
  | grep -E 'keygen|MLKEM|ML-KEM' | sed 's/^/   /'
} | tee "$OUT"
echo "saved to $OUT"
