# Roadmap: distribution, updates, statistics

Decisions locked 2026-12-25: `ohwald/NetIsland` is the canonical repo; the
updater is the in-app Ed25519 one (no Sparkle); release signing and
notarization run on the maintainer's Mac first, and CI stays keyless.

## P0 — one repo (done)

- [x] `mac-netspeed-monitor` merged into `NetIsland`: the Pages site,
      bilingual README, LICENSE, `make_dmg.sh` and Pages workflow are kept;
      every overlapping app source resolved to this line (the app tree is
      byte-identical to the pre-merge state).
- [x] Releases `v0.1` / `v0.2` re-published here under the same tags with
      the same assets; `mac-netspeed-monitor` archived.
- [ ] Rename the local checkout folder to `NetIsland` (cosmetic).
- [ ] Review `ux-fixes-no-notarize` (pre-island UX work: sleep, login
      item, VPN totals, units, dismiss, zh-Hans) for portable ideas.

## P1 — Developer ID signing + notarization (needs: the certificate)

- [ ] `build.sh`: add `--options runtime --timestamp` to both codesign
      calls — the app **and** `NetIslandActivity.appex`.
- [ ] Gate the change: `tools/selftest.sh`, snapshots, and a manual pass
      (menu-bar reading, hot keys, Check for Updates) under hardened
      runtime.
- [ ] Notarize: `notarytool submit --wait` (App Store Connect API key or
      Apple ID app password), then `stapler staple` the `.app`, then zip.
- [ ] Cut the first Developer ID release. Release notes must mention the
      one-time Accessibility re-grant: TCC keys on the signing identity, so
      installs of the development-signed 0.1/0.2 grant once more.
- [ ] Optional later: notarize from CI with an App Store Connect API key —
      the signing certificate itself never leaves this Mac, and CI builds
      stay unsigned.

## P2 — update feed on the canonical repo

- [x] `docs/RELEASE.md` points at
      `https://github.com/ohwald/NetIsland/releases/latest/download/latest.json`.
- [ ] Ship the next build with that feed. Installs built before the merge
      carry the old repo's feed until they are replaced (only the
      maintainer's Mac today).

## P3 — usage statistics (optional; nothing else depends on it)

- Constraint: the updater requires the zip and the manifest on one host
  (`UpdateChecker`), so a statistics front must proxy **both** `latest.json`
  and the zip under its own host — e.g. a Cloudflare Worker proxying
  GitHub.
- Count per calendar day only. Keep no IPs, no device identifiers. The app
  adds nothing today: the update check is a bare GET without query
  parameters.
- Optional `?v=<version>` query parameter (small app change) if per-version
  counts are wanted; update the privacy notes in the same release.
- Without this, statistics stay at GitHub's release download counts.

## P4 — privacy statements

- [ ] README/site: update checks reach GitHub (and the statistics front,
      if enabled).
- [ ] README/site: the Region feature sends the public IP to `ipwho.is`.
- [ ] "No accounts, no telemetry" stays true: no accounts, no in-app
      reporting, no persistent identifiers.
