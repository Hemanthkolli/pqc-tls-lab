#!/usr/bin/env python3
"""Time N full TLS 1.3 handshakes (no resumption) from Python's ssl module.

    OPENSSL_CONF=groups.cnf python3 handshake_timer.py HOST PORT N CAFILE

The key-exchange group is chosen by the OPENSSL_CONF file (Groups = ...),
because Python 3.14 has no SSLContext.set_groups(). Prints one JSON line with
wall-clock and CPU (process) timings per handshake in milliseconds.
"""
import json
import socket
import ssl
import statistics
import sys
import time

host, port, n, cafile = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
ctx = ssl.create_default_context(cafile=cafile)
ctx.minimum_version = ssl.TLSVersion.TLSv1_3


def one():
    raw = socket.create_connection((host, port))
    raw.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    w0, c0 = time.perf_counter(), time.process_time()
    s = ctx.wrap_socket(raw, server_hostname="localhost")  # handshake happens here
    w1, c1 = time.perf_counter(), time.process_time()
    s.close()
    return (w1 - w0) * 1000, (c1 - c0) * 1000


for _ in range(10):  # warm-up
    one()
wall, cpu = zip(*(one() for _ in range(n)))


def pct(xs, p):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(round(p / 100 * (len(xs) - 1))))]


print(json.dumps({
    "n": n,
    "wall_median_ms": round(statistics.median(wall), 3),
    "wall_p95_ms": round(pct(wall, 95), 3),
    "wall_mean_ms": round(statistics.mean(wall), 3),
    "client_cpu_median_ms": round(statistics.median(cpu), 3),
}))
