# pqc-tls-lab

A small lab for trying **post-quantum hybrid TLS 1.3 (`X25519MLKEM768`)** on APIs and
endpoints, using only OpenSSL, curl, bash, Python stdlib and Node. Every number in this
README comes from my own runs on one Linux laptop (see `results/`).

I'm Hemanth Kolli, a platform and cloud engineer. I'm learning this topic, and this repo
is my notebook for it. Corrections are welcome.

## What is X25519MLKEM768, briefly

In TLS 1.3 the client and server agree on session keys with a key exchange "group".
`X25519MLKEM768` runs classic X25519 **and** ML-KEM-768 (the NIST post-quantum KEM,
FIPS 203) and combines both secrets. Traffic recorded today stays protected even if
X25519 is broken by a future quantum computer ("harvest now, decrypt later").
Certificates and signatures do not change. They stay RSA/ECDSA.

## Prerequisites

| Tool | Used here | Needed for |
|---|---|---|
| OpenSSL | 3.5.5 | 3.5+ for native ML-KEM. Everything uses it |
| curl | 8.18.0 on OpenSSL 3.5.5 | `--curves X25519MLKEM768` checks |
| Python | 3.14.4 (system OpenSSL 3.5.5) | `examples/python-api`, `bench/` |
| Node | 18.19.1 (Ubuntu build) | `examples/node-client` |
| bash, coreutils | | scripts |

No packages, containers or downloads needed. Not available on this machine, so not
used: Docker, Go, Java, nginx, Caddy, HAProxy, tshark/Wireshark.

## Quick start

```bash
./scripts/make-certs.sh                       # throwaway self-signed cert in ./certs (gitignored)
./scripts/check-endpoint.sh cloudflare.com    # does an endpoint do X25519MLKEM768?
./examples/openssl-server/run-demo.sh         # negotiation / fallback / failure
./examples/python-api/run-demo.sh             # Python stdlib HTTPS JSON API
./examples/node-client/run-demo.sh            # Node vs a hybrid-only server
./bench/handshake-bench.sh 300                # bytes + latency + CPU
./scripts/check-public.sh                     # a few handshakes to well-known sites
./scripts/run-all.sh                          # all local demos + bench
```

## Layout

```
scripts/check-endpoint.sh     PQ yes/no for one host (openssl s_client + curl)
scripts/check-public.sh       check-endpoint.sh over a short list of public hosts
scripts/make-certs.sh         self-signed ECDSA P-256 test cert for localhost
scripts/run-all.sh            run all local demos and the benchmark
examples/openssl-server/      8 negotiation scenarios with s_server / s_client
examples/python-api/          http.server + ssl API, client, OPENSSL_CONF group control
examples/node-client/         Node tls client vs hybrid-only server
bench/                        handshake bytes, latency (median/p95), openssl speed
docs/api-checklist.md         what to check for APIs (tested vs from docs)
docs/cloud-testing.md         AWS / GCP / Azure / Cloudflare notes, untested Terraform snippet
results/                      text output of my runs
```

## Checking an endpoint

```console
$ ./scripts/check-endpoint.sh kms.eu-central-1.amazonaws.com
== kms.eu-central-1.amazonaws.com:443  (OpenSSL 3.5.5)
  offered groups                     proto    cipher                   result
  <openssl defaults>                 TLSv1.3  TLS_AES_256_GCM_SHA384   group=X25519MLKEM768     HRR=no  verify=0 (ok)
  X25519MLKEM768                     TLSv1.3  TLS_AES_256_GCM_SHA384   group=X25519MLKEM768     HRR=no  verify=0 (ok)
  X25519                             TLSv1.3  TLS_AES_256_GCM_SHA384   group=X25519             HRR=no  verify=0 (ok)
  secp256r1                          TLSv1.3  TLS_AES_256_GCM_SHA384   group=prime256v1         HRR=no  verify=0 (ok)
  curl --curves X25519MLKEM768: SSL connection using TLSv1.3 / TLS_AES_256_GCM_SHA384 / X25519MLKEM768 / RSASSA-PSS
  RESULT: PQ hybrid = YES (X25519MLKEM768 negotiated when it was the only group offered)
```

The core commands, if you want them without the script:

```bash
openssl s_client -connect HOST:443 -servername HOST -tls1_3 -groups X25519MLKEM768 </dev/null 2>&1 | grep 'Negotiated TLS1.3 group'
curl -sv --curves X25519MLKEM768 -o /dev/null https://HOST/ 2>&1 | grep 'SSL connection'
```

- curl's flag is `--curves` (it sets the OpenSSL groups list). It works on curl 8.18.0 with
  OpenSSL 3.5.5. An unknown name fails with `failed setting curves list`.
- `openssl s_client` prints `Negotiated TLS1.3 group:` for hybrid groups but
  `Peer Temp Key: X25519, 253 bits` for classic ones. The script handles both.
- Local servers with the lab cert: `CHECK_EXTRA="-CAfile certs/server.crt" CURL_EXTRA="--cacert certs/server.crt" ./scripts/check-endpoint.sh localhost 8443`.
  `ALSO="SecP256r1MLKEM768"` probes extra groups.
- The script flags a HelloRetryRequest when the `-trace` output shows two ClientHellos.

## Results

### Public endpoints (2026-12-05, OpenSSL 3.5.5 client)

| Endpoint | Served by | X25519MLKEM768 | SecP256r1MLKEM768 | Default OpenSSL 3.5 client lands on | Notes |
|---|---|---|---|---|---|
| cloudflare.com | Cloudflare | **yes** | no | X25519MLKEM768 | |
| hemanthkolli.com | Cloudflare | **yes** | no | X25519MLKEM768 | my site, free plan defaults |
| www.google.com | Google | **yes** | no | X25519MLKEM768 | |
| github.com | GitHub | **no** | no | X25519 | handshake_failure alert when only PQ offered |
| www.microsoft.com | Akamai (CNAME `*.edgekey.net`) | **yes** | no | X25519MLKEM768 | not Azure Front Door |
| azure.microsoft.com | Akamai (CNAME `*.edgekey.net`) | **yes** | no | X25519MLKEM768 | not Azure Front Door |
| portal.azure.com | Azure Front Door (`*.azurefd.net`) | **yes** | yes | X25519MLKEM768 | plain X25519 over TLS 1.3 refused |
| management.azure.com | Azure Resource Manager | **no** | no | secp521r1 **via HRR** | TCP reset (no alert) for PQ groups and X25519 |
| kms.eu-central-1.amazonaws.com | AWS | **yes** | yes | X25519MLKEM768 | |
| secretsmanager.eu-central-1.amazonaws.com | AWS | **yes** | yes | X25519MLKEM768 | |
| sts.eu-central-1.amazonaws.com | AWS | **yes** | yes | X25519MLKEM768 | plain X25519 over TLS 1.3 refused (close_notify) |
| s3.eu-central-1.amazonaws.com | AWS | **yes** | yes | X25519MLKEM768 | |

Every endpoint that said yes to openssl also said yes to `curl --curves X25519MLKEM768`.
All certificates were classical (ECDSA or RSA). Raw output: `results/public-endpoints-20261205.txt`.
This is one vantage point on one day. CDNs can route you to different edges.

### Local negotiation (examples/openssl-server)

| Server allows | Client offers | Outcome |
|---|---|---|
| defaults | defaults | X25519MLKEM768 |
| defaults | X25519, P-256 only | X25519, **silent fallback** |
| X25519MLKEM768 only | X25519, P-256 only | **handshake failure** (`no suitable key share`) |
| X25519MLKEM768 only | key share for X25519 first | X25519MLKEM768 after **HelloRetryRequest** |
| defaults | TLS 1.2 + X25519MLKEM768 only | **failure**: no ML-KEM in TLS 1.2 |
| defaults | TLS 1.2 | ECDHE X25519, classic |

### Languages

| Client/server | Result |
|---|---|
| Python 3.14.4 `ssl` | Negotiates X25519MLKEM768 by default as server and client (proven with s_client/curl and a hybrid-only server). **No API to set or read the group**: only `set_ecdh_curve`, which rejects `X25519MLKEM768`. `OPENSSL_CONF` with `Groups = ...` works as a process-wide knob |
| Node 18.19.1 (Ubuntu) | **Does** negotiate X25519MLKEM768 against a hybrid-only server, unlike what I expected. The distro build links the system OpenSSL 3.5.5, while `process.versions.openssl` says `3.0.13`. `getEphemeralKeyInfo()` returns `{}` for the hybrid group |

### Benchmark (bench/handshake-bench.sh, N=300 per group, loopback)

CPU: Intel Core i5-5257U (2015 laptop, 4 threads), OpenSSL 3.5.5, Python 3.14.4 client
against `openssl s_server`, full handshakes, no resumption, ECDSA P-256 certificate.

**Bytes on the wire (one handshake):**

| Client offers | ClientHello | as TLS record | ServerHello | total client sent | total client read |
|---|---|---|---|---|---|
| X25519 | 290 | 299 | 118 | 379 | 796 |
| X25519MLKEM768 | 1466 | **1475** | 1206 | 1555 | 1872 |
| SecP256r1MLKEM768 | 1499 | 1508 | 1239 | 1588 | 1919 |
| OpenSSL 3.5 default (2 key shares) | 1524 | **1533** | 1206 | 1613 | 1872 |
| P-384 share first, forcing HRR to X25519MLKEM768 | 357 + retry | | 84 (HRR) | **1931** | 1964 |

With SNI and ALPN to a real host (cloudflare.com) the default ClientHello was **1565 bytes**.
A 1500-byte MTU gives a TCP MSS of 1460 (IPv4) or 1440 (IPv6), so **the hybrid ClientHello
no longer fits in one packet**. Every hybrid row above exceeds 1460. The X25519-only
ClientHello is about 300 bytes.

**Handshake latency (wall clock, loopback):**

| Group | N | median | p95 | client CPU (median) |
|---|---|---|---|---|
| X25519 | 300 | 1.143 ms | 2.081 ms | 0.745 ms |
| X25519MLKEM768 | 300 | 1.493 ms (+0.35 ms, +31%) | 2.875 ms | 0.952 ms |
| SecP256r1MLKEM768 | 300 | 2.038 ms | 3.389 ms | 1.275 ms |

**Primitive CPU cost (`openssl speed`, single thread, 2 s per test):**

| Primitive | ops/s |
|---|---|
| X25519 ECDH | 22,788 |
| P-256 ECDH | 14,840 |
| ML-KEM-768 keygen / encaps / decaps | 12,316 / 17,165 / 14,178 |
| X25519MLKEM768 keygen / encaps / decaps | 8,132 / 6,998 / 8,799 |
| SecP256r1MLKEM768 keygen / encaps / decaps | 10,342 / 6,852 / 6,923 |

Full output: `results/bench-20261205.txt`. Expect much better absolute numbers on a modern
server CPU. The ratio is what matters.

## Honest caveats

- **Loopback hides the network.** RTT is about 0 and the MTU is 65536, so the extra TCP
  segment, HelloRetryRequest round trips and middlebox behaviour do not appear in the
  timings. On a real network the extra round trip from an HRR (one RTT) costs far more
  than the roughly 0.35 ms of CPU.
- Client and server share one old laptop CPU. Latency numbers include both ends and the
  Python overhead.
- Packet-level claims (ClientHello spanning two segments) are calculated from message sizes.
  I could not capture packets (no tshark/tcpdump use here).
- Public endpoint results are from one location on one day.
- Nothing was tested on a real cloud load balancer. `docs/cloud-testing.md` is from docs,
  and its Terraform snippet is untested (only `terraform fmt -check`).
- API gateways, nginx, Go, Java and official Node binaries were not available, so what the docs say
  about them is **from docs**. `docs/api-checklist.md` marks each item.
- The self-signed certificate in `certs/` is for this lab only and is gitignored.

## License

MIT, see [LICENSE](LICENSE).
