#!/usr/bin/env python3
"""Tiny HTTPS JSON API using only the Python standard library.

    python3 server.py [--port 8443]

Python's ssl module wraps the system OpenSSL. If that OpenSSL is 3.5+, the
server offers X25519MLKEM768 by default with no code changes. Python 3.14 has
no API to choose or read the TLS 1.3 group (see README); to restrict groups,
use an OpenSSL config file via OPENSSL_CONF (see openssl-hybrid-only.cnf).
"""
import argparse
import json
import ssl
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

CERTS = Path(__file__).resolve().parents[2] / "certs"


class Handler(BaseHTTPRequestHandler):
    def _json(self, status, body):
        data = json.dumps(body, indent=2).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        tls = self.connection  # an ssl.SSLSocket
        if self.path == "/health":
            self._json(200, {"status": "ok"})
        elif self.path == "/api/tls":
            name, proto, bits = tls.cipher()
            self._json(200, {
                "tls_version": tls.version(),
                "cipher": name,
                # Python 3.14 cannot tell us the key-exchange group:
                "group": getattr(tls, "group", lambda: "n/a (no SSLSocket.group() in this Python)")(),
                "server_openssl": ssl.OPENSSL_VERSION,
            })
        else:
            self._json(404, {"error": "not found"})

    def log_message(self, fmt, *args):  # keep output short
        print(f"[server] {self.address_string()} {fmt % args}", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8443)
    args = ap.parse_args()

    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_3  # PQ hybrids exist only in TLS 1.3
    ctx.load_cert_chain(CERTS / "server.crt", CERTS / "server.key")

    httpd = ThreadingHTTPServer((args.host, args.port), Handler)
    httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
    print(f"[server] {ssl.OPENSSL_VERSION}; listening on https://{args.host}:{args.port}", flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    main()
