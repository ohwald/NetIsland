# Releases and online updates

NetIsland updates itself from a signed manifest on GitHub Releases. The
trust anchor is an Ed25519 key pair; GitHub and HTTPS are delivery, never
trust. **The private key never enters this repo, CI, or any sync folder.**

## Pieces

| Piece | Where | Job |
| --- | --- | --- |
| Signing key | `~/.netisland/update-signing.pem` (0600, this Mac only) | Signs every `latest.json` |
| Public key | `Sources/NetIslandKit/Updater/UpdateTrust.swift` | Compiled into the app; the only thing the updater trusts |
| Manifest | `latest.json` release asset | version, build, zip SHA-256, zip URL, Ed25519 signature |
| Release zip | `NetIsland-<version>.zip` release asset | The app bundle, ditto-zipped |
| Updater | `NetIslandKit/Updater/` + `UpdateCenter.swift` | Fetch, verify, download, pin hash, swap bundle, relaunch |

## Security model

An install happens only when ALL of these hold:

1. The manifest's Ed25519 signature verifies against the compiled public
   key. Everything that decides an install (version, build, hash, URL) is
   inside the signature; release notes are display-only.
2. The manifest format is known (`format: 1`), so old apps refuse manifest
   shapes they cannot judge.
3. The release URL is https **on the feed's own host** — a leaked signing
   key cannot redirect installs to another server (and App Transport
   Security refuses plain http regardless).
4. The downloaded zip's SHA-256 matches the signed manifest byte for byte.
5. The unpacked bundle is named NetIsland.app, carries our bundle ID, and
   passes `codesign --verify --strict`.
6. The swap is a same-volume atomic rename beside the running app, and only
   a strictly newer version is ever offered — no rollback, no replay.

Known limits, on purpose: a stolen signing key can publish signed updates
until apps ship that drop the key — that is what rotation (below) manages;
the feed host itself stays trusted.

## First release (one-time setup)

1. `tools/update_keys.sh` — creates the key pair and prints the raw public
   key for `UpdateTrust.swift`. (Done on this Mac: the key lives at
   `~/.netisland/`, the public key is already compiled in.)
2. The canonical repo is `ohwald/NetIsland`. The feed is the stable
   "latest release" asset URL of the manifest — this exact string is
   `UPDATE_FEED_URL` everywhere (build, signing, docs):
   `https://github.com/ohwald/NetIsland/releases/latest/download/latest.json`.
   The zip asset URL is derived from its directory by `sign_update.sh`.
3. Before pushing, check `git status`: no `.pem`, no `.release/` may be
   staged (`.gitignore` blocks both — keep it that way).

## Cutting a release

```zsh
FEED=https://github.com/ohwald/NetIsland/releases/latest/download/latest.json
VERSION=1.2.0 UPDATE_FEED_URL=$FEED ./build.sh
UPDATE_FEED_URL=$FEED tools/sign_update.sh 1.2.0 "One line per change."
gh release create v1.2.0 .release/NetIsland-1.2.0.zip .release/latest.json \
  --title "NetIsland 1.2.0" --notes "…"
```

`sign_update.sh` derives the zip URL from the feed's directory, refuses a
feed that does not end in `/latest.json`, and refuses a signing key whose
public half is not compiled into `UpdateTrust.swift` (every app would
refuse the manifest). Every installed app checks `$FEED` (auto, at most
once a day, or via Check for Updates), verifies the signature, then
downloads, hash-pins, and swaps in `NetIsland-1.2.0.zip`. The bundle in
the zip must also carry the version and build the manifest promised.

## GitHub isolation rules

- The signing key exists only at `~/.netisland/update-signing.pem`. Never
  commit it, put it in CI secrets, or park it in iCloud/Dropbox (that is
  also why build products live in `~/Library/Developer/`).
- CI may build; CI must never sign. Release signing runs on this Mac.
- `.gitignore` blocks `*.pem`, `*.sig`, and `.release/`.
- The app embeds only public keys — publishing them is safe; that is what
  they are for.

## Key rotation

1. `tools/update_keys.sh --force` — the old private key is KEPT as
   `~/.netisland/update-signing.previous.pem`; a new pair becomes the
   default. Append the NEW raw public key to `UpdateTrust.swift` (old + new
   both trusted).
2. Release that build signed with the OLD key:
   `UPDATE_SIGNING_KEY=~/.netisland/update-signing.previous.pem
   UPDATE_FEED_URL=$FEED tools/sign_update.sh 1.2.1 "…"`
3. The next release signs with the NEW key (the default key path); every
   app that received step 2's build accepts it.
4. The release after that removes the old key from `UpdateTrust.swift` and
   deletes `update-signing.previous.pem`.

Apps older than step 2 trust only the old key and refuse new-key releases
until they update — that window is unavoidable, so do not switch the
signature to the new key before step 2's build has shipped.

## If the private key leaks

Rotate immediately (steps 1–3 above compressed into one emergency release),
and treat every release signed after the leak as untrusted for apps that
still carry the leaked key. On clean rebuilds, delete the stale
`~/.netisland/update-signing.pem` so it cannot be used again.
