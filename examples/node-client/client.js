// Node.js TLS client for the lab. No npm packages.
//
//   node client.js [host] [port] [ecdhCurve]
//
// ecdhCurve maps to OpenSSL's groups list (SSL_CTX_set1_groups_list), e.g.
// "X25519MLKEM768" or "X25519:prime256v1". Default: Node's "auto" = OpenSSL defaults.
'use strict';
const tls = require('tls');
const fs = require('fs');
const path = require('path');

const host = process.argv[2] || 'localhost';
const port = Number(process.argv[3] || 18443);
const curve = process.argv[4];
const ca = fs.readFileSync(path.join(__dirname, '..', '..', 'certs', 'server.crt'));

console.log(`[node] ${process.version}, process.versions.openssl=${process.versions.openssl} (compile-time headers)`);

let opts = { host, port, servername: host, ca, minVersion: 'TLSv1.3' };
if (curve) opts.ecdhCurve = curve;
try {
  tls.createSecureContext(curve ? { ecdhCurve: curve } : {});
  console.log(`[node] ecdhCurve=${curve || '(default auto)'} accepted by createSecureContext`);
} catch (e) {
  console.log(`[node] ecdhCurve=${curve} REJECTED: ${e.message}`);
  process.exit(2);
}

const sock = tls.connect(opts, () => {
  console.log(`[node] connected: ${sock.getProtocol()} ${sock.getCipher().name}`);
  // getEphemeralKeyInfo() reports the key exchange on the client side.
  console.log(`[node] getEphemeralKeyInfo(): ${JSON.stringify(sock.getEphemeralKeyInfo())}`);
  sock.end();
});
sock.on('error', (e) => { console.log(`[node] FAILED: ${e.code || ''} ${e.message}`); process.exitCode = 1; });
