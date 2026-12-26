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

## P1 — Developer ID signing + notarization (done 2026-12-25)

- [x] Certificate: a Developer ID Application certificate (personal team;
      identity details kept private), web-route CSR generated on this Mac
      (key in `~/.netisland` — the private key never leaves this Mac).
- [x] `build.sh`: Developer ID preferred in the identity probe; both the
      app and `NetIslandActivity.appex` sign with `--options runtime
      --timestamp`.
- [x] Notarize: `notarytool` with the App Store Connect API key
      (keychain profile `NetIslandNotary`) — submitted, Accepted first
      try; `stapler staple` + `spctl` = "Notarized Developer ID".
- [x] First Developer ID release: v0.3 (release notes carry the one-time
      Accessibility re-grant note for development-signed 0.1/0.2 installs).
- [ ] Optional later: notarize from CI with an App Store Connect API key —
      the signing certificate itself never leaves this Mac, and CI builds
      stay unsigned.

## P2 — update feed on the canonical repo

- [x] `docs/RELEASE.md` points at
      `https://github.com/ohwald/NetIsland/releases/latest/download/latest.json`.
- [ ] Ship the next build with that feed. Installs built before the merge
      carry the old repo's feed until they are replaced (only the
      maintainer's Mac today).

## P3 — usage statistics: channel-side only (no in-app telemetry)

Locked 2026-12-25: statistics come from distribution platforms, not from
reporting code inside the app. No analytics SDK (no Aptabase/PostHog), no
Cloudflare Worker front proxy, and no extra parameters on update GETs.

Why the Worker front proxy was dropped: `UpdateChecker` pins
`manifest.releaseURL.host == feedURL.host` and `sign_update.sh` signs the
zip URL into `latest.json`, so a Worker cannot transparently rewrite or
re-host a GitHub-signed manifest without `hostMismatch` or signature
failures, and moving feed hosts needs dual-signed manifests for installed
clients. In return it only counts raw GETs (not unique users). GitHub
already counts `latest.json` and zip downloads natively, and users trust
GitHub delivery more than an opaque Worker endpoint whose script could be
redeployed server-side at any time.

- [x] `.github/workflows/release-stats.yml` + `tools/snapshot-downloads.mjs`
      snapshot every release asset's `download_count` into
      `stats/downloads.csv` once a day (idempotent per UTC day).
- Reading the numbers: daily delta of `latest.json` approximates daily
  update checks (the app throttles auto checks to at most once a day);
  per-version zip deltas are downloads per version. Always label figures
  "downloads, not users" — never claim unique users or retention. Assets
  also include manual web downloads, CI and package-bot fetches.
- [ ] Optional later: chart the CSV on the site once `site/` i18n is
      repaired (the snapshot commits touch `stats/` only and do not trigger
      `deploy-pages.yml`).
- Mac App Store builds will use Apple's App Analytics (App Store Connect)
  with zero SDKs. Accepted limits: covers only users who enabled sharing
  with app developers in system settings, up to 72 h delay, and excludes
  app-extension usage.

## P4 — privacy statements

- [x] README (EN + zh-CN): update checks reach GitHub Releases (bare GET,
      at most once a day for auto checks) and GitHub records standard web
      access logs (including IPs).
- [ ] Site privacy copy: same GitHub update-log note, and state that Region
      lookups contact `ipwho.is`. Blocked on repairing the `site/` i18n
      mismatch (index.html keys vs i18n.js dictionary); READMEs already
      state `ipwho.is` (`README.md` Privacy, `README.zh-CN.md` 权限与隐私).
- [ ] Public privacy policy URL (needed for Mac App Store guideline
      5.1.1(i)): host it on the site, add a link in App Store Connect and
      inside the app Settings.
- [ ] App Store Connect privacy label for the MAS build (with App Analytics
      only and no in-app SDKs): Tracking = No (no ATT prompt); follow
      Apple's App Privacy guidance for platform-collected aggregate data.
- [x] "No accounts, no telemetry" stays true: no accounts, no in-app
      reporting, no persistent identifiers.

## P5 — Mac App Store rollout: free first + TestFlight Beta, paid later once mature

Updated 2026-12-26: the app is still maturing, so the MAS edition launches
as **Free** (not paid at launch) and uses a Beta phase first. GitHub Releases
stays free, open source and self-updating.

- Beta testing channels (use one or both):
  - **TestFlight for Mac**: Internal testers (up to 100 App Store Connect
    users, no Beta review needed) and External testers (up to 10,000 via
    email or public link, requires passing Beta App Review). Each build
    expires after 90 days. TestFlight builds are never charged to testers,
    even after the store version becomes paid. Crash and energy reports from
    TestFlight builds are sent automatically to the developer (not gated by
    the system "share with app developers" opt-in), which makes Beta crash
    diagnosis much easier than production MAS. Same bundle ID as production:
    installing TestFlight replaces the store copy.
  - **GitHub pre-releases** (for non-store users): tag `vX.Y-beta` and mark
    **Set as a pre-release**. GitHub's `/releases/latest` URL ignores
    pre-releases, so stable users' `latest.json` feed stays on the stable
    release and nobody is auto-updated onto a beta build. Never mark a beta
    as Latest.
- Later paid switch (once feature-complete and stable): move the App price
  from Free to a one-time paid price (pricing TBD; no StoreKit IAP).
  Already-downloaded free users
  keep the app free forever (updates and re-downloads never re-charge). An
  exact switch date can be automated via Pricing and Availability -> Price
  Schedule (requires Paid Apps Agreement accepted and app submitted).
  Enroll in the App Store Small Business Program (15% commission instead of
  30%). If the listing ever mentions price, state terms with dates rather
  than claiming "free forever" once a switch is planned (guideline 2.3.1).
- [ ] Signing and store setup: Paid Apps Agreement, bank and tax forms and
      Small Business Program application up front (needed even for a Free
      launch if pricing options or future paid switch are to be available).
      Decide storefronts before launch: selling as a trader in EU storefronts
      (or where DSA trader status applies to distribution) as an individual
      requires trader disclosure (public address and phone on the product
      page); skip EU initially if that is not acceptable.
- [x] Code-level MAS isolation (`APP_STORE` compilation condition):
      `UpdateCenter`/`UpdateSettings` and every menu/timer call site are
      compiled out of store builds; `NetworkTelemetrySampler` (the nettop
      child process, RTT TCP probes and peer-IP lookups) is also compiled
      out, and Live Activity breakdown lenses stay on Route/Geo when
      diagnostics are unavailable. Privacy Policy link and embedded MIT
      license viewer are in Settings. `APP_STORE=1 ./build.sh` builds a
      local store-mode rehearsal app (also refuses to write an update feed
      URL). A `Background network diagnostics` opt-out switch is available
      in direct builds.
- [ ] Packaging: Mac App Store requires an Xcode Archive `.pkg` flow (the
      repo currently builds via SwiftPM + `build.sh` only). Add a dedicated
      MAS target (e.g. via XcodeGen) or build configuration with `APP_STORE`
      in Swift compilation conditions.
- [ ] MAS sandbox and updater rules: enable `com.apple.security.app-sandbox`
      (and `com.apple.security.network.client` only if a needed feature
      makes outbound requests; MAS self-update is forbidden, so disable
      `UpdateCenter` auto-checks and Check for Updates under `APP_STORE`).
      Re-verify sandboxed accessibility (icon dodging), sysctl counters and
      window list behavior on an archived build.
- [ ] Review submission: describe the build accurately in App Store
      Connect metadata and Notes for Review (guideline 2.3.1). Receipt
      checking is optional for an open-source app (no heavy DRM).

## P6 — support and crash feedback (user-initiated only)

- [x] Local diagnostic export (`DiagnosticsReport.swift` +
      `DiagnosticsSupport.swift`, zero dependencies, no background upload):
      bundles `diagnostics.txt` (version/build, macOS, arch, recent crash file
      names) and up to 3 recent `.ips` files from `Logs/DiagnosticReports`,
      scrubbing every `/Users/<name>` path to `~` before zipping to the
      user-chosen NSSavePanel destination via `/usr/bin/ditto`.
- [x] "Report on GitHub" action (`SupportSettings` section in Settings +
      menu item **Export Diagnostics…** `⌥⌘R`): opens a pre-filled
      `github.com/ohwald/NetIsland/issues/new` URL (via URLComponents query
      encoding) in the browser for the user to review and submit. An unclean
      exit sets a quiet note inside Settings only — no startup pop-up, no
      automatic upload. Automation runs never touch the session-exit marker.
- [x] GitHub Private Vulnerability Reporting enabled (2026-12-25) with
      `SECURITY.md` added.
- [x] Localized the Support section strings into `Localizable.strings`
      (EN + zh-Hans).
- [ ] Consider a public support email so paid MAS buyers without a GitHub
      account can reach support.
