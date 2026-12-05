#!/usr/bin/env bash
# check-endpoint.sh <host> [port]
#
# Does this endpoint negotiate the post-quantum hybrid group X25519MLKEM768
# over TLS 1.3? Read-only: it performs three TLS handshakes with openssl
# s_client and one HTTPS HEAD-style request with curl, then disconnects.
#
# Needs: OpenSSL >= 3.5 (native ML-KEM). curl built on OpenSSL >= 3.5 for the curl check.
set -uo pipefail

HOST="${1:-}"
PORT="${2:-443}"
if [[ -z "$HOST" ]]; then
  echo "usage: $0 <host> [port]" >&2
  exit 2
fi
TIMEOUT="${TIMEOUT:-10}"
# Optional: ALSO="SecP256r1MLKEM768" probes extra groups one at a time.
# Extra s_client args (e.g. CHECK_EXTRA="-CAfile certs/server.crt" for the local lab server)
EXTRA="${CHECK_EXTRA:-}"

# Run one handshake. $1 = label, $2 = groups ("" = OpenSSL defaults)
handshake() {
  local groups="$1" out
  local gargs=()
  [[ -n "$groups" ]] && gargs=(-groups "$groups")
  # shellcheck disable=SC2086
  out=$(echo | timeout "$TIMEOUT" openssl s_client -connect "$HOST:$PORT" -servername "$HOST" \
        -tls1_3 "${gargs[@]}" $EXTRA -trace 2>&1)
  local proto cipher group hrr verify
  proto=$(grep -m1 -E '^Protocol( version)?:' <<<"$out" | sed -E 's/^Protocol( version)?: *//')
  cipher=$(grep -m1 -E 'Cipher is ' <<<"$out" | sed -E 's/.*Cipher is //')
  group=$(grep -m1 -E 'Negotiated TLS1.3 group:' <<<"$out" | sed -E 's/.*group: *//')
  # For classic groups OpenSSL 3.5 prints "Peer Temp Key: X25519, 253 bits" instead.
  if [[ -z "$group" || "$group" == "<NULL>" ]]; then
    group=$(grep -m1 -E '(Peer|Server) Temp Key:' <<<"$out" | sed -E 's/.*Temp Key: *//; s/, [0-9]+ bits//; s/ECDH, //')
  fi
  verify=$(grep -m1 -E '^Verify return code:' <<<"$out" | sed -E 's/^Verify return code: *//')
  # A HelloRetryRequest shows up in -trace as a second ClientHello: the server
  # liked none of our key shares and asked us to send another one (+1 round trip).
  if [[ $(grep -c 'ClientHello, Length=' <<<"$out") -gt 1 ]]; then hrr="yes"; else hrr="no"; fi
  if [[ -z "$cipher" || "$cipher" == "(NONE)" ]]; then
    local err
    # stderr and stdout interleave, so pull out just the alert / error token.
    err=$(grep -oE 'description=[a-z_ ]+\([0-9]+\)|error:[0-9A-F]{8}:SSL routines:[^:]*:[a-z_ /]+|errno=[0-9]+|Connection refused|timed out' <<<"$out" | head -1)
    [[ "$err" == errno=104 ]] && err="errno=104: TCP reset by peer, no TLS alert"
    printf '  %-34s FAILED  (%s)\n' "${groups:-<openssl defaults>}" "${err:-no handshake}"
    return 1
  fi
  printf '  %-34s %-8s %-24s group=%-18s HRR=%-3s verify=%s\n' \
    "${groups:-<openssl defaults>}" "$proto" "$cipher" "${group:-?}" "$hrr" "${verify:-?}"
  [[ "$group" == "X25519MLKEM768" ]] && return 0 || return 3
}

echo "== $HOST:$PORT  ($(openssl version | cut -d' ' -f1-2))"
echo "  offered groups                     proto    cipher                   result"

handshake ""                    ; rc_default=$?
handshake "X25519MLKEM768"      ; rc_pq=$?
handshake "X25519"              ; rc_x25519=$?
handshake "secp256r1"           ; rc_p256=$?
# Optional extra groups to probe, e.g. ALSO="SecP256r1MLKEM768 secp256r1"
for g in ${ALSO:-}; do handshake "$g"; done

# curl: the flag is --curves (it maps to OpenSSL's groups list).
curl_line=""
if command -v curl >/dev/null; then
  curl_line=$(curl -sv --max-time "$TIMEOUT" --curves X25519MLKEM768 -o /dev/null \
      ${CURL_EXTRA:-} "https://$HOST:$PORT/" 2>&1 | grep -m1 -E 'SSL connection using|failed|error' )
  echo "  curl --curves X25519MLKEM768: ${curl_line#\* }"
fi

if [[ $rc_pq -eq 0 ]]; then
  echo "  RESULT: PQ hybrid = YES (X25519MLKEM768 negotiated when it was the only group offered)"
  [[ $rc_default -eq 0 ]] && echo "          default OpenSSL 3.5 client also lands on X25519MLKEM768"
  [[ $rc_x25519 -ne 3 ]] && echo "  NOTE: plain X25519 over TLS 1.3 was refused by this server"
  exit 0
else
  echo "  RESULT: PQ hybrid = NO  (server refused or did not select X25519MLKEM768; classic fallback: X25519 $([[ $rc_x25519 -eq 3 ]] && echo ok || echo FAILED), P-256 $([[ $rc_p256 -eq 3 ]] && echo ok || echo FAILED))"
  exit 1
fi
