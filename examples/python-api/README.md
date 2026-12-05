# Python stdlib HTTPS JSON API

```bash
./examples/python-api/run-demo.sh        # starts server.py, runs client.py, s_client, curl
# or by hand:
python3 examples/python-api/server.py --port 8443 &
python3 examples/python-api/client.py https://localhost:8443/api/tls
curl -v --cacert certs/server.crt https://localhost:8443/api/tls 2>&1 | grep 'SSL connection'
```

## What I found (Python 3.14.4, linked against OpenSSL 3.5.5) - tested here

- **It negotiates X25519MLKEM768 by default** on both server and client, because the
  `ssl` module uses the system OpenSSL and OpenSSL 3.5 puts the hybrid first. No code change.
  Proof: `openssl s_client` and `curl -v` against `server.py` both report
  `X25519MLKEM768`, and the default Python client succeeds against a hybrid-only server.
- **Python 3.14 has no API to choose or read the group.**
  `dir(ssl.SSLContext)` contains only `set_ecdh_curve`; there is no `set_groups`,
  `get_groups` or `SSLSocket.group()`.
  `ctx.set_ecdh_curve("X25519MLKEM768")` raises `ValueError: unknown elliptic curve name`
  (it only takes one classic curve name, and even `x25519` lowercase fails).
- **Workaround that works: an OpenSSL config file.** `OPENSSL_CONF=openssl-hybrid-only.cnf`
  with `Groups = X25519MLKEM768` in `system_default_sect` makes the Python server
  hybrid-only. Classic clients (`s_client -groups X25519`, `curl --curves X25519:secp256r1`,
  and a Python client run with `openssl-classic-only.cnf`) then fail with
  `handshake failure (alert 40)`. Scenario D in the demo proves the config is applied.
  Caveat: `OPENSSL_CONF` applies to the whole process, not per context.
- **Monitoring gap:** a classic-only Python client gets the same `tls_version` and
  `cipher` as a PQ one (scenario C). From inside Python 3.14 you cannot tell them apart.

## From docs, not tested here

- CPython added `SSLContext.set_groups()`, `SSLContext.get_groups()` and
  `SSLSocket.group()` for **Python 3.15** (gh-136306). `group()` needs OpenSSL 3.2+,
  `get_groups()` needs OpenSSL 3.5+. `server.py` already calls `group()` if it exists.
- Python builds that bundle their own OpenSSL (python.org macOS/Windows installers,
  some containers) only get ML-KEM if that bundled OpenSSL is 3.5+. Check
  `python3 -c "import ssl; print(ssl.OPENSSL_VERSION)"`.
