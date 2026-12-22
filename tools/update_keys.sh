#!/bin/zsh
# Generates the Ed25519 pair that signs update manifests (docs/RELEASE.md).
#
# Private: ~/.netisland/update-signing.pem  (0600, outside the repo, never CI)
# Public:  ~/.netisland/update-signing-pub.pem
#
# The script prints the raw public key (last 32 bytes of the SPKI DER,
# base64) to paste into Sources/NetIslandKit/Updater/UpdateTrust.swift.
#
# --force replaces an existing pair. That silently breaks trust for every
# installed copy that still carries only the old public key — follow the
# rotation runbook in docs/RELEASE.md instead of --forcing casually.
#
# Usage: tools/update_keys.sh [--force]
set -euo pipefail

dir="$HOME/.netisland"
key="$dir/update-signing.pem"
pub="$dir/update-signing-pub.pem"

if [[ -f "$key" && " $* " != *" --force "* ]]; then
  echo "$key exists; pass --force to replace it (see docs/RELEASE.md rotation)"
  exit 1
fi

umask 077
mkdir -p "$dir"
chmod 700 "$dir"
openssl genpkey -algorithm ED25519 -out "$key"
openssl pkey -in "$key" -pubout -out "$pub"
chmod 600 "$key" "$pub"

raw=$(openssl pkey -in "$key" -pubout -outform DER 2>/dev/null | tail -c 32 | base64)
echo "keypair written ($key, $pub)"
echo "paste into Sources/NetIslandKit/Updater/UpdateTrust.swift:"
echo "        \"$raw\","
