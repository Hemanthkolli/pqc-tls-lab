#!/usr/bin/env bash
# Negotiation / fallback / failure demo with a local openssl s_server.
#
# Every scenario starts a fresh s_server on 127.0.0.1 with a given group list,
# connects once with s_client using another group list, and prints what was
# negotiated (or why it failed). Nothing leaves the machine.
set -uo pipefail
cd "$(dirname "$0")/../.."
./scripts/make-certs.sh >/dev/null
PORT="${PORT:-18443}"
LOGDIR="results/openssl-server"
mkdir -p "$LOGDIR"

scenario() {
  local name="$1" server_args="$2" client_args="$3"
  # shellcheck disable=SC2086
  openssl s_server -accept "$PORT" -cert certs/server.crt -key certs/server.key \
     $server_args -www >"$LOGDIR/$name.server.log" 2>&1 &
  local spid=$!
  # wait for the listener
  for _ in $(seq 1 50); do (exec 3<>/dev/tcp/127.0.0.1/"$PORT") 2>/dev/null && break; sleep 0.05; done
  local out
  # shellcheck disable=SC2086
  out=$(echo | timeout 5 openssl s_client -connect 127.0.0.1:"$PORT" -CAfile certs/server.crt \
          $client_args -trace 2>&1)
  kill "$spid" 2>/dev/null; wait "$spid" 2>/dev/null
  echo "$out" >"$LOGDIR/$name.client.log"

  local proto cipher group hellos ch_len
  proto=$(grep -m1 -E '^Protocol:' <<<"$out" | sed 's/Protocol: //')
  cipher=$(grep -m1 'Cipher is' <<<"$out" | sed 's/.*Cipher is //')
  group=$(grep -m1 'Negotiated TLS1.3 group:' <<<"$out" | sed 's/.*group: //')
  if [[ -z "$group" || "$group" == "<NULL>" ]]; then
    group=$(grep -m1 -E 'Peer Temp Key:' <<<"$out" | sed -E 's/.*Temp Key: //; s/, [0-9]+ bits//; s/ECDH, //')
  fi
  hellos=$(grep -c 'ClientHello, Length=' <<<"$out")
  ch_len=$(grep -m1 -oE 'ClientHello, Length=[0-9]+' <<<"$out" | cut -d= -f2)

  printf '\n### %s\n' "$name"
  printf '  server: %s\n  client: %s\n' "${server_args:-<defaults>}" "${client_args:-<defaults>}"
  if [[ "$cipher" == "(NONE)" || -z "$cipher" ]]; then
    local cerr serr
    cerr=$(grep -oE 'description=[a-z_ ]+\([0-9]+\)|error:[0-9A-F]{8}:SSL routines:[^:]*:[a-z_ /]+' <<<"$out" | head -1)
    serr=$(grep -v "unexpected eof" "$LOGDIR/$name.server.log" | grep -oE 'error:[0-9A-F]{8}:SSL routines:[^:]*:[a-z_ /]+' | tail -1)
    printf '  RESULT: FAILED\n    client saw: %s\n    server log: %s\n' "${cerr:-?}" "${serr:-?}"
  else
    printf '  RESULT: %s %s group=%s\n' "$proto" "$cipher" "${group:-?}"
  fi
  printf '  ClientHello sent: %s (first one %s bytes)%s\n' "$hellos" "${ch_len:-?}" \
    "$([[ $hellos -gt 1 ]] && echo '  <-- HelloRetryRequest: extra round trip')"
}

echo "OpenSSL: $(openssl version)"

# 1. Both sides on OpenSSL 3.5 defaults. The default client sends key shares for
#    X25519MLKEM768 *and* X25519, the default server prefers the hybrid.
scenario 1-defaults-both "" ""

# 2. Server on defaults, legacy client that only knows classic groups.
#    Expected: silent fallback to classic X25519 (no error, no PQ).
scenario 2-classic-client "" "-groups X25519:secp256r1"

# 3. Server allows ONLY the hybrid group, client is classic-only.
#    Expected: handshake failure. This is what "PQ-only" does to old clients.
scenario 3-hybrid-only-server-classic-client "-groups X25519MLKEM768" "-groups X25519:secp256r1"

# 4. Server allows ONLY the hybrid group, modern default client.
scenario 4-hybrid-only-server-default-client "-groups X25519MLKEM768" ""

# 5. Key-share guess mismatch: client sends a key share only for its first
#    group (X25519), but the server only accepts X25519MLKEM768.
#    Expected: HelloRetryRequest, then X25519MLKEM768 (costs one extra RTT).
scenario 5-hrr-keyshare-mismatch "-groups X25519MLKEM768" "-groups X25519:X25519MLKEM768"

# 6. Opposite: client only puts a key share on the hybrid group, server only
#    wants SecP256r1MLKEM768 (both are offered in supported_groups).
scenario 6-hrr-other-hybrid "-groups SecP256r1MLKEM768" "-groups X25519MLKEM768:SecP256r1MLKEM768"

# 7. TLS 1.2 cannot do ML-KEM: hybrid groups are defined for TLS 1.3 only.
scenario 7-tls12-hybrid-only "" "-tls1_2 -groups X25519MLKEM768"

# 8. TLS 1.2 with defaults: works, but classic ECDHE only.
scenario 8-tls12-defaults "" "-tls1_2"

echo
echo "Raw logs: $LOGDIR/"
