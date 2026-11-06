#!/bin/zsh
# Creates the local self-signed code-signing identity used by build.sh.
#
# Why: an ad-hoc signature's cdhash changes on every rebuild. TCC keys the
# Accessibility grant to that cdhash, so each build silently invalidates the
# grant and the person must re-authorise in System Settings. A stable local
# certificate keeps one identity across rebuilds — authorise once, done.
#
# This is a LOCAL identity for this Mac only. It is not an Apple Developer ID
# and cannot be used for notarisation or distribution outside this machine.
#
# Usage: tools/make_signing_identity.sh
set -euo pipefail

name="NetIsland Local Development"
kc="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$name\""; then
  echo "already present: $name"
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
key="$work/signing.key"
cer="$work/signing.cer"
p12="$work/signing.p12"

openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
  -keyout "$key" -out "$cer" \
  -subj "/CN=$name/O=NetIsland/C=US" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -addext "basicConstraints=critical,CA:FALSE" 2>/dev/null

# SHA-1 PBE + a non-empty password: `security import` rejects both the
# OpenSSL 4 default (AES) and an empty passphrase with "MAC verification
# failed during PKCS12 import".
openssl pkcs12 -export -inkey "$key" -in "$cer" -out "$p12" \
  -passout pass:netisland-local \
  -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 2>/dev/null

security import "$p12" -k "$kc" -P "netisland-local" -A \
  -T /usr/bin/codesign -T /usr/bin/security
# trustRoot in the LOGIN keychain only: enough for codesign to verify, no
# admin prompt, no system-wide trust change.
security add-trusted-cert -r trustRoot -k "$kc" "$cer" 2>/dev/null || \
  echo "note: trust setting may need one GUI confirmation"

echo "created: $name"
security find-identity -v -p codesigning | head -5
