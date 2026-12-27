#!/usr/bin/env node
// Calls the App Store Connect API with the key on this Mac.
//
// Usage: tools/asc.mjs <GET|POST|...> <path> [json-body]
//   path starts with /v1/, for example "/v1/apps".
//
// Credentials never enter the repository. Defaults:
//   ASC_KEY_ID      from ~/.netisland/asc-key-id
//   ASC_ISSUER_ID   from ~/.netisland/asc-issuer-id
//   ASC_KEY_PATH    ~/.netisland/AuthKey_<key id>.p8
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const dir = path.join(os.homedir(), '.netisland');
const read = (name) => fs.readFileSync(path.join(dir, name), 'utf8').trim();
const keyID = process.env.ASC_KEY_ID || read('asc-key-id');
const issuerID = process.env.ASC_ISSUER_ID || read('asc-issuer-id');
const keyPath = process.env.ASC_KEY_PATH || path.join(dir, `AuthKey_${keyID}.p8`);

const [method = 'GET', route, body] = process.argv.slice(2);
if (!route || !/^\/v[12]\//.test(route)) {
  console.error('usage: tools/asc.mjs <METHOD> <path starting with /v1/ or /v2/> [json-body]');
  process.exit(2);
}

// ES256 JWT: the API accepts a token of at most 20 minutes.
const b64url = (text) => Buffer.from(text).toString('base64url');
const now = Math.floor(Date.now() / 1000);
const header = b64url(JSON.stringify({ alg: 'ES256', kid: keyID, typ: 'JWT' }));
const payload = b64url(JSON.stringify({ iss: issuerID, iat: now, exp: now + 1200, aud: 'appstoreconnect-v1' }));
const signer = crypto.createSign('SHA256');
signer.update(`${header}.${payload}`);
signer.end();
const jwt = `${header}.${payload}.${derToRaw(signer.sign(fs.readFileSync(keyPath))).toString('base64url')}`;

// OpenSSL signs ECDSA as DER (SEQUENCE of two INTEGERs). A JWT carries the
// raw pair instead: r and s, each left-padded to the curve's 32 bytes.
function derToRaw(der) {
  const unpadded = (start, length) => {
    const bytes = der.subarray(start, start + length);
    let first = 0;
    while (first < bytes.length - 1 && bytes[first] === 0) first += 1;
    const value = bytes.subarray(first);
    const out = Buffer.alloc(32);
    out.set(value, 32 - value.length);
    return out;
  };
  const rStart = 4;
  const rLength = der[3];
  const sStart = rStart + rLength + 2;
  const sLength = der[rStart + rLength + 1];
  return Buffer.concat([unpadded(rStart, rLength), unpadded(sStart, sLength)]);
}

const response = await fetch(`https://api.appstoreconnect.apple.com${route}`, {
  method,
  headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
  body: body === undefined ? undefined : body,
});
const text = await response.text();
let json = null;
try { json = JSON.parse(text); } catch {}
if (!response.ok) {
  console.error(`${response.status} ${response.statusText}`);
  console.error(JSON.stringify(json?.errors ?? text, null, 2));
  process.exit(1);
}
process.stdout.write(json === null ? text + '\n' : JSON.stringify(json, null, 2) + '\n');
