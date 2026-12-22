#!/bin/zsh
# Generates the Ed25519 pair that signs update manifests (docs/RELEASE.md).
#
# Private: ~/.netisland/update-signing.pem  (0600, outside the repo, never CI)
# Public:  ~/.netisland/update-signing-pub.pem
#
# The script prints the raw public key (last 32 bytes of the SPKI DER,
# base64) to paste into Sources/NetIslandKit/Updater/UpdateTrust.swift.
#
# --force starts a rotation: the existing private key is KEPT as
# ~/.netisland/update-signing.previous.pem and a new pair is generated.
# Sign the transition release with the old key (UPDATE_SIGNING_KEY=…), then
# switch to the new default key — see the rotation runbook in
# docs/RELEASE.md.
#
# Usage: tools/update_keys.sh [--force]
set -euo pipefail

dir="$HOME/.netisland"
key="$dir/update-signing.pem"
pub="$dir/update-signing-pub.pem"

if [[ -f "$key" && " $* " != *" --force "* ]]; then
  echo "$key exists; pass --force to rotate (see docs/RELEASE.md)"
  exit 1
fi

umask 077
mkdir -p "$dir"
chmod 700 "$dir"
if [[ -f "$key" ]]; then
  mv -f "$key" "$dir/update-signing.previous.pem"
  [[ -f "$pub" ]] && mv -f "$pub" "$dir/update-signing-previous-pub.pem"
fi
openssl genpkey -algorithm ED25519 -out "$key"
openssl pkey -in "$key" -pubout -out "$pub"
chmod 600 "$key" "$pub"

raw=$(openssl pkey -in "$key" -pubout -outform DER 2>/dev/null | tail -c 32 | base64)
echo "keypair written ($key, $pub)"
echo "paste into Sources/NetIslandKit/Updater/UpdateTrust.swift:"
echo "        \"$raw\","
