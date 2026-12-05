#!/usr/bin/env python3
"""Python stdlib HTTPS client for the lab API.

    python3 client.py [https://localhost:8443/api/tls]
"""
import json
import ssl
import sys
import urllib.request
from pathlib import Path

CERTS = Path(__file__).resolve().parents[2] / "certs"
url = sys.argv[1] if len(sys.argv) > 1 else "https://localhost:8443/api/tls"

ctx = ssl.create_default_context(cafile=str(CERTS / "server.crt"))
ctx.minimum_version = ssl.TLSVersion.TLSv1_3

print(f"[client] {ssl.OPENSSL_VERSION}")
print(f"[client] group APIs on SSLContext: "
      f"{[a for a in dir(ctx) if 'group' in a or 'curve' in a]}")
try:
    with urllib.request.urlopen(url, context=ctx, timeout=5) as r:
        print(f"[client] HTTP {r.status}")
        print(json.dumps(json.load(r), indent=2))
except Exception as e:  # show the TLS error plainly
    print(f"[client] FAILED: {e!r}")
    sys.exit(1)
