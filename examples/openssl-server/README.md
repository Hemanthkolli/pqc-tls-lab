# OpenSSL server: negotiation, fallback, failure

```bash
./examples/openssl-server/run-demo.sh
```

Starts a fresh `openssl s_server` on `127.0.0.1:18443` for each scenario, connects once
with `openssl s_client`, and prints the outcome. Raw `-trace` logs go to
`results/openssl-server/` (gitignored).

Result from my run (OpenSSL 3.5.5, full output in `results/openssl-server-demo.txt`):

| # | Server `-groups` | Client `-groups` | Result | ClientHello |
|---|---|---|---|---|
| 1 | defaults | defaults | TLS 1.3, **X25519MLKEM768** | 1524 B |
| 2 | defaults | `X25519:secp256r1` | TLS 1.3, X25519 (silent classic fallback) | 292 B |
| 3 | `X25519MLKEM768` | `X25519:secp256r1` | **handshake failure** (server: `no suitable key share`) | 292 B |
| 4 | `X25519MLKEM768` | defaults | TLS 1.3, X25519MLKEM768 | 1524 B |
| 5 | `X25519MLKEM768` | `X25519:X25519MLKEM768` | X25519MLKEM768 after **HelloRetryRequest** (2 ClientHellos) | 292 B, then retry |
| 6 | `SecP256r1MLKEM768` | `X25519MLKEM768:SecP256r1MLKEM768` | SecP256r1MLKEM768 after **HelloRetryRequest** | 1468 B, then retry |
| 7 | defaults | `-tls1_2 -groups X25519MLKEM768` | **handshake failure** (server: `no shared cipher`) | 158 B |
| 8 | defaults | `-tls1_2` | TLS 1.2, ECDHE X25519 (classic only) | 182 B |

What it shows:

- OpenSSL 3.5 defaults on both ends give you PQ hybrid with zero configuration.
- A server that still allows classic groups falls back **silently**. Nothing errors, so
  you only notice by monitoring the negotiated group.
- A server that allows *only* hybrid groups locks out every classic-only client. Do not
  do this on a public API yet.
- The key share a client sends is a guess. If the server does not accept that group but
  does accept another group the client listed, it sends a HelloRetryRequest: one extra
  round trip.
- ML-KEM hybrid groups exist only in TLS 1.3. A TLS 1.2 connection is always classic.
  (In scenario 7 the only group offered is unusable in TLS 1.2, so no ECDHE suite was
  possible and the server found no shared cipher.)

Note: OpenSSL 3.5's default *client* group list does not include `SecP256r1MLKEM768`;
its defaults are `X25519MLKEM768` and `X25519` key shares plus classic NIST/FFDHE groups.
