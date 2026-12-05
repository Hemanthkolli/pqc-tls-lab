# Node.js client vs a hybrid-only server

```bash
./examples/node-client/run-demo.sh
# or:  node examples/node-client/client.js localhost 18443 [ecdhCurve]
```

The demo runs `openssl s_server -groups X25519MLKEM768 -trace` (hybrid-only) and connects
with Node's `tls` module three times: default settings, `ecdhCurve: 'X25519MLKEM768'`, and
`ecdhCurve: 'X25519:prime256v1'`. The server trace shows which group it picked.

## What I expected vs what happened (tested here)

I expected Node 18 to fail because Node 18 bundles OpenSSL 3.0, which has no ML-KEM.
**That is not what happened on this machine:**

```
node v18.19.1; process.versions.openssl = 3.0.13
process.config.variables.node_shared_openssl = true
  libssl.so.3 => /usr/lib/x86_64-linux-gnu/libssl.so.3     (system OpenSSL 3.5.5)
--- node-default       connected: TLSv1.3 ...   server picked X25519MLKEM768
--- node-hybrid        connected: TLSv1.3 ...   server picked X25519MLKEM768
--- node-classic       FAILED: ssl/tls alert handshake failure (alert 40)
```

The Ubuntu `nodejs` package (18.19.1+dfsg) is built with `--shared-openssl`, so at runtime
it uses the distro's OpenSSL 3.5.5. `process.versions.openssl` reports **3.0.13**, which is
the version of the headers it was compiled against, not the library it actually loaded.

Lessons:

1. **Do not trust `process.versions.openssl` to decide PQ support.** Check
   `process.config.variables.node_shared_openssl` and `ldd $(which node)`, or simply test
   a handshake against a hybrid-only server (this demo).
2. Node 18 does not know about KEM groups: `getEphemeralKeyInfo()` returns `{}` for the
   hybrid handshake, but `{"type":"ECDH","name":"X25519","size":253}` for a classic one.
   So Node 18 cannot report the PQ group from the client side, even when it uses it.
3. `ecdhCurve` is passed to OpenSSL's groups list, so `'X25519MLKEM768'` is accepted when
   the runtime library is 3.5+.

## From docs / third-party reports, NOT tested here

- Official nodejs.org binaries link OpenSSL **statically**. With a Node 18 or Node 20
  binary from nodejs.org (OpenSSL 3.0.x) you should expect a classic X25519 fallback, or a
  failure against a hybrid-only server.
- Node 22 and Node 24 release lines moved their bundled OpenSSL to 3.5.x. A third-party
  test reports v22.22.0 bundling OpenSSL 3.5.4 and v24.13.1 bundling 3.5.5, both
  negotiating X25519MLKEM768 by default. **Verify in the Node changelog** for the exact
  first release in each line before relying on it.
- Node 18 and Node 20 are end-of-life upstream. Pick Node 22 or 24 for new work.
