# Post-quantum hybrid TLS for APIs: checklist

What to check before (and after) you turn on `X25519MLKEM768` for an API or endpoint.

Labels used below:

- **[tested here]**: I ran this in this lab (see `results/`).
- **[from docs]**: taken from vendor docs, release notes or third-party write-ups. Not tested
  by me. Verify before you rely on it.

## Why bother, in one paragraph

Hybrid key exchange protects the *session keys* against "harvest now, decrypt later":
someone records your TLS traffic today and decrypts it once a large quantum computer exists.
`X25519MLKEM768` combines classic X25519 with ML-KEM-768 (FIPS 203), so the connection stays
safe if either part holds. It does **not** change your certificates or authentication.

## 1. Protocol

- [ ] **TLS 1.3 is required.** ML-KEM hybrid groups do not exist in TLS 1.2. A TLS 1.2
      connection is always classic. **[tested here]** (`examples/openssl-server`, scenario 7)
- [ ] Keep TLS 1.2 enabled for old clients if you need them, but know that those
      connections are not PQ-protected.
- [ ] Group codepoints: `X25519MLKEM768` = 0x11EC (4588), `SecP256r1MLKEM768` = 0x11EB
      (4587). The 4588 value shows in `openssl s_client -trace`. **[tested here]**
      The IETF draft (draft-ietf-tls-ecdhe-mlkem) is reported to be published as RFC 10024.
      **[from docs]**

## 2. Where TLS ends: every hop is its own handshake

```
client --(1)--> CDN / edge --(2)--> load balancer --(3)--> API gateway --(4)--> service
```

- [ ] List each TLS hop. PQ on hop (1) says nothing about hops (2) to (4).
- [ ] Edge services usually cover only client to edge. Azure Front Door's PQ policy
      applies to the client to Front Door hop, not Front Door to origin **[from docs]**.
      Cloudflare has separate settings for origin connections **[from docs]**.
- [ ] Inside a VPC, decide whether the backend hop needs PQ too. If the data has a long
      secrecy lifetime and the backend hop crosses networks you do not control, it does.
- [ ] Check the termination software on each hop: its TLS library *and version* decides
      everything (next section).

## 3. Clients and SDKs: who can actually do it

| Stack | PQ hybrid by default? | Status |
|---|---|---|
| OpenSSL 3.5+ (C, and anything linked to it) | Yes, `X25519MLKEM768` first, plus an `X25519` key share | **[tested here]** 3.5.5 |
| curl on OpenSSL 3.5+ | Yes. Force it with `--curves X25519MLKEM768` | **[tested here]** curl 8.18.0 |
| Python 3.14 `ssl` on system OpenSSL 3.5 | Yes, but no API to set or read the group; use `OPENSSL_CONF` | **[tested here]** |
| Python 3.15 | Adds `set_groups()`, `get_groups()`, `SSLSocket.group()` | **[from docs]** |
| Node 18 (Ubuntu distro build, shared system OpenSSL 3.5.5) | Yes. `process.versions.openssl` wrongly says 3.0.13 | **[tested here]** |
| Node 18/20 official binaries (static OpenSSL 3.0) | No | **[from docs]** |
| Node 22 / 24 official binaries (OpenSSL 3.5.x bundled in recent releases) | Yes | **[from docs]**, third-party test; check the changelog |
| Go 1.24+ `crypto/tls` | Yes (`X25519MLKEM768`). Go 1.23 used the older Kyber draft | **[from docs]** |
| Java: JDK 27 (JEP 527) | Yes, `X25519MLKEM768` first in the default named groups | **[from docs]** |
| Java: JDK 24 to 26 | ML-KEM API exists (JEP 496), but not in TLS | **[from docs]** |
| BoringSSL / Chrome 131+, Firefox 132+ | Yes | **[from docs]** |
| AWS SDKs | Depends on the HTTP client and TLS library (CRT/s2n-tls, AWS-LC). Check per SDK | **[from docs]** |
| Windows Schannel / .NET on Windows | ML-KEM hybrid in recent Windows builds | **[from docs]**, verify per OS build |

- [ ] **Check the runtime library, not the label.** Static vs shared linking decides it.
      In my Node test the version string was wrong. **[tested here]**
- [ ] Container base images: the OpenSSL inside the image is what counts, not the host's.

## 4. Servers, load balancers and API gateways

- [ ] **nginx / OpenResty:** needs to be built against OpenSSL 3.5+. `ssl_ecdh_curve auto`
      (the default) inherits OpenSSL's defaults. **[from docs]**
- [ ] **Explicit group lists disable PQ.** If a config sets something like
      `ssl_ecdh_curve X25519:prime256v1`, an OpenSSL 3.5 server will never pick the
      hybrid. The same applies to `Groups =` in an OpenSSL config and `-groups` in
      s_server. **[tested here]** with OpenSSL config and s_server; nginx itself
      **[from docs]**
- [ ] **Your API gateway or reverse proxy** (for example Envoy, HAProxy, Traefik, Caddy
      or a managed gateway): find out which TLS library and version it actually
      uses (many bundle their own OpenSSL or BoringSSL), and search its rendered config
      for a pinned curve or group list. Then test the real listener with
      `scripts/check-endpoint.sh`. Change TLS settings through your normal config or
      deployment pipeline, not by hand. **Not tested here; no gateway on this machine.**
- [ ] **AWS ALB/NLB:** pick a `*-PQ-2025-09` security policy (see `docs/cloud-testing.md`).
      **[from docs]**
- [ ] Do **not** make a public API hybrid-only yet. Classic-only clients fail hard
      (`handshake failure`, alert 40). **[tested here]** Some servers reset the TCP
      connection instead of sending an alert, which is harder to debug:
      `management.azure.com` did this for groups it does not support. **[tested here]**

## 5. Bigger ClientHello: middleboxes, WAFs, proxies

- [ ] The hybrid key share adds about 1.2 KB. My ClientHello grew from 290 bytes (X25519
      only) to 1466 bytes (X25519MLKEM768 only) and 1524 bytes (OpenSSL default with two
      key shares). With SNI and ALPN to a real host it was 1565 bytes. **[tested here]**
- [ ] That is more than one TCP segment (MSS 1460 on a 1500-byte MTU path, less with
      IPv6, VPN or tunnel overhead). The ClientHello no longer fits in one packet.
      **[tested here]** (by size; packet capture not done, no tshark available)
- [ ] Known failure mode: middleboxes, firewalls, IDS/WAF appliances and some TLS servers
      that expect the whole ClientHello in one packet or one `read()` and drop or reset the
      connection. Browser vendors hit this when rolling out Kyber. **[from docs]**
- [ ] Test through the real path: corporate proxy, egress firewall, NAT gateway, WAF,
      service mesh sidecar, with a client that sends the hybrid share.
- [ ] TLS-inspecting proxies terminate TLS themselves. Your client then negotiates with
      the proxy, and the proxy decides what happens upstream.

## 6. HelloRetryRequest (HRR) cost

- [ ] A client sends key shares only for the groups it guesses the server will accept.
      If the server accepts none of them but supports another listed group, it sends an
      HRR. That costs **one extra round trip** and a second ClientHello. **[tested here]**
      (scenarios 5 and 6; `bench/` HRR row: 1931 bytes sent instead of 1555)
- [ ] OpenSSL 3.5 clients send both an `X25519MLKEM768` and an `X25519` key share, so a
      classic server avoids an HRR. **[tested here]**
- [ ] Watch for servers that only accept NIST curves: `management.azure.com` answered
      OpenSSL's default ClientHello with an HRR and picked `secp521r1`. **[tested here]**
- [ ] AWS STS and the Azure portal (Front Door) accepted `X25519MLKEM768`,
      `SecP256r1MLKEM768` and `secp256r1`, but refused plain `X25519` over TLS 1.3.
      **[tested here]**

## 7. mTLS

- [ ] Client certificates are about authentication. Hybrid key exchange works the same with
      or without mTLS. The client certificate is still classical (RSA/ECDSA).
- [ ] Check that whatever validates client certs (gateway, sidecar) runs on a
      PQ-capable TLS library, because it is also the endpoint that negotiates the group.
- [ ] Not tested here.

## 8. Certificates are still classical

- [ ] PQ key exchange does **not** need new certificates. Everything in this lab used a
      classic ECDSA P-256 certificate, and the public endpoints served ECDSA or RSA
      certificates. **[tested here]**
- [ ] PQ signatures (ML-DSA certificates) are a separate, later step. They are not in the
      public WebPKI yet and are much larger (several KB per certificate chain). **[from docs]**

## 9. Monitoring and logging

- [ ] Log the **negotiated group**, not just TLS version and cipher. A classic-only
      connection shows the same `TLSv1.3 / TLS_AES_256_GCM_SHA384` as a PQ one.
      **[tested here]** (Python scenario C)
- [ ] Where to get it:
  - `openssl s_client`: `Negotiated TLS1.3 group:` (classic groups show as `Peer Temp Key:`)
    **[tested here]**
  - `curl -v`: `SSL connection using TLSv1.3 / <cipher> / X25519MLKEM768 / ...`
    **[tested here]**
  - nginx: `$ssl_curve` / `$ssl_curves` log variables **[from docs]**, verify that your
    build prints the hybrid name
  - Python 3.15 `SSLSocket.group()`, Go `tls.ConnectionState.CurveID` **[from docs]**
  - Node 18 `getEphemeralKeyInfo()` returns `{}` for hybrid groups **[tested here]**
- [ ] Track the share of PQ connections per client type and alert if it drops after a
      config or library change.
- [ ] Probe your own endpoints regularly with `scripts/check-endpoint.sh`.

## 10. Performance

- [ ] Loopback cost on my laptop CPU (i5-5257U): median handshake 1.14 ms with X25519 vs
      1.49 ms with X25519MLKEM768 (+0.35 ms, about +31%), p95 2.08 vs 2.88 ms, N=300.
      **[tested here]** (`bench/`)
- [ ] Extra bytes: about +1.2 KB from client and +1.1 KB from server per full handshake.
      Session resumption avoids the key exchange cost. **[tested here]** (bytes); resumption
      not measured.
- [ ] Real networks add the extra segment and possibly HRR round trips. These dominate the
      CPU cost and are not visible on loopback.

## 11. FIPS

- [ ] `X25519MLKEM768` includes X25519, which is not a FIPS-approved curve. NIST guidance
      allows a hybrid where the approved component is ML-KEM, but your auditor decides.
      **[from docs]**
- [ ] `SecP256r1MLKEM768` uses only NIST algorithms and is the usual choice for strict FIPS
      setups. AWS has FIPS PQ ELB policies (`ELBSecurityPolicy-TLS13-1-2-Res-FIPS-PQ-2025-09`).
      **[from docs]**
- [ ] The OpenSSL 3.5 FIPS provider includes ML-KEM. Check the validation status of the
      exact module version you deploy. **[from docs]**
- [ ] AWS KMS, Secrets Manager, STS and S3 in eu-central-1 accepted `SecP256r1MLKEM768`.
      Cloudflare, Google, the Akamai-served Microsoft sites and GitHub did not.
      **[tested here]**
